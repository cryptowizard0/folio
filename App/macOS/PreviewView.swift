import AppKit
import SwiftUI
import WebKit

/// Hosts the app's single, long-lived preview web view. Each instance just re-parents it, so switching
/// View modes or Notes never reloads the page. Until the first Note is shown there is no web view yet and the
/// container stays empty.
struct PreviewView: NSViewRepresentable {
    let controller: PreviewController

    func makeNSView(context: Context) -> NSView {
        let container = NSView()
        attach(to: container)
        return container
    }

    func updateNSView(_ container: NSView, context: Context) {
        // Reading `webView` here also makes SwiftUI call this again once the controller creates it.
        if let webView = controller.webView, webView.superview !== container { attach(to: container) }
    }

    static func dismantleNSView(_ container: NSView, coordinator: ()) {
        // Another PreviewView may already have taken the web view; only detach it from this container.
        for subview in container.subviews where subview is WKWebView { subview.removeFromSuperview() }
    }

    private func attach(to container: NSView) {
        guard let webView = controller.webView else { return }
        webView.removeFromSuperview()
        webView.frame = container.bounds
        webView.autoresizingMask = [.width, .height]
        container.addSubview(webView)
    }
}
