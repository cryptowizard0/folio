import AppKit
import FolioCore
import FolioEditor
import Observation
import WebKit

/// Owns the one preview `WKWebView`. It is created and loads preview.html at launch and is never destroyed;
/// switching Notes only swaps the content through JavaScript. Markdown is rendered with cmark-gfm off the main
/// thread. Local images come through `FolioFileSchemeHandler`, resolved against the Note's folder.
@MainActor @Observable
final class PreviewController: NSObject, WKNavigationDelegate {
    @ObservationIgnored let webView: WKWebView
    @ObservationIgnored private let files: FolioFileSchemeHandler
    @ObservationIgnored private var isPageLoaded = false
    /// JavaScript calls waiting for the page to finish loading (the latest render, the font size…).
    @ObservationIgnored private var pendingCalls: [(script: String, arguments: [String: Any], completion: (@MainActor () -> Void)?)] = []
    @ObservationIgnored private var rendered: (body: String, base: URL)?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var debounceTask: Task<Void, Never>?
    /// Re-applied when the page has to be reloaded (see `webViewWebContentProcessDidTerminate`).
    @ObservationIgnored private var fontSize: Double?

    /// How long split mode waits after the last keystroke before refreshing.
    static let refreshDelay: Duration = .milliseconds(300)

    override init() {
        files = FolioFileSchemeHandler(appRoot: AppResources.previewDirectory)
        let configuration = WKWebViewConfiguration()
        configuration.setURLSchemeHandler(files, forURLScheme: FolioFileSchemeHandler.scheme)
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        webView.navigationDelegate = self
        webView.setValue(false, forKey: "drawsBackground") // let the window background show through
        webView.load(URLRequest(url: FolioFileSchemeHandler.pageURL))
    }

    /// Shows `body` of the Note `id` now (opening a Note, switching to Preview or Split).
    /// Does nothing if exactly this is already showing.
    func show(_ body: String, of id: NoteID, vaultRoot: URL?) {
        debounceTask?.cancel()
        files.vaultRoot = vaultRoot
        let base = FolioFileSchemeHandler.vaultURL(directory: (id.path as NSString).deletingLastPathComponent)
        guard rendered?.body != body || rendered?.base != base else {
            Signposts.noteShown(id, in: "preview") // already on screen, e.g. two Notes with the same text
            return
        }
        rendered = (body, base)
        generation += 1
        let current = generation
        let switchID = Signposts.pendingNoteSwitch(to: id)
        let render = Signposts.signposter.beginInterval("Preview render")
        Task {
            let html = await Task.detached(priority: .userInitiated) { MarkdownRenderer.html(body) }.value
            guard current == generation else { // a newer render superseded this one
                Signposts.signposter.endInterval("Preview render", render, "superseded")
                return
            }
            call("folio.render(html, base)", ["html": html, "base": base.absoluteString]) {
                Signposts.signposter.endInterval("Preview render", render)
                if let switchID { Signposts.noteShown(id, in: "preview", switchID: switchID) }
            }
        }
    }

    /// Split mode while typing: refreshes 300 ms after the last change.
    func showSoon(_ body: String, of id: NoteID, vaultRoot: URL?) {
        debounceTask?.cancel()
        debounceTask = Task {
            try? await Task.sleep(for: Self.refreshDelay)
            guard !Task.isCancelled else { return }
            show(body, of: id, vaultRoot: vaultRoot)
        }
    }

    /// Drops the shown content (no Note open), so the next `show` always renders.
    func clear() {
        debounceTask?.cancel()
        generation += 1
        rendered = nil
        call("folio.render(html, base)", ["html": "", "base": FolioFileSchemeHandler.vaultURL(directory: "").absoluteString])
    }

    func setFontSize(_ size: Double) {
        fontSize = size
        call("folio.setFontSize(size)", ["size": size])
    }

    /// Split mode: scrolls so the preview shows what the editor shows from `line` (1-based) on.
    func scrollToLine(_ line: Int, lineCount: Int) {
        call("folio.scrollToLine(line, lineCount)", ["line": line, "lineCount": lineCount])
    }

    func stopScrollSync() {
        call("folio.stopScrollSync()", [:])
    }

    /// `completion` runs on the main actor once the page has run `script`.
    private func call(_ script: String, _ arguments: [String: Any], completion: (@MainActor () -> Void)? = nil) {
        guard isPageLoaded else {
            pendingCalls.append((script, arguments, completion))
            return
        }
        webView.callAsyncJavaScript(script, arguments: arguments, in: nil, in: .page) { _ in
            MainActor.assumeIsolated { completion?() }
        }
    }

    // MARK: - WKNavigationDelegate

    /// The web content process died (or WebKit couldn't start one). WebKit only reloads a page that is on screen,
    /// and this one is created at launch before it is shown, so a failure then used to leave the preview blank for
    /// the rest of the session. Reload the page and put back what it was showing.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        isPageLoaded = false
        pendingCalls = [] // they were meant for the page that is gone
        webView.load(URLRequest(url: FolioFileSchemeHandler.pageURL))
        if let fontSize { call("folio.setFontSize(size)", ["size": fontSize]) }
        guard let (body, base) = rendered else { return }
        generation += 1
        let current = generation
        Task {
            let html = await Task.detached(priority: .userInitiated) { MarkdownRenderer.html(body) }.value
            guard current == generation else { return }
            call("folio.render(html, base)", ["html": html, "base": base.absoluteString]) // runs once the page loads
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isPageLoaded = true
        let calls = pendingCalls
        pendingCalls = []
        for (script, arguments, completion) in calls { call(script, arguments, completion: completion) }
    }

    /// The page itself never navigates away: web links open in the browser, everything else is ignored.
    func webView(
        _ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void
    ) {
        guard navigationAction.navigationType == .other, navigationAction.targetFrame?.isMainFrame != false,
              navigationAction.request.url == FolioFileSchemeHandler.pageURL
        else {
            if navigationAction.navigationType == .linkActivated, let url = navigationAction.request.url,
               ["http", "https", "mailto"].contains(url.scheme?.lowercased() ?? "") {
                NSWorkspace.shared.open(url)
            }
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }
}
