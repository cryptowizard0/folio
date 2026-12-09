import AppKit
import FolioCore
import FolioEditor
import Observation
import WebKit

/// Owns the one preview `WKWebView`. It is created the first time a Note is shown in Preview or Split (not at
/// launch: loading WebKit and starting its helper processes was most of a cold start, docs/perf.md) and is never
/// destroyed after that; switching Notes only swaps the content through JavaScript. Markdown is rendered with
/// cmark-gfm off the main thread. Local images come through `FolioFileSchemeHandler`, resolved against the Note's
/// folder.
@MainActor @Observable
final class PreviewController: NSObject, WKNavigationDelegate {
    /// nil until the first `show`. Observed, so `PreviewView` picks it up once it exists.
    private(set) var webView: WKWebView?
    @ObservationIgnored private let files: FolioFileSchemeHandler
    @ObservationIgnored private var isPageLoaded = false
    /// JavaScript calls waiting for the page to finish loading (the latest render, the font size…).
    @ObservationIgnored private var pendingCalls: [(script: String, arguments: [String: Any], completion: (@MainActor () -> Void)?)] = []
    @ObservationIgnored private var rendered: (body: String, base: URL)?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var debounceTask: Task<Void, Never>?
    /// Re-applied when the page has to be reloaded (see `webViewWebContentProcessDidTerminate`).
    @ObservationIgnored private var fontSize: Double?
    @ObservationIgnored private var protoCSS: String? // PROTOTYPE

    /// How long split mode waits after the last keystroke before refreshing.
    static let refreshDelay: Duration = .milliseconds(300)

    override init() {
        files = FolioFileSchemeHandler(appRoot: AppResources.previewDirectory)
        super.init()
    }

    /// Creates the web view and starts loading preview.html. Calls made meanwhile wait in `pendingCalls`.
    private func makeWebViewIfNeeded() {
        guard webView == nil else { return }
        let state = Signposts.signposter.beginInterval("Create preview web view")
        defer { Signposts.signposter.endInterval("Create preview web view", state) }
        let configuration = WKWebViewConfiguration()
        configuration.setURLSchemeHandler(files, forURLScheme: FolioFileSchemeHandler.scheme)
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = self
        webView.setValue(false, forKey: "drawsBackground") // let the window background show through
        webView.load(URLRequest(url: FolioFileSchemeHandler.pageURL))
        self.webView = webView
        if let fontSize { call("folio.setFontSize(size)", ["size": fontSize]) }
        if let protoCSS { setProtoCSS(protoCSS) }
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
        makeWebViewIfNeeded()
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
        guard webView != nil else { return }
        call("folio.render(html, base)", ["html": "", "base": FolioFileSchemeHandler.vaultURL(directory: "").absoluteString])
    }

    /// PROTOTYPE: injects the theme's CSS overrides.
    func setProtoCSS(_ css: String) {
        protoCSS = css
        guard webView != nil else { return }
        call("let s = document.getElementById('proto-theme') || document.head.appendChild(document.createElement('style')); s.id = 'proto-theme'; s.textContent = css;", ["css": css])
    }

    func setFontSize(_ size: Double) {
        fontSize = size
        guard webView != nil else { return } // applied when the web view is made
        call("folio.setFontSize(size)", ["size": size])
    }

    /// Split mode: scrolls so the preview shows what the editor shows from `line` (1-based) on.
    func scrollToLine(_ line: Int, lineCount: Int) {
        guard webView != nil else { return }
        call("folio.scrollToLine(line, lineCount)", ["line": line, "lineCount": lineCount])
    }

    func stopScrollSync() {
        guard webView != nil else { return }
        call("folio.stopScrollSync()", [:])
    }

    /// `completion` runs on the main actor once the page has run `script`.
    private func call(_ script: String, _ arguments: [String: Any], completion: (@MainActor () -> Void)? = nil) {
        guard isPageLoaded, let webView else {
            pendingCalls.append((script, arguments, completion))
            return
        }
        webView.callAsyncJavaScript(script, arguments: arguments, in: nil, in: .page) { _ in
            MainActor.assumeIsolated { completion?() }
        }
    }

    // MARK: - WKNavigationDelegate

    /// The web content process died (or WebKit couldn't start one). WebKit only reloads a page that is on screen,
    /// and this one starts loading before it is attached to a window, so a failure then used to leave the preview
    /// blank for the rest of the session. Reload the page and put back what it was showing.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        isPageLoaded = false
        pendingCalls = [] // they were meant for the page that is gone
        webView.load(URLRequest(url: FolioFileSchemeHandler.pageURL))
        if let fontSize { call("folio.setFontSize(size)", ["size": fontSize]) }
        if let protoCSS { setProtoCSS(protoCSS) }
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
