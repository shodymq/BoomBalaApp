import AppKit
import WebKit

final class DemoSmoke: NSObject, WKScriptMessageHandler {
    private var web: WKWebView!
    private var window: NSWindow!
    private let output: URL
    private var issues = [String]()

    init(output: URL) {
        self.output = output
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
                if (/^https?:/.test(entry.name) && !entry.name.startsWith('http://127.0.0.1:8772/')) {
                  report('REMOTE ' + entry.name);
                }
              }
            }).observe({type: 'resource', buffered: true});
            """, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        web = WKWebView(frame: NSRect(x: 0, y: 0, width: 390, height: 844), configuration: config)
        window = NSWindow(contentRect: web.frame, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "BoomBala preview smoke"
        window.contentView = web
        window.makeKeyAndOrderFront(nil)
        window.level = .floating
        NSApp.activate(ignoringOtherApps: true)
        window.orderFrontRegardless()
        web.load(URLRequest(url: URL(string: "http://127.0.0.1:8772/?view=catalog&locale=kk&theme=dark")!))
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            self.waitForCatalog(attempt: 0)
        }
    }

    private func waitForCatalog(attempt: Int) {
        web.evaluateJavaScript("""
            document.querySelector('flt-semantics-placeholder')?.click();
            [...document.querySelectorAll('flt-semantics')].some(node =>
              (node.getAttribute('aria-label') || '').includes('Локальный просмотр') ||
              (node.textContent || '').includes('Локальный просмотр'))
            """) { result, _ in
                if (result as? Bool) == true {
                    self.runSteps()
                } else if attempt < 60 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                        self.waitForCatalog(attempt: attempt + 1)
                    }
                } else {
                    print("Catalog did not become ready", self.issues)
                    exit(1)
                }
            }
    }

    private func runSteps() {
        // Coordinates correspond to the 390 × 844 catalog and its visible actions.
        let steps: [(String, String, Int, Int)] = [
            ("catalog", "Локальный просмотр", 195, 330),
            ("branches", "Парк таңдаңыз", 28, 60),
            ("catalog-branches", "Локальный просмотр", 195, 240),
            ("branch", "Бағаларды көру", 195, 780),
            ("prices", "Кіру билеттері", 28, 60),
            ("branch-back", "Бағаларды көру", 28, 60),
            ("catalog-branch", "Локальный просмотр", 195, 500),
            ("promotions", "Акциялар", 195, 160),
            ("promotion", "Выбрать пакет", 28, 60),
            ("promotions-back", "Акциялар", 28, 60),
            ("catalog-promotions", "Локальный просмотр", 195, 590),
            ("birthdays", "Мерекелер", 195, 600),
            ("request", "Күн және қонақтар", 28, 60),
            ("birthdays-back", "Мерекелер", 345, 815),
            ("profile", "Профиль", 195, 280)
        ]
        for (index, step) in steps.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(2 + index * 4)) {
                self.verify(step.1)
                self.snapshot(step.0)
                self.click(step.2, step.3)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2 + Double(steps.count) * 4) {
            self.verify("Менің отбасым")
            self.snapshot("family")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 5 + Double(steps.count) * 4) {
            print("WebKit issues:", self.issues)
            if self.issues.contains(where: { $0 != "CSP https://accounts.google.com/gsi/client" }) {
                exit(1)
            }
            NSApp.terminate(nil)
        }
    }

    private func verify(_ text: String) {
        web.evaluateJavaScript("""
            [...document.querySelectorAll('flt-semantics')].some(node =>
              (node.getAttribute('aria-label') || '').includes('\(text)') ||
              (node.textContent || '').includes('\(text)'))
            """) { result, error in
                if (result as? Bool) != true {
                    print("Missing screen text", text, String(describing: error))
                    exit(1)
                }
            }
    }

    private func click(_ x: Int, _ y: Int) {
        web.evaluateJavaScript("""
            (() => {
              const buttons = [...document.querySelectorAll('flt-semantics[role=button]')];
              const button = buttons.filter(node => {
                const r = node.getBoundingClientRect();
                return r.left <= \(x) && r.right >= \(x) && r.top <= \(y) && r.bottom >= \(y);
              }).sort((a, b) => {
                const area = node => node.getBoundingClientRect().width * node.getBoundingClientRect().height;
                return area(a) - area(b);
              })[0];
              if (!button) return false;
              button.click();
              return true;
            })()
            """) { result, error in
                if (result as? Bool) != true { print("Click failed", x, y, String(describing: error)) }
            }
    }

    private func snapshot(_ name: String) {
        web.takeSnapshot(with: nil) { image, error in
            guard let data = image?.tiffRepresentation, let bitmap = NSBitmapImageRep(data: data),
                  let png = bitmap.representation(using: .png, properties: [:]) else {
                print("Snapshot failed", name, String(describing: error))
                return
            }
            do {
                try png.write(to: self.output.appendingPathComponent(name + ".png"))
            } catch {
                print("Cannot save", name, error)
            }
        }
    }
}

guard CommandLine.arguments.count == 2 else {
    fatalError("Usage: swift full_demo_webkit_smoke.swift <existing output directory>")
}
let app = NSApplication.shared
app.setActivationPolicy(.regular)
let smoke = DemoSmoke(output: URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true))
smoke.start()
app.run()
