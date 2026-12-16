import AppKit
import WebKit

final class HomeSmoke: NSObject, WKScriptMessageHandler {
    private var web: WKWebView!
    private var window: NSWindow!
    private let output: URL
    private var issues = [String]()

    init(output: URL) { self.output = output }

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
                if (/^https?:/.test(entry.name) && !entry.name.startsWith('http://127.0.0.1:8774/'))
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
        web.load(URLRequest(url: URL(string: "http://127.0.0.1:8774/")!))
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
            self.js("document.querySelector('flt-semantics-placeholder')?.click()")
        }
        let steps: [(Int, String, () -> Void)] = [
            (8, "auth", { self.tapLabel("Войти по телефону") }),
            (11, "phone", { self.click(190, 445) }),
            (13, "", { self.type("+77000000000") }),
            (16, "phone-filled", { self.click(195, 805) }),
            (20, "password", { self.click(190, 435) }),
            (22, "", { self.type("violet comet fern 2048") }),
            (25, "", { self.click(195, 805) }),
            (29, "home", { self.verify("Сравнить пакеты"); self.tapLabel("Сравнить пакеты") }),
            (33, "birthdays", { self.verify("Праздники"); self.tapLabel("Сравнить пакеты") }),
            (37, "compare", { self.verify("HAPPY PARTY"); self.tapLabel("Что входит") }),
            (41, "detail", { self.verify("Что входит"); self.tapLabel("Узнать о свободной дате") }),
            (45, "request", { self.verify("Дата и гости") })
        ]
        for (delay, name, action) in steps {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(delay)) {
                if !name.isEmpty { self.snapshot(name) }
                action()
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 48) {
            print("WebKit issues:", self.issues)
            if self.issues.contains(where: { $0 != "CSP https://accounts.google.com/gsi/client" }) { exit(1) }
            NSApp.terminate(nil)
        }
    }

    private func js(_ source: String) {
        web.evaluateJavaScript(source) { result, error in
            if let error = error { print("JavaScript error", error); exit(1) }
            if let result = result { print(result) }
        }
    }

    private func tapLabel(_ label: String) {
        js("""
            (() => {
              const button = [...document.querySelectorAll('flt-semantics[role=button]')]
                .find(e => (e.getAttribute('aria-label') || e.textContent || '').includes('\(label)'));
              if (!button) return 'Missing button: \(label)';
              button.click(); return 'Tapped: \(label)';
            })()
            """)
    }

    private func verify(_ label: String) {
        web.evaluateJavaScript("""
            [...document.querySelectorAll('flt-semantics')].some(e =>
              (e.getAttribute('aria-label') || '').includes('\(label)') ||
              (e.textContent || '').includes('\(label)'))
            """) { result, error in
                if (result as? Bool) != true {
                    print("Missing screen", label, String(describing: error))
                    exit(1)
                }
            }
    }

    private func click(_ x: Int, _ y: Int) {
        js("""
            (() => {
              const target = document.elementFromPoint(\(x), \(y));
              if (!target) return 'Missing target';
              for (const type of ['pointerdown', 'pointerup'])
                target.dispatchEvent(new PointerEvent(type, {bubbles:true, composed:true,
                  clientX:\(x), clientY:\(y), pointerId:1, pointerType:'mouse',
                  isPrimary:true, button:0, buttons:type === 'pointerdown' ? 1 : 0}));
              return 'Clicked';
            })()
            """)
    }

    private func type(_ value: String) {
        js("document.execCommand('insertText', false, '\(value)')")
    }

    private func snapshot(_ name: String) {
        web.takeSnapshot(with: nil) { image, error in
            guard let data = image?.tiffRepresentation, let bitmap = NSBitmapImageRep(data: data),
                  let png = bitmap.representation(using: .png, properties: [:]) else {
                print("Snapshot failed", name, String(describing: error))
                exit(1)
            }
            do { try png.write(to: self.output.appendingPathComponent(name + ".png")) }
            catch { print(error); exit(1) }
        }
    }
}

guard CommandLine.arguments.count == 2 else {
    fatalError("Usage: swift home_webkit_smoke.swift <existing output directory>")
}
let app = NSApplication.shared
app.setActivationPolicy(.regular)
let smoke = HomeSmoke(output: URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true))
smoke.start()
app.run()
