// A window with a web view, as Tauri makes one. Prints what compare/measure.js reports.
import AppKit
import WebKit

final class Receiver: NSObject, WKScriptMessageHandler {
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        print(message.body as? String ?? "FAILED: no text")
        exit(0)
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let configuration = WKWebViewConfiguration()
configuration.websiteDataStore = .nonPersistent()
configuration.userContentController.add(Receiver(), name: "done")
let window = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 1600, height: 1000), styleMask: [.titled, .resizable], backing: .buffered, defer: false)
window.contentView = WKWebView(frame: .zero, configuration: configuration)
window.level = .floating
window.orderFrontRegardless()
(window.contentView as! WKWebView).load(URLRequest(url: URL(string: "http://127.0.0.1:\(CommandLine.arguments[1])/")!))
// Never left waiting for a page that does not come.
DispatchQueue.main.asyncAfter(deadline: .now() + 120) { print("FAILED: took too long"); exit(1) }
app.run()
