import AppKit
import WebKit

final class BranchSmoke: NSObject, WKScriptMessageHandler {
    private var web: WKWebView!
    private var window: NSWindow!
    private let output: URL
    private var branchOpened = false
    private var catalog = false

    init(output: URL) {
        self.output = output
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        fail("External font blocked: \(message.body)")
    }

    func start(url: URL) {
        catalog = url.query?.contains("view=catalog") == true
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.userContentController.add(self, name: "fontViolation")
        config.userContentController.addUserScript(WKUserScript(source: """
            addEventListener('securitypolicyviolation', e => {
              if (e.blockedURI.includes('fonts.gstatic.com')) {
                window.webkit.messageHandlers.fontViolation.postMessage(e.blockedURI);
              }
            });
            """, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        web = WKWebView(frame: NSRect(x: 0, y: 0, width: 390, height: 844), configuration: config)
        window = NSWindow(contentRect: web.frame, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "BoomBala branch preview smoke"
        window.contentView = web
        window.makeKeyAndOrderFront(nil)
        web.load(URLRequest(url: url))
        DispatchQueue.main.asyncAfter(deadline: .now() + 90) {
            self.fail("WebKit preview timed out")
        }
        if catalog {
            DispatchQueue.main.asyncAfter(deadline: .now() + 20) {
                self.saveSnapshot("webkit-catalog.png") {
                    self.openCatalogBranch()
                }
            }
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.checkFrame() }
    }

    private func checkFrame() {
        web.takeSnapshot(with: nil) { image, error in
            guard let data = image?.tiffRepresentation, let bitmap = NSBitmapImageRep(data: data) else {
                self.fail("Snapshot failed: \(String(describing: error))")
                return
            }
            var matching = 0
            for y in stride(from: 0, to: bitmap.pixelsHigh / 3, by: 8) {
                for x in stride(from: 0, to: bitmap.pixelsWide, by: 8) {
                    if self.branchOpened && (y < bitmap.pixelsHigh / 12 || x < bitmap.pixelsWide / 5 || x > bitmap.pixelsWide * 4 / 5) {
                        continue
                    }
                    guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
                    if self.branchOpened {
                        if color.redComponent > 0.7 && color.greenComponent > 0.25 && color.blueComponent < 0.4 {
                            matching += 1
                        }
                    } else if color.redComponent < 0.4 && color.greenComponent < 0.4 && color.blueComponent < 0.4 {
                        matching += 1
                    }
                }
            }
            guard matching > 30 else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.checkFrame() }
                return
            }
            let name = self.branchOpened ? "webkit-branch.png" : "webkit-home.png"
            do {
                guard let png = bitmap.representation(using: .png, properties: [:]) else {
                    self.fail("PNG encoding failed")
                    return
                }
                try png.write(to: self.output.appendingPathComponent(name))
            } catch {
                self.fail("Cannot save \(name): \(error)")
                return
            }
            if self.branchOpened {
                print("WebKit home and branch rendered, including branch artwork.")
                NSApp.terminate(nil)
                return
            }
            self.branchOpened = true
            self.web.evaluateJavaScript("""
                (() => {
                  const target = document.elementFromPoint(90, 80);
                  if (!target) return false;
                  for (const type of ['pointerdown', 'pointerup']) {
                    target.dispatchEvent(new PointerEvent(type, {
                      bubbles: true, composed: true, clientX: 90, clientY: 80,
                      pointerId: 1, pointerType: 'mouse', isPrimary: true,
                      button: 0, buttons: type === 'pointerdown' ? 1 : 0
                    }));
                  }
                  return true;
                })()
                """) { result, error in
                guard (result as? Bool) == true else {
                    self.fail("Branch click failed: \(String(describing: error))")
                    return
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self.checkFrame() }
            }
        }
    }

    private func saveSnapshot(_ name: String, then: @escaping () -> Void) {
        web.takeSnapshot(with: nil) { image, error in
            guard let data = image?.tiffRepresentation,
                  let bitmap = NSBitmapImageRep(data: data),
                  let png = bitmap.representation(using: .png, properties: [:]) else {
                self.fail("Snapshot failed: \(String(describing: error))")
                return
            }
            var purple = 0
            var orange = 0
            for y in stride(from: 0, to: bitmap.pixelsHigh / 3, by: 8) {
                for x in stride(from: 0, to: bitmap.pixelsWide, by: 8) {
                    guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
                    if color.blueComponent > 0.65 && color.redComponent > 0.25 && color.greenComponent < 0.4 {
                        purple += 1
                    }
                    if color.redComponent > 0.7 && color.greenComponent > 0.25 && color.blueComponent < 0.4 {
                        orange += 1
                    }
                }
            }
            guard purple > 30 && (name != "webkit-branch.png" || orange > 30) else {
                self.fail("Expected artwork is missing from \(name)")
                return
            }
            do {
                try png.write(to: self.output.appendingPathComponent(name))
                then()
            } catch {
                self.fail("Cannot save \(name): \(error)")
            }
        }
    }

    private func openCatalogBranch() {
        web.evaluateJavaScript("""
            (() => {
              const target = document.elementFromPoint(195, 235);
              if (!target) return false;
              for (const type of ['pointerdown', 'pointerup']) {
                target.dispatchEvent(new PointerEvent(type, {
                  bubbles: true, composed: true, clientX: 195, clientY: 235,
                  pointerId: 1, pointerType: 'mouse', isPrimary: true,
                  button: 0, buttons: type === 'pointerdown' ? 1 : 0
                }));
              }
              return true;
            })()
            """) { result, error in
                guard (result as? Bool) == true else {
                    self.fail("Branch click failed: \(String(describing: error))")
                    return
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
                    self.saveSnapshot("webkit-branch.png") {
                        print("Catalog and branch snapshots saved for visual inspection.")
                        NSApp.terminate(nil)
                    }
                }
            }
    }

    private func fail(_ message: String) {
        fputs(message + "\n", stderr)
        exit(1)
    }
}

guard CommandLine.arguments.count == 3, let url = URL(string: CommandLine.arguments[1]),
      url.scheme == "http", url.host == "127.0.0.1" || url.host == "localhost" else {
    fatalError("Usage: swift branch_webkit_smoke.swift <local URL> <existing output directory>")
}
let app = NSApplication.shared
app.setActivationPolicy(.regular)
let smoke = BranchSmoke(output: URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true))
smoke.start(url: url)
app.run()
