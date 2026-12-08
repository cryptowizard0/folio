import SwiftUI
import WebKit
import FolioReader

/// The EPUB reader: the book is unpacked to a local cache and shown one chapter (spine item) at a time in a
/// `WKWebView`, laid out in CSS columns so it reads as left/right pages. Pages turn with the arrow keys, Space,
/// Page Up/Down, a trackpad swipe or the toolbar; the table of contents jumps to chapters; font size, line spacing
/// and the white / sepia / dark themes are in the "Aa" popover.
/// The Reading position is `.epub(spine:progression:)`, reported on every page turn.
struct EPUBReaderView: View {
    let bookID: BookID
    let url: URL
    let initialPosition: ReadingPosition?
    let onPositionChange: (ReadingPosition) -> Void

    @State private var controller = EPUBReaderController()
    @State private var showsContents = false
    @State private var showsStyle = false
    @AppStorage("epubFontScale") private var fontScale = 100
    @AppStorage("epubLineHeight") private var lineHeight = 0.0 // 0: the book's own
    @AppStorage("epubTheme") private var theme = EPUBReaderTheme.white

    private var style: EPUBReaderStyle {
        EPUBReaderStyle(fontScale: fontScale, lineHeight: lineHeight > 0 ? lineHeight : nil, theme: theme)
    }

    var body: some View {
        HStack(spacing: 0) {
            if showsContents {
                EPUBContentsList(controller: controller)
                    .frame(width: 240)
                Divider()
            }
            ZStack {
                Color(nsColor: NSColor(hex: theme.background))
                EPUBWebViewRepresentable(controller: controller, style: style)
                    .opacity(controller.isReady ? 1 : 0)
                switch controller.phase {
                case .unpacking:
                    ProgressView()
                case .failed(let message):
                    ContentUnavailableView("无法打开这本 EPUB", systemImage: "exclamationmark.triangle",
                                           description: Text(message))
                case .ready:
                    EmptyView()
                }
            }
        }
        .task {
            controller.onPositionChange = onPositionChange
            await controller.open(url, bookID: bookID, at: initialPosition)
        }
        .onChange(of: style) { _, style in controller.apply(style) }
        .toolbar {
            ToolbarItemGroup {
                Toggle(isOn: $showsContents) { Label("目录", systemImage: "sidebar.left") }
                    .help("目录")
                    .disabled(controller.contents.isEmpty)
                ControlGroup {
                    Button("上一页", systemImage: "chevron.left") { controller.previousPage() }
                        .disabled(!controller.canGoBack)
                    Button("下一页", systemImage: "chevron.right") { controller.nextPage() }
                        .disabled(!controller.canGoForward)
                }
                Text(controller.pageLabel)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 64)
                    .help(controller.chapterTitle ?? "")
                Button("排版", systemImage: "textformat.size") { showsStyle.toggle() }
                    .help("字号、行距和主题")
                    .popover(isPresented: $showsStyle, arrowEdge: .bottom) {
                        EPUBStylePopover(fontScale: $fontScale, lineHeight: $lineHeight, theme: $theme)
                    }
            }
        }
    }
}

// MARK: - Controller

/// Owns the open book and the web view: which chapter and page is showing, page turning, jumps, and reporting the
/// Reading position.
@MainActor @Observable
final class EPUBReaderController {
    enum Phase: Equatable {
        case unpacking
        case ready
        case failed(String)
    }

    /// How a chapter should open.
    enum Target {
        case progression(Double)
        case end
        case fragment(String)
    }

    private(set) var phase = Phase.unpacking
    private(set) var book: EPUBBook?
    private(set) var spineIndex = 0
    private(set) var page = 0
    /// 0 while a chapter is loading; page turns wait for it.
    private(set) var pageCount = 0
    private(set) var contents: [EPUBContentsRow] = []

    @ObservationIgnored let schemeHandler = EPUBSchemeHandler()
    @ObservationIgnored let messages = EPUBMessageProxy()
    @ObservationIgnored weak var webView: EPUBWebView?
    @ObservationIgnored var onPositionChange: (ReadingPosition) -> Void = { _ in }
    @ObservationIgnored private var lastReported: ReadingPosition?
    @ObservationIgnored private var initialTarget: (spine: Int, target: Target)?

    init() {
        messages.controller = self
    }

    var isReady: Bool { phase == .ready }
    var canGoBack: Bool { pageCount > 0 && (page > 0 || spineIndex > 0) }
    var canGoForward: Bool { pageCount > 0 && (page + 1 < pageCount || spineIndex + 1 < (book?.spine.count ?? 0)) }

    var pageLabel: String {
        guard let book, pageCount > 0 else { return "" }
        return "\(spineIndex + 1)/\(book.spine.count) 章 · \(page + 1)/\(pageCount)"
    }

    /// The title of the table-of-contents entry for the chapter showing.
    var chapterTitle: String? {
        contents.last { $0.spineIndex == spineIndex }?.title
    }

    /// Unpacks the Book (if it isn't cached yet), parses it and shows the Reading position.
    func open(_ url: URL, bookID: BookID, at position: ReadingPosition?) async {
        let result = await Task.detached(priority: .userInitiated) {
            Result { try EPUBCache.unpacked(url, id: bookID) }
        }.value
        switch result {
        case .success(let (directory, book)):
            guard !book.spine.isEmpty else {
                phase = .failed("书里没有可读的章节")
                return
            }
            self.book = book
            contents = EPUBContentsRow.rows(book.toc)
            schemeHandler.root = directory
            schemeHandler.mediaTypes = Dictionary(book.manifest.map { ($0.path, $0.mediaType) },
                                                  uniquingKeysWith: { first, _ in first })
            phase = .ready
            if case .epub(let spine, let progression) = position, book.spine.indices.contains(spine) {
                initialTarget = (spine, .progression(progression))
                lastReported = position
            } else {
                initialTarget = (0, .progression(0))
            }
            loadInitialChapterIfPossible()
        case .failure(let error):
            phase = .failed(error.localizedDescription)
        }
    }

    /// Called once the book is parsed and once the web view exists; loads the first chapter when both are there.
    func loadInitialChapterIfPossible() {
        guard webView != nil, book != nil, let (spine, target) = initialTarget else { return }
        initialTarget = nil
        load(spine: spine, target: target)
    }

    func load(spine index: Int, target: Target) {
        guard let book, let webView, book.spine.indices.contains(index) else { return }
        var fragment: String?
        var query: [URLQueryItem] = []
        switch target {
        case .progression(let progression):
            query = [URLQueryItem(name: "folio-at", value: String(min(max(progression, 0), 1)))]
        case .end:
            query = [URLQueryItem(name: "folio-at", value: "end")]
        case .fragment(let id):
            fragment = id
        }
        guard let url = EPUBSchemeHandler.url(path: book.spine[index].path, fragment: fragment, query: query)
        else { return }
        spineIndex = index
        page = 0
        pageCount = 0
        webView.load(URLRequest(url: url))
    }

    // MARK: Page turning

    func nextPage() {
        guard pageCount > 0 else { return }
        if page + 1 < pageCount {
            show(page: page + 1)
        } else if let book, spineIndex + 1 < book.spine.count {
            load(spine: spineIndex + 1, target: .progression(0))
        }
    }

    func previousPage() {
        guard pageCount > 0 else { return }
        if page > 0 {
            show(page: page - 1)
        } else if spineIndex > 0 {
            load(spine: spineIndex - 1, target: .end)
        }
    }

    private func show(page newPage: Int) {
        page = newPage
        reportPosition()
        webView?.callAsyncJavaScript("window.folio.goTo(page)", arguments: ["page": newPage], in: nil,
                                     in: EPUBWebView.world, completionHandler: nil)
    }

    /// A table-of-contents entry or a link to another chapter.
    func go(toSpine index: Int, fragment: String?) {
        if index == spineIndex, pageCount > 0, let fragment {
            webView?.callAsyncJavaScript("return window.folio.goToFragment(id)", arguments: ["id": fragment], in: nil,
                                         in: EPUBWebView.world) { [weak self] result in
                guard let self, case .success(let value) = result, let page = value as? Int else { return }
                self.page = page
                self.reportPosition()
            }
        } else {
            load(spine: index, target: fragment.map(Target.fragment) ?? .progression(0))
        }
    }

    /// A link the reader clicked that leaves the chapter: another chapter of the book, or the web.
    func follow(_ url: URL) {
        if let path = EPUBSchemeHandler.path(of: url) {
            if let book, let index = book.spineIndex(of: path) {
                go(toSpine: index, fragment: url.fragment(percentEncoded: false))
            }
        } else if let scheme = url.scheme?.lowercased(), ["http", "https", "mailto"].contains(scheme) {
            NSWorkspace.shared.open(url)
        }
    }

    func apply(_ style: EPUBReaderStyle) {
        webView?.applyUserScript(style: style)
        webView?.callAsyncJavaScript("window.folio && window.folio.applyStyle(style)",
                                     arguments: ["style": EPUBReaderScript.styleArgument(style)], in: nil,
                                     in: EPUBWebView.world, completionHandler: nil)
    }

    // MARK: From the page

    func didLayout(page: Int, pageCount: Int) {
        self.pageCount = max(pageCount, 1)
        self.page = min(max(page, 0), self.pageCount - 1)
        reportPosition()
    }

    /// The chapter failed to load: let the reader page on past it.
    func didFailToLoad() {
        if pageCount == 0 { pageCount = 1 }
    }

    private func reportPosition() {
        guard pageCount > 0 else { return }
        let progression = Double(page) / Double(pageCount)
        let position = ReadingPosition.epub(spine: spineIndex, progression: progression)
        // The page a restored position lands on maps back to (about) the same progression: don't rewrite it.
        if case .epub(let spine, let saved) = lastReported, spine == spineIndex,
           Int(saved * Double(pageCount) + 1e-6) == page { return }
        lastReported = position
        onPositionChange(position)
    }
}

/// Receives the injected script's messages (the content controller retains its handlers, so this holds the
/// controller weakly).
@MainActor
final class EPUBMessageProxy: NSObject, WKScriptMessageHandler {
    weak var controller: EPUBReaderController?

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], body["type"] as? String == "layout",
              let page = body["page"] as? Int, let pageCount = body["pageCount"] as? Int else { return }
        controller?.didLayout(page: page, pageCount: pageCount)
    }
}

// MARK: - Web view

/// `WKWebView` that turns pages with the keyboard and trackpad instead of scrolling.
final class EPUBWebView: WKWebView {
    static let world = WKContentWorld.world(name: "folio-reader")

    weak var controller: EPUBReaderController?
    private var swipeDistance: CGFloat = 0
    private var swipeTurned = false
    private var lastWheelTurn = Date.distantPast

    override var acceptsFirstResponder: Bool { true }

    func applyUserScript(style: EPUBReaderStyle) {
        let content = configuration.userContentController
        content.removeAllUserScripts()
        content.addUserScript(WKUserScript(source: EPUBReaderScript.source(style: style), injectionTime: .atDocumentEnd,
                                           forMainFrameOnly: true, in: Self.world))
    }

    override func keyDown(with event: NSEvent) {
        guard let controller, event.modifierFlags.intersection([.command, .control, .option]).isEmpty else {
            super.keyDown(with: event)
            return
        }
        switch Int(event.keyCode) {
        case 124, 125, 121: controller.nextPage()          // →, ↓, Page Down
        case 123, 126, 116: controller.previousPage()      // ←, ↑, Page Up
        case 49: event.modifierFlags.contains(.shift) ? controller.previousPage() : controller.nextPage() // Space
        default: super.keyDown(with: event)
        }
    }

    /// Trackpad: one page per swipe (horizontal or vertical), momentum ignored. Mouse wheel: one page per notch.
    override func scrollWheel(with event: NSEvent) {
        guard let controller else { return }
        if !event.momentumPhase.isEmpty { return }
        if event.phase.isEmpty {
            // A mouse wheel: no gesture phases.
            let delta = abs(event.scrollingDeltaY) >= abs(event.scrollingDeltaX) ? event.scrollingDeltaY : event.scrollingDeltaX
            guard delta != 0, Date().timeIntervalSince(lastWheelTurn) > 0.25 else { return }
            lastWheelTurn = Date()
            delta < 0 ? controller.nextPage() : controller.previousPage()
            return
        }
        if event.phase.contains(.began) {
            swipeDistance = 0
            swipeTurned = false
        }
        let delta = abs(event.scrollingDeltaX) >= abs(event.scrollingDeltaY) ? event.scrollingDeltaX : event.scrollingDeltaY
        swipeDistance += delta
        if !swipeTurned, abs(swipeDistance) > 40 {
            swipeTurned = true
            swipeDistance < 0 ? controller.nextPage() : controller.previousPage()
        }
    }
}

private struct EPUBWebViewRepresentable: NSViewRepresentable {
    let controller: EPUBReaderController
    let style: EPUBReaderStyle

    func makeCoordinator() -> Coordinator { Coordinator(controller: controller) }

    func makeNSView(context: Context) -> EPUBWebView {
        let configuration = WKWebViewConfiguration()
        configuration.setURLSchemeHandler(controller.schemeHandler, forURLScheme: EPUBSchemeHandler.scheme)
        // The book's own scripts don't run; the reader's script runs in its own world.
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        configuration.userContentController.add(controller.messages, contentWorld: EPUBWebView.world,
                                                name: EPUBReaderScript.messageHandler)
        let view = EPUBWebView(frame: .zero, configuration: configuration)
        view.applyUserScript(style: style)
        view.underPageBackgroundColor = NSColor(hex: style.theme.background)
        view.navigationDelegate = context.coordinator
        view.controller = controller
        controller.webView = view
        controller.loadInitialChapterIfPossible()
        DispatchQueue.main.async { view.window?.makeFirstResponder(view) }
        return view
    }

    func updateNSView(_ view: EPUBWebView, context: Context) {
        view.underPageBackgroundColor = NSColor(hex: style.theme.background)
    }

    static func dismantleNSView(_ view: EPUBWebView, coordinator: Coordinator) {
        view.configuration.userContentController.removeAllScriptMessageHandlers()
        view.stopLoading()
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        let controller: EPUBReaderController

        init(controller: EPUBReaderController) {
            self.controller = controller
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
            guard action.navigationType == .linkActivated, let url = action.request.url else {
                decisionHandler(.allow)
                return
            }
            decisionHandler(.cancel)
            controller.follow(url)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
            controller.didFailToLoad()
        }

        /// The web content process died: reload the chapter instead of leaving a blank page.
        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            webView.reload()
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
            controller.didFailToLoad()
        }
    }
}

// MARK: - Table of contents

/// One line of the table of contents, flattened for a list.
struct EPUBContentsRow: Identifiable, Hashable {
    let id: Int
    let title: String
    let level: Int
    let spineIndex: Int?
    let fragment: String?

    static func rows(_ entries: [EPUBBook.TOCEntry]) -> [EPUBContentsRow] {
        var rows: [EPUBContentsRow] = []
        func walk(_ entries: [EPUBBook.TOCEntry], level: Int) {
            for entry in entries {
                rows.append(EPUBContentsRow(id: rows.count, title: entry.title, level: level,
                                            spineIndex: entry.spineIndex, fragment: entry.fragment))
                walk(entry.children, level: level + 1)
            }
        }
        walk(entries, level: 0)
        return rows
    }
}

private struct EPUBContentsList: View {
    let controller: EPUBReaderController

    var body: some View {
        List(controller.contents) { row in
            Button {
                if let spine = row.spineIndex { controller.go(toSpine: spine, fragment: row.fragment) }
            } label: {
                Text(row.title)
                    .lineLimit(2)
                    .padding(.leading, CGFloat(row.level) * 12)
                    .fontWeight(row.spineIndex == controller.spineIndex ? .semibold : .regular)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(row.spineIndex == nil)
        }
        .listStyle(.sidebar)
    }
}

// MARK: - Typography and theme

private struct EPUBStylePopover: View {
    @Binding var fontScale: Int
    @Binding var lineHeight: Double
    @Binding var theme: EPUBReaderTheme

    static let fontScales = 70...200
    static let lineHeights: [Double] = [0, 1.4, 1.6, 1.8, 2.0]

    var body: some View {
        Form {
            LabeledContent("字号") {
                HStack {
                    Button("缩小", systemImage: "textformat.size.smaller") { fontScale = max(fontScale - 10, Self.fontScales.lowerBound) }
                        .disabled(fontScale <= Self.fontScales.lowerBound)
                    Text("\(fontScale)%")
                        .monospacedDigit()
                        .frame(minWidth: 44)
                    Button("放大", systemImage: "textformat.size.larger") { fontScale = min(fontScale + 10, Self.fontScales.upperBound) }
                        .disabled(fontScale >= Self.fontScales.upperBound)
                }
                .labelStyle(.iconOnly)
            }
            Picker("行距", selection: $lineHeight) {
                ForEach(Self.lineHeights, id: \.self) { value in
                    Text(value == 0 ? "原书" : String(format: "%.1f", value)).tag(value)
                }
            }
            Picker("主题", selection: $theme) {
                ForEach(EPUBReaderTheme.allCases) { theme in
                    Text(theme.label).tag(theme)
                }
            }
            .pickerStyle(.segmented)
        }
        .formStyle(.grouped)
        .frame(width: 300)
    }
}

private extension NSColor {
    /// `#rrggbb`.
    convenience init(hex: String) {
        let value = Int(hex.dropFirst(), radix: 16) ?? 0xffffff
        self.init(srgbRed: CGFloat((value >> 16) & 0xff) / 255, green: CGFloat((value >> 8) & 0xff) / 255,
                  blue: CGFloat(value & 0xff) / 255, alpha: 1)
    }
}
