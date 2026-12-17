import AppKit
import WebKit

@MainActor
final class HomeSmoke: NSObject, WKScriptMessageHandler {
    private var web: WKWebView!
    private var window: NSWindow!
    private let output: URL
    private let port: Int
    private let locale: String
    private let theme: String
    private let size: NSSize
    private let mode: String
    private var issues = [String]()

    init(output: URL, port: Int, locale: String, theme: String, size: NSSize, mode: String) {
        self.output = output
        self.port = port
        self.locale = locale
        self.theme = theme
        self.size = size
        self.mode = mode
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        issues.append(String(describing: message.body))
    }

    func start() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.userContentController.add(self, name: "issue")
        config.userContentController.addUserScript(WKUserScript(source: """
            const report = message => window.webkit.messageHandlers.issue.postMessage(message);
            addEventListener('securitypolicyviolation', e => report('CSP ' + e.blockedURI));
            addEventListener('error', e => report('ERROR ' + e.message));
            addEventListener('unhandledrejection', e => report('REJECTION ' + e.reason));
            new PerformanceObserver(list => {
              for (const entry of list.getEntries()) {
                if (/^https?:/.test(entry.name) && !entry.name.startsWith('http://127.0.0.1:\(port)/'))
                  report('REMOTE ' + entry.name);
              }
            }).observe({type: 'resource', buffered: true});
            """, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        web = WKWebView(frame: NSRect(origin: .zero, size: size), configuration: config)
        window = NSWindow(contentRect: web.frame, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "BoomBala Home preview"
        window.contentView = web
        window.makeKeyAndOrderFront(nil)
        window.level = .floating
        NSApp.activate(ignoringOtherApps: true)
        window.orderFrontRegardless()
        let view = mode == "states" ? "&view=error" : mode == "offline" ? "&view=offline" : mode == "references" ? "&view=catalog" : (mode == "calendar-direct" || mode == "calendar-visual") ? "&view=calendar" : ""
        web.load(URLRequest(url: URL(string: "http://127.0.0.1:\(port)/?locale=\(locale)&theme=\(theme)\(view)")!))
        Task {
            do {
                try await run()
                print("WebKit issues:", issues)
                if issues.contains(where: { $0 != "CSP https://accounts.google.com/gsi/client" }) {
                    exit(1)
                }
                NSApp.terminate(nil)
            } catch {
                try? await snapshot("failure")
                let labels = try? await js("[...document.querySelectorAll('flt-semantics')].map(e => e.getAttribute('aria-label') || e.textContent).filter(Boolean).join(' | ')")
                print("Visible labels:", String(describing: labels))
                print("WebKit smoke failed:", error, "issues:", issues)
                exit(1)
            }
        }
    }

    private func js(_ source: String) async throws -> Any? {
        try await web.evaluateJavaScript(source)
    }

    private func waitFor(_ source: String, _ description: String) async throws {
        for _ in 0..<120 {
            if (try? await js(source)) as? Bool == true { return }
            try await Task.sleep(nanoseconds: 500_000_000)
        }
        throw NSError(domain: "WebKit smoke", code: 1,
                      userInfo: [NSLocalizedDescriptionKey: "Timed out: " + description])
    }

    private func labelQuery(_ label: String, button: Bool = false) -> String {
        let selector = button ? "flt-semantics[role=button]" : "flt-semantics"
        return """
            [...document.querySelectorAll('\(selector)')].find(e =>
              (e.getAttribute('aria-label') || e.textContent || '').includes('\(label)'))
            """
    }

    private func tap(_ label: String) async throws {
        let query = labelQuery(label, button: true)
        try await waitFor("!!(\(query))", label)
        if mode == "party" && label == "Назад" {
            try await click(28, 62)
        } else if mode == "calendar-direct" || mode == "calendar-visual" {
            try await press(query)
        } else {
            _ = try await js("(\(query)).click()")
        }
        print("Tapped:", label)
        if mode == "party" { try await Task.sleep(nanoseconds: 1_000_000_000) }
    }

    private func back(to label: String) async throws {
        let query = labelQuery("Назад", button: true)
        for _ in 0..<4 {
            if (try? await js("!!(\(query))")) as? Bool == true {
                _ = try await js("(\(query)).click()")
            }
            try await Task.sleep(nanoseconds: 1_500_000_000)
            if (try? await js("!!(\(labelQuery(label)))")) as? Bool == true {
                print("Returned to:", label)
                return
            }
        }
        try await verify(label)
    }

    private func tapAt(_ label: String, _ index: Int) async throws {
        let query = """
            [...document.querySelectorAll('flt-semantics[role=button]')].filter(e =>
              (e.getAttribute('aria-label') || e.textContent || '').includes('\(label)'))[\(index)]
            """
        try await waitFor("!!(\(query))", "\(label) \(index)")
        _ = try await js("(\(query)).click()")
        print("Tapped:", label, index)
        try await Task.sleep(nanoseconds: 1_000_000_000)
    }

    private func verify(_ label: String) async throws {
        try await waitFor("!!(\(labelQuery(label)))", label)
    }

    private func openPhone() async throws {
        let button = labelQuery(locale == "kk" ? "Телефон арқылы кіру" : "Войти по телефону", button: true)
        let destination = locale == "kk" ? "Телефон нөміріңіз" : "Ваш номер телефона"
        for _ in 0..<5 {
            if (try? await js("!!(\(labelQuery(destination)))")) as? Bool == true { return }
            if let point = try? await js("""
                (() => { const r = (\(button))?.getBoundingClientRect();
                  return r ? [Math.round(r.x + r.width / 2), Math.round(r.y + r.height / 2)] : null; })()
                """) as? [Int], point.count == 2 {
                try await click(point[0], point[1])
            }
            try await Task.sleep(nanoseconds: 1_000_000_000)
        }
        try await verify(destination)
    }

    private func scrollToButton(_ label: String) async throws {
        let visible = """
            (() => { const e = \(labelQuery(label, button: true));
              if (!e) return false;
              const r = e.getBoundingClientRect();
              return r.top >= 0 && r.bottom <= innerHeight;
            })()
            """
        for _ in 0..<12 {
            if (try? await js(visible)) as? Bool == true { return }
            _ = try await js("document.elementFromPoint(innerWidth / 2, innerHeight / 2).dispatchEvent(new WheelEvent('wheel', {bubbles:true, deltaY:600, clientX:innerWidth / 2, clientY:innerHeight / 2}))")
            try await Task.sleep(nanoseconds: 500_000_000)
        }
    }

    private func click(_ x: Int, _ y: Int) async throws {
        _ = try await js("""
            (() => {
              const target = document.elementFromPoint(\(x), \(y));
              for (const type of ['pointerdown', 'pointerup'])
                target.dispatchEvent(new PointerEvent(type, {bubbles:true, composed:true,
                  clientX:\(x), clientY:\(y), pointerId:1, pointerType:'mouse',
                  isPrimary:true, button:0, buttons:type === 'pointerdown' ? 1 : 0}));
            })()
            """)
    }

    private func press(_ query: String) async throws {
        let point = try await js("""
            (() => { const r = (\(query)).getBoundingClientRect();
              return [Math.round(r.x + r.width / 2), Math.round(r.y + r.height / 2)]; })()
            """) as? [Int]
        guard let point, point.count == 2 else { throw NSError(domain: "WebKit smoke", code: 4) }
        try await click(point[0], point[1])
    }

    private func enter(_ value: String, x: Int, y: Int) async throws {
        try await Task.sleep(nanoseconds: 700_000_000)
        for _ in 0..<4 {
            try await click(x, y)
            try await Task.sleep(nanoseconds: 500_000_000)
            if (try? await js("['INPUT', 'TEXTAREA'].includes(document.activeElement?.tagName)")) as? Bool == true { break }
            _ = try await js("document.elementFromPoint(\(x), \(y))?.click()")
            try await Task.sleep(nanoseconds: 500_000_000)
            if (try? await js("['INPUT', 'TEXTAREA'].includes(document.activeElement?.tagName)")) as? Bool == true { break }
        }
        guard (try await js("['INPUT', 'TEXTAREA'].includes(document.activeElement?.tagName)")) as? Bool == true else {
            throw NSError(domain: "WebKit smoke", code: 3, userInfo: [NSLocalizedDescriptionKey: "Field not focused at \(x), \(y)"])
        }
        let inserted = try await js("document.execCommand('insertText', false, '\(value)')") as? Bool
        if inserted != true { throw NSError(domain: "WebKit smoke", code: 2) }
        try await Task.sleep(nanoseconds: 1_000_000_000)
    }

    private func submit(_ next: String) async throws {
        try await click(Int(size.width / 2), Int(size.height) - 39)
        try await Task.sleep(nanoseconds: 1_000_000_000)
        if (try? await js("!!(\(labelQuery(next)))")) as? Bool != true {
            try await click(Int(size.width / 2), Int(size.height) - 39)
        }
        try await verify(next)
    }

    private func snapshot(_ name: String) async throws {
        if mode != "full" && mode != "party" && mode != "star" && mode != "date" && mode != "calendar-review" && mode != "calendar-direct" && mode != "calendar-visual" && mode != "package-prices" && mode != "tickets" && mode != "states" && mode != "offline" && mode != "prices" && mode != "family" && mode != "family-extra" && mode != "family-system" && mode != "references" && !["home", "home-return", "notifications", "failure"].contains(name) { return }
        if mode == "party" || mode == "star" || mode == "date" || mode == "calendar-review" || mode == "calendar-direct" || mode == "package-prices" || mode == "family" || mode == "family-extra" || mode == "family-system" || mode == "bell" || mode == "references" {
            try await Task.sleep(nanoseconds: 900_000_000)
        }
        if mode == "tickets" || mode == "states" || mode == "offline" || mode == "prices" {
            try await Task.sleep(nanoseconds: 3_000_000_000)
        }
        let image = try await web.takeSnapshot(configuration: nil)
        guard let data = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: data),
              let png = bitmap.representation(using: .png, properties: [:]) else {
            throw NSError(domain: "WebKit snapshot", code: 1)
        }
        try png.write(to: output.appendingPathComponent(name + ".png"))
    }

    private func run() async throws {
        let kk = locale == "kk"
        try await waitFor("!!document.querySelector('flt-semantics-placeholder, flt-semantics')", "Flutter")
        _ = try await js("document.querySelector('flt-semantics-placeholder')?.click()")
        if mode == "calendar-direct" || mode == "calendar-visual" {
            try await verify(kk ? "Күн және қонақтар" : "Дата и гости")
            for count in stride(from: 9, through: 7, by: -1) {
                let label = kk ? "\(count) қонаққа арналған пакеттер" : "Пакеты для \(count) гостей"
                for _ in 0..<4 {
                    try await tap(kk ? "Азайту" : "Уменьшить")
                    try await Task.sleep(nanoseconds: 800_000_000)
                    if (try? await js("!!(\(labelQuery(label)))")) as? Bool == true { break }
                }
                try await verify(label)
            }
            try await verify(kk ? "7 қонаққа арналған пакеттер" : "Пакеты для 7 гостей")
            try await snapshot("calendar-initial")
            if mode == "calendar-visual" { return }
            let today = Calendar.current.component(.day, from: Date())
            var day = today < 21 ? 21 : today + 1
            if Calendar.current.date(byAdding: .day, value: 1, to: Date()).map({
                Calendar.current.component(.day, from: $0) == 1
            }) == true {
                try await tap(kk ? "Келесі ай" : "Следующий месяц")
                day = 1
            }
            let query = """
                [...document.querySelectorAll('flt-semantics[role=button]')].find(e =>
                  (e.getAttribute('aria-label') || e.textContent || '').trim().split(/\\s+/)[0] === '\(day)')
                """
            try await waitFor("!!(\(query))", "date \(day)")
            let availability = kk ? "Бос уақыт аралықтары" : "Свободных временных слотов"
            for _ in 0..<4 {
                try await press(query)
                try await Task.sleep(nanoseconds: 800_000_000)
                if (try? await js("!!(\(labelQuery(availability)))")) as? Bool == true { break }
            }
            try await verify(availability)
            try await snapshot("calendar-selected")
            let nextCount = kk ? "8 қонаққа арналған пакеттер" : "Пакеты для 8 гостей"
            for _ in 0..<4 {
                try await tap(kk ? "Көбейту" : "Увеличить")
                try await Task.sleep(nanoseconds: 800_000_000)
                if (try? await js("!!(\(labelQuery(nextCount)))")) as? Bool == true { break }
            }
            try await verify(nextCount)
            try await snapshot("calendar-guests")
            return
        }
        if mode == "references" {
            try await verify("Макеты onboarding A и QR")
            try await tap("Макеты onboarding A и QR")
            try await tap("Детство на максимум")
            try await verify("Далее")
            try await snapshot("onboarding-1")
            try await tap("Далее")
            try await verify("Больше времени вместе")
            try await snapshot("onboarding-2")
            try await tap("Далее")
            try await verify("Начать")
            try await snapshot("onboarding-3")
            try await tap("Начать")
            try await tap("Билет для входа")
            try await verify("QR появится после")
            try await snapshot("qr")
            try await tap("Назад")
            try await tap("Билет для входа")
            try await tap("К билетам")
            try await verify("Пока нет билетов")
            return
        }
        if mode == "states" || mode == "offline" {
            let offline = mode == "offline"
            let title = offline ? (kk ? "Интернет жоқ" : "Нет соединения") : (kk ? "Жүктелмеді" : "Не удалось загрузить")
            try await verify(title)
            try await snapshot(offline ? "offline" : "error")
            if !offline {
                try await tap(kk ? "Қолдау қызметіне жүгіну" : "Обратиться в поддержку")
                try await verify(kk ? "Қолдау" : "Поддержка")
                try await back(to: title)
            }
            try await tap(kk ? "Қайталау" : "Повторить")
            try await verify(kk ? "Қош келдіңіз" : "Добро пожаловать")
            return
        }
        try await verify(kk ? "Қош келдіңіз" : "Добро пожаловать")
        try await snapshot("auth")
        if mode == "date" || mode == "calendar-review" {
            try await openPhone()
        } else {
            try await tap(kk ? "Телефон арқылы кіру" : "Войти по телефону")
        }
        try await verify(kk ? "Телефон нөміріңіз" : "Ваш номер телефона")
        try await snapshot("phone")
        try await enter("+77000000000", x: Int(size.width / 2), y: size.width <= 320 && !kk ? 480 : 445)
        try await snapshot("phone-filled")
        try await submit(kk ? "Құпиясөзбен кіру" : "Вход по паролю")
        try await snapshot("password")
        try await enter("violet comet fern 2048", x: Int(size.width / 2), y: 435)
        try await submit(kk ? "Пакеттерді салыстыру" : "Сравнить пакеты")
        try await snapshot("home")
        if mode == "family-system" {
            try await tap("Профиль")
            try await verify(kk ? "Параметрлер" : "Настройки")
            try await tap(kk ? "Қолдау" : "Поддержка")
            try await verify(kk ? "Әрдайым байланыстамыз" : "Всегда на связи")
            try await snapshot("support")
            try await tap("Назад")
            try await verify(kk ? "Параметрлер" : "Настройки")
            try await tap(kk ? "Аккаунттан шығу" : "Выйти из аккаунта")
            try await verify(kk ? "Көріскенше!" : "До скорой встречи!")
            try await snapshot("logout")
            try await tap("Назад")
            try await verify(kk ? "Параметрлер" : "Настройки")
            try await tap(kk ? "Параметрлер" : "Настройки")
            try await scrollToButton(kk ? "Аккаунтты жою" : "Удалить аккаунт")
            try await tap(kk ? "Аккаунтты жою" : "Удалить аккаунт")
            try await verify(kk ? "Аккаунтты жою керек пе?" : "Удалить аккаунт?")
            try await snapshot("delete-intro")
            try await tap(kk ? "Жоюды сұрау" : "Запросить удаление")
            try await verify(kk ? "Бұл әрекетті қайтару мүмкін емес." : "Это действие нельзя отменить.")
            try await snapshot("delete-form")
            try await tap("Назад")
            try await verify(kk ? "Аккаунтты жою керек пе?" : "Удалить аккаунт?")
            try await tap("Назад")
            try await verify(kk ? "Тақырып" : "Тема")
            return
        }
        if mode == "family-extra" {
            try await tap("Профиль")
            try await verify(kk ? "Параметрлер" : "Настройки")
            try await tap(kk ? "Өңдеу" : "Редактировать")
            try await verify(kk ? "Тегі" : "Фамилия")
            try await snapshot("profile-edit")
            try await tap("Назад")
            try await verify(kk ? "Параметрлер" : "Настройки")
            try await tap(kk ? "Параметрлер" : "Настройки")
            try await tap(kk ? "Тақырып" : "Тема")
            try await snapshot("theme")
            try await tap(theme == "dark" ? (kk ? "Күңгірт" : "Тёмная") : (kk ? "Ашық" : "Светлая"))
            try await tap("Назад")
            try await verify(kk ? "Профиль" : "Профиль")
            try await tap(kk ? "Басты бет" : "Главная")
            try await tap(kk ? "Хабарландырулар" : "Уведомления")
            try await verify(kk ? "Әзірге жаңалық жоқ" : "Пока ничего нового")
            try await snapshot("notifications")
            try await tap("Назад")
            try await verify(kk ? "Пакеттерді салыстыру" : "Сравнить пакеты")
            return
        }
        if mode == "family" {
            try await tap(kk ? "Профиль" : "Профиль")
            try await verify(kk ? "Параметрлер" : "Настройки")
            try await snapshot("profile")
            try await tap(kk ? "Менің отбасым" : "Моя семья")
            try await verify(kk ? "Бала қосу" : "Добавить ребёнка")
            try await snapshot("family")
            try await tap(kk ? "Бала қосу" : "Добавить ребёнка")
            try await verify(kk ? "Баланың аты" : "Имя ребёнка")
            try await snapshot("child-add")
            try await tap("Назад")
            try await verify(kk ? "Бала қосу" : "Добавить ребёнка")
            try await tap("Назад")
            try await verify(kk ? "Параметрлер" : "Настройки")
            try await tap(kk ? "Параметрлер" : "Настройки")
            try await verify(kk ? "Тіл" : "Язык")
            try await snapshot("settings")
            try await tap(kk ? "Тіл" : "Язык")
            try await snapshot("language")
            try await tap(kk ? "Қазақша" : "Русский")
            try await verify(kk ? "Тақырып" : "Тема")
            try await tap("Назад")
            try await verify(kk ? "Параметрлер" : "Настройки")
            return
        }
        if mode == "capture" { return }
        if mode == "bell" {
            try await tap(kk ? "Хабарландырулар" : "Уведомления")
            try await verify(kk ? "Әзірге жаңалық жоқ" : "Пока ничего нового")
            try await snapshot("notifications")
            try await tap("Назад")
            try await verify(kk ? "Пакеттерді салыстыру" : "Сравнить пакеты")
            try await snapshot("home-return")
            return
        }
        if mode == "prices" {
            try await tap(kk ? "Кіру бағалары" : "Цены на вход")
            try await verify(kk ? "Кіру билеттері" : "Входные билеты")
            try await snapshot("prices")
            try await tap(kk ? "Демалыс күндері" : "Выходные")
            try await snapshot("weekend")
            try await tap("Назад")
            try await verify(kk ? "Пакеттерді салыстыру" : "Сравнить пакеты")
            return
        }
        if mode == "tickets" {
            let ticketLabel = kk ? "Билеттер" : "Билеты"
            let ticketTab = """
                [...document.querySelectorAll('flt-semantics[role=button]')].filter(e =>
                  (e.getAttribute('aria-label') || e.textContent || '').includes('\(ticketLabel)')).at(-1)
                """
            try await waitFor("!!(\(ticketTab))", "Tickets tab")
            _ = try await js("(\(ticketTab)).click()")
            try await Task.sleep(nanoseconds: 1_000_000_000)
            try await verify(kk ? "Әзірге билеттер жоқ" : "Пока нет билетов")
            try await snapshot("tickets")
            try await tap(kk ? "Тарих" : "История")
            try await verify(kk ? "Әзірге келулер жоқ" : "Пока нет посещений")
            try await snapshot("ticket-history")
            try await back(to: kk ? "Әзірге билеттер жоқ" : "Пока нет билетов")
            try await tap(kk ? "Бағаларды көру" : "Посмотреть цены")
            try await verify(kk ? "Кіру билеттері" : "Входные билеты")
            try await back(to: kk ? "Бағаларды көру" : "Посмотреть цены")
            try await tap(kk ? "Абонементтер" : "Абонементы")
            try await verify(kk ? "Абонементтер әзірге жоқ" : "Абонементов пока нет")
            try await back(to: kk ? "Бағаларды көру" : "Посмотреть цены")
            try await tap(kk ? "Басты бет" : "Главная")
            try await verify(kk ? "Пакеттерді салыстыру" : "Сравнить пакеты")
            return
        }
        if mode == "party" || mode == "star" || mode == "date" || mode == "calendar-review" || mode == "package-prices" {
            try await tap(kk ? "Пакеттерді салыстыру" : "Сравнить пакеты")
            try await verify(kk ? "Мерекелер" : "Праздники")
            try await snapshot("birthdays")
            try await tap(kk ? "Пакеттерді салыстыру" : "Сравнить пакеты")
            try await verify("HAPPY PARTY")
            if mode == "date" || mode == "calendar-review" {
                try await tapAt(kk ? "Не кіреді" : "Что входит", mode == "calendar-review" ? 0 : 1)
                try await verify(mode == "calendar-review" ? "HAPPY PARTY" : "STAR PARTY")
                let next = kk ? "Бос күнді білу" : "Узнать о свободной дате"
                try await scrollToButton(next)
                try await tap(next)
                try await verify(kk ? "Күн және қонақтар" : "Дата и гости")
                if mode == "calendar-review" {
                    try await tap(kk ? "Көбейту" : "Увеличить")
                }
                try await snapshot("date-initial")
                let today = Calendar.current.component(.day, from: Date())
                var day = today < 21 ? 21 : today + 1
                if Calendar.current.date(byAdding: .day, value: 1, to: Date()).map({
                    Calendar.current.component(.day, from: $0) == 1
                }) == true {
                    try await tap(kk ? "Келесі ай" : "Следующий месяц")
                    day = 1
                }
                let query = """
                    [...document.querySelectorAll('flt-semantics[role=button]')].find(e =>
                      (e.getAttribute('aria-label') || e.textContent || '').trim().split(/\\s+/)[0] === '\(day)')
                    """
                try await waitFor("!!(\(query))", "date \(day)")
                _ = try await js("(\(query)).click()")
                if mode == "date" { try await tap(kk ? "Көбейту" : "Увеличить") }
                try await snapshot("date-selected")
                try await back(to: kk ? "Не кіреді" : "Что входит")
                try await back(to: kk ? "Пакетті таңдаңыз" : "Выберите пакет")
                return
            }
            if mode == "package-prices" {
                try await verify("38 430 ₸")
                try await verify("55 930 ₸")
                try await verify("80 430 ₸")
                try await tap("STAR PARTY")
                try await snapshot("weekdays")
                try await tap(kk ? "Демалыс күндері" : "Выходные")
                try await verify("54 900 ₸")
                try await verify("79 900 ₸")
                try await verify("114 900 ₸")
                try await verify(kk ? "STAR PARTY пакетімен жалғастыру" : "Продолжить со STAR")
                try await snapshot("weekends")
                try await tap(kk ? "STAR PARTY пакетімен жалғастыру" : "Продолжить со STAR")
                try await verify(kk ? "Күн және қонақтар" : "Дата и гости")
                try await back(to: kk ? "Пакетті таңдаңыз" : "Выберите пакет")
                try await verify(kk ? "STAR PARTY пакетімен жалғастыру" : "Продолжить со STAR")
                try await back(to: kk ? "Мерекелер" : "Праздники")
                return
            }
            try await tap("STAR PARTY")
            try await verify(kk ? "STAR PARTY пакетімен жалғастыру" : "Продолжить со STAR")
            try await snapshot("packages")
            for (index, name) in ["HAPPY", "STAR", "BOOM BALA"].enumerated() {
                try await tapAt(kk ? "Не кіреді" : "Что входит", index)
                try await verify("\(name) PARTY")
                try await snapshot(name.lowercased().replacingOccurrences(of: " ", with: "-"))
                if mode == "star" && index != 1 {
                    try await back(to: kk ? "Пакетті таңдаңыз" : "Выберите пакет")
                    continue
                }
                let continueLabel = kk ? "Бос күнді білу" : "Узнать о свободной дате"
                try await scrollToButton(continueLabel)
                try await tap(continueLabel)
                try await verify(kk ? "Күн және қонақтар" : "Дата и гости")
                if index == 0 { try await snapshot("date-guests") }
                try await back(to: kk ? "Не кіреді" : "Что входит")
                try await back(to: kk ? "Пакетті таңдаңыз" : "Выберите пакет")
                if mode == "star" { return }
            }
            try await tap("Назад")
            try await verify(kk ? "Мерекелер" : "Праздники")
            try await tap(kk ? "Бөлмелер" : "Комнаты")
            try await verify(kk ? "Бөлмелер" : "Комнаты")
            try await snapshot("rooms")
            for name in ["Roblox", "Ice", "Magic", "Rapunzel"] {
                try await tap("\(name) Room")
                try await verify(kk ? "Бөлме" : "Комната")
                try await snapshot("room-\(name.lowercased())")
                try await back(to: kk ? "Бөлмелер" : "Комнаты")
            }
            try await tap("Назад")
            try await verify(kk ? "Мерекелер" : "Праздники")
            try await tap(kk ? "Басты бет" : "Главная")
            try await verify(kk ? "Пакеттерді салыстыру" : "Сравнить пакеты")
            return
        }
        try await tap("Профиль")
        try await verify("Настройки")
        try await snapshot("profile")
        try await tap("Настройки")
        try await verify("Мои заявки")
        try await snapshot("settings")
        try await tap("Назад")
        try await verify("Настройки")
        try await tap("Главная")
        try await verify("Алима")
        try await snapshot("home-return")
        for (label, title) in [("Цены на вход", "Входные билеты"), ("Филиалы", "Выберите парк"),
                               ("Акции", "Акции"), ("Семья", "Моя семья")] {
            try await tap(label)
            try await verify(title)
            try await tap("Назад")
            try await verify("Сравнить пакеты")
        }
        try await tap("Сравнить пакеты")
        try await verify("Праздники")
        try await snapshot("birthdays")
        try await tap("Сравнить пакеты")
        try await verify("HAPPY PARTY")
        try await snapshot("compare")
        try await tap("Что входит")
        try await verify("Что входит")
        try await snapshot("detail")
        try await scrollToButton("Узнать о свободной дате")
        try await tap("Узнать о свободной дате")
        try await verify("Дата и гости")
        try await snapshot("request")
    }
}

guard (2...8).contains(CommandLine.arguments.count) else {
    fatalError("Usage: swift home_webkit_smoke.swift <output> [port locale theme width height mode]")
}
let app = NSApplication.shared
app.setActivationPolicy(.regular)
let args = CommandLine.arguments
let port = args.count > 2 ? Int(args[2])! : 8774
let locale = args.count > 3 ? args[3] : "ru"
let theme = args.count > 4 ? args[4] : "light"
let width = args.count > 5 ? Int(args[5])! : 390
let height = args.count > 6 ? Int(args[6])! : 844
let mode = args.count > 7 ? args[7] : "full"
MainActor.assumeIsolated {
    let smoke = HomeSmoke(output: URL(fileURLWithPath: args[1], isDirectory: true), port: port,
                          locale: locale, theme: theme, size: NSSize(width: width, height: height), mode: mode)
    smoke.start()
}
app.run()
