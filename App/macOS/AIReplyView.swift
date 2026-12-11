import AppKit
import FolioAI
import FolioEditor
import SwiftUI
import WebKit

/// The AI sidebar's conversation, rendered in its own small `WKWebView` (not the preview's): replies go through
/// FolioEditor's Markdown → HTML and the preview's CSS, so headings, lists, code and tables look as they do in the
/// preview. The page (ai.html) loads nothing from the network: its CSP blocks remote resources and its script turns
/// images into links. Links open in the browser. While a reply streams the page is refreshed at most every 100 ms.
struct AIReplyView: NSViewRepresentable {
    let messages: [ConversationMessage]
    /// 「复制」 on a reply: its Markdown.
    let copy: (_ messageID: Int) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> WKWebView {
        context.coordinator.makeWebView()
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.copy = copy
        context.coordinator.show(messages)
    }

    static func dismantleNSView(_ webView: WKWebView, coordinator: Coordinator) {
        coordinator.tearDown()
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        static let pageURL = URL(string: "\(FolioFileSchemeHandler.scheme)://\(FolioFileSchemeHandler.appHost)/ai.html")!
        /// The fastest the page is refreshed while a reply streams.
        static let refreshInterval: Duration = .milliseconds(100)

        var copy: (Int) -> Void = { _ in }
        private weak var webView: WKWebView?
        /// Only the bundled page; no Vault (`vaultRoot` stays nil).
        private let files = FolioFileSchemeHandler(appRoot: AppResources.previewDirectory)
        private var isPageLoaded = false
        private var latest: [ConversationMessage] = []
        private var shown: [ConversationMessage]?
        private var lastRender: ContinuousClock.Instant?
        private var scheduled: Task<Void, Never>?
        /// Rendered HTML of replies that no longer change, by message id.
        private var finishedHTML: [Int: (text: String, html: String)] = [:]

        func makeWebView() -> WKWebView {
            let configuration = WKWebViewConfiguration()
            configuration.websiteDataStore = .nonPersistent()
            configuration.setURLSchemeHandler(files, forURLScheme: FolioFileSchemeHandler.scheme)
            configuration.userContentController.add(WeakMessageHandler(self), name: "folioAI")
            let webView = WKWebView(frame: .zero, configuration: configuration)
            webView.navigationDelegate = self
            webView.setValue(false, forKey: "drawsBackground")
            webView.load(URLRequest(url: Self.pageURL))
            self.webView = webView
            return webView
        }

        func tearDown() {
            scheduled?.cancel()
            webView?.configuration.userContentController.removeScriptMessageHandler(forName: "folioAI")
        }

        /// Shows `messages` now, or once 100 ms have passed since the last refresh.
        func show(_ messages: [ConversationMessage]) {
            latest = messages
            guard isPageLoaded, messages != shown, scheduled == nil else { return }
            let now = ContinuousClock.now
            if let lastRender, now - lastRender < Self.refreshInterval {
                let delay = Self.refreshInterval - (now - lastRender)
                scheduled = Task { [weak self] in
                    try? await Task.sleep(for: delay)
                    guard let self, !Task.isCancelled else { return }
                    scheduled = nil
                    render()
                }
            } else {
                render()
            }
        }

        private func render() {
            guard let webView, isPageLoaded, latest != shown else { return }
            shown = latest
            lastRender = .now
            let items = latest.map(item)
            webView.callAsyncJavaScript("folioAI.render(items)", arguments: ["items": items], in: nil, in: .page)
        }

        private func item(_ message: ConversationMessage) -> [String: Any] {
            var item: [String: Any] = ["id": message.id, "role": message.role.rawValue]
            switch message.kind {
            case .summarize:
                item["text"] = "总结这篇笔记"
            case let .explainSelection(selected):
                item["text"] = "解释选中的文字"
                item["selection"] = selected.count > 400 ? String(selected.prefix(400)) + "…" : selected
            case .question:
                item["text"] = message.text
            case .reply:
                item["html"] = html(of: message)
                item["streaming"] = message.status == .streaming
                item["copyable"] = message.status != .streaming && !message.text.isEmpty
                if let (status, isError) = Self.describe(message.status) {
                    item["status"] = status
                    item["isError"] = isError
                }
            }
            return item
        }

        private func html(of message: ConversationMessage) -> String {
            if let cached = finishedHTML[message.id], cached.text == message.text { return cached.html }
            let html = MarkdownRenderer.html(message.text)
            if message.status != .streaming { finishedHTML[message.id] = (message.text, html) }
            return html
        }

        /// The line under a reply: how it ended, when that's worth saying.
        private static func describe(_ status: ConversationMessage.Status?) -> (String, isError: Bool)? {
            switch status {
            case nil, .streaming?, .finished(.completed)?: nil
            case .finished(.maxTokens)?: ("达到输出上限，回复不完整", false)
            case .finished(.refused)?: ("模型拒绝回答", false)
            case .stopped?: ("已停止", false)
            case let .failed(error)?: (userMessage(for: error), true)
            }
        }

        // MARK: WKScriptMessageHandler

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String: Any], let id = body["copy"] as? Int else { return }
            copy(id)
        }

        // MARK: WKNavigationDelegate

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            isPageLoaded = true
            render()
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            isPageLoaded = false
            shown = nil
            webView.load(URLRequest(url: Self.pageURL))
        }

        /// The page never navigates: web and mail links open in the default apps, everything else is ignored.
        func webView(
            _ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void
        ) {
            if navigationAction.navigationType == .other, navigationAction.targetFrame?.isMainFrame != false,
               navigationAction.request.url == Self.pageURL {
                decisionHandler(.allow)
                return
            }
            if navigationAction.navigationType == .linkActivated, let url = navigationAction.request.url,
               ["http", "https", "mailto"].contains(url.scheme?.lowercased() ?? "") {
                NSWorkspace.shared.open(url)
            }
            decisionHandler(.cancel)
        }
    }
}

/// `WKUserContentController` keeps its handlers alive; this keeps it from keeping the coordinator alive too.
private final class WeakMessageHandler: NSObject, WKScriptMessageHandler {
    weak var handler: (any WKScriptMessageHandler)?

    init(_ handler: any WKScriptMessageHandler) {
        self.handler = handler
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        handler?.userContentController(controller, didReceive: message)
    }
}
