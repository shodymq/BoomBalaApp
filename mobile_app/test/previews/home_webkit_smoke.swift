import AppKit
import WebKit

@MainActor
final class HomeSmoke: NSObject, WKScriptMessageHandler {
    private var web: WKWebView!
    private var window: NSWindow!
    private let output: URL
    private let port: Int
    private var issues = [String]()

    init(output: URL, port: Int) {
        self.output = output
        self.port = port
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
        web = WKWebView(frame: NSRect(x: 0, y: 0, width: 390, height: 844), configuration: config)
        window = NSWindow(contentRect: web.frame, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "BoomBala Home preview"
        window.contentView = web
        window.makeKeyAndOrderFront(nil)
        window.level = .floating
        NSApp.activate(ignoringOtherApps: true)
        window.orderFrontRegardless()
        web.load(URLRequest(url: URL(string: "http://127.0.0.1:\(port)/")!))
        Task {
            do {
                try await run()
                print("WebKit issues:", issues)
                if issues.contains(where: { $0 != "CSP https://accounts.google.com/gsi/client" }) {
                    exit(1)
                }
                NSApp.terminate(nil)
            } catch {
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
        _ = try await js("(\(query)).click()")
        print("Tapped:", label)
    }

    private func verify(_ label: String) async throws {
        try await waitFor("!!(\(labelQuery(label)))", label)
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

    private func enter(_ value: String, x: Int, y: Int) async throws {
        try await click(x, y)
        try await waitFor("['INPUT', 'TEXTAREA'].includes(document.activeElement?.tagName)", "focused field")
        let inserted = try await js("document.execCommand('insertText', false, '\(value)')") as? Bool
        if inserted != true { throw NSError(domain: "WebKit smoke", code: 2) }
        try await Task.sleep(nanoseconds: 1_000_000_000)
    }

    private func snapshot(_ name: String) async throws {
        let image = try await web.takeSnapshot(configuration: nil)
        guard let data = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: data),
              let png = bitmap.representation(using: .png, properties: [:]) else {
            throw NSError(domain: "WebKit snapshot", code: 1)
        }
        try png.write(to: output.appendingPathComponent(name + ".png"))
    }

    private func run() async throws {
        try await waitFor("!!document.querySelector('flt-semantics-placeholder, flt-semantics')", "Flutter")
        _ = try await js("document.querySelector('flt-semantics-placeholder')?.click()")
        try await verify("Добро пожаловать")
        try await snapshot("auth")
        try await tap("Войти по телефону")
        try await verify("Ваш номер телефона")
        try await snapshot("phone")
        try await enter("+77000000000", x: 190, y: 445)
        try await snapshot("phone-filled")
        try await tap("Продолжить")
        try await verify("Вход по паролю")
        try await snapshot("password")
        try await enter("violet comet fern 2048", x: 190, y: 435)
        try await tap("Войти")
        try await verify("Сравнить пакеты")
        try await snapshot("home")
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
        try await tap("Узнать о свободной дате")
        try await verify("Дата и гости")
        try await snapshot("request")
    }
}

guard (2...3).contains(CommandLine.arguments.count) else {
    fatalError("Usage: swift home_webkit_smoke.swift <existing output directory> [port]")
}
let app = NSApplication.shared
app.setActivationPolicy(.regular)
let port = CommandLine.arguments.count == 3 ? Int(CommandLine.arguments[2])! : 8774
MainActor.assumeIsolated {
    let smoke = HomeSmoke(output: URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true), port: port)
    smoke.start()
}
app.run()
