import PDFKit
import SwiftUI
import FolioReader

/// The PDF reader: PDFKit's `PDFView` with page turning (arrow keys / Page Up/Down / buttons), zoom, the
/// document outline as a table of contents, and single-page vs continuous scrolling.
/// The Reading position is the 0-based page index, reported on every page change.
struct PDFReaderView: View {
    let url: URL
    let initialPosition: ReadingPosition?
    let onPositionChange: (ReadingPosition) -> Void

    @State private var controller = PDFReaderController()
    @State private var showsOutline = false
    @AppStorage("pdfContinuousScroll") private var continuous = true

    var body: some View {
        HStack(spacing: 0) {
            if showsOutline {
                PDFOutlineList(controller: controller)
                    .frame(width: 240)
                Divider()
            }
            PDFKitView(url: url, initialPage: initialPage, continuous: continuous, controller: controller,
                       onPageChange: { onPositionChange(.page($0)) })
        }
        .overlay {
            if controller.failedToOpen {
                ContentUnavailableView("无法打开这个 PDF", systemImage: "exclamationmark.triangle")
            }
        }
        .toolbar {
            ToolbarItemGroup {
                Toggle(isOn: $showsOutline) { Label("目录", systemImage: "sidebar.left") }
                    .help("目录")
                    .disabled(controller.outline.isEmpty)
                Picker("显示方式", selection: $continuous) {
                    Label("连续滚动", systemImage: "rectangle.grid.1x2").tag(true)
                    Label("单页", systemImage: "rectangle.portrait").tag(false)
                }
                .pickerStyle(.segmented)
                .help("单页 / 连续滚动")
                ControlGroup {
                    Button("上一页", systemImage: "chevron.up") { controller.previousPage() }
                        .disabled(controller.pageIndex == 0)
                    Button("下一页", systemImage: "chevron.down") { controller.nextPage() }
                        .disabled(controller.pageIndex + 1 >= controller.pageCount)
                }
                Text(controller.pageCount == 0 ? "" : "\(controller.pageIndex + 1) / \(controller.pageCount)")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 64)
                ControlGroup {
                    Button("缩小", systemImage: "minus.magnifyingglass") { controller.zoomOut() }
                        .keyboardShortcut("-")
                    Button("适合宽度", systemImage: "arrow.left.and.right") { controller.fitToWidth() }
                        .keyboardShortcut("0")
                    Button("放大", systemImage: "plus.magnifyingglass") { controller.zoomIn() }
                        .keyboardShortcut("=")
                }
            }
        }
    }

    private var initialPage: Int {
        if case .page(let page) = initialPosition { return page }
        return 0
    }
}

/// Talks to the live `PDFView` for the toolbar, and publishes what the toolbar shows.
@MainActor @Observable
final class PDFReaderController {
    @ObservationIgnored weak var view: PDFView?
    var pageIndex = 0
    var pageCount = 0
    var outline: [PDFOutlineEntry] = []
    var failedToOpen = false

    func previousPage() { view?.goToPreviousPage(nil) }
    func nextPage() { view?.goToNextPage(nil) }
    func zoomIn() { view?.zoomIn(nil) }
    func zoomOut() { view?.zoomOut(nil) }
    func fitToWidth() { view?.autoScales = true }

    func go(toPage index: Int) {
        guard let view, let page = view.document?.page(at: index) else { return }
        view.go(to: page)
    }

    /// The outline flattened for display: title, nesting level and target page.
    static func entries(of document: PDFDocument) -> [PDFOutlineEntry] {
        var entries: [PDFOutlineEntry] = []
        func walk(_ item: PDFOutline, level: Int) {
            for i in 0..<item.numberOfChildren {
                guard let child = item.child(at: i) else { continue }
                let page = child.destination?.page.map { document.index(for: $0) }
                    ?? (child.action as? PDFActionGoTo)?.destination.page.map { document.index(for: $0) }
                entries.append(PDFOutlineEntry(id: entries.count, title: child.label ?? "", level: level, pageIndex: page))
                walk(child, level: level + 1)
            }
        }
        if let root = document.outlineRoot { walk(root, level: 0) }
        return entries
    }
}

struct PDFOutlineEntry: Identifiable, Hashable {
    let id: Int
    let title: String
    let level: Int
    let pageIndex: Int?
}

private struct PDFOutlineList: View {
    let controller: PDFReaderController

    var body: some View {
        List(controller.outline) { entry in
            Button {
                if let page = entry.pageIndex { controller.go(toPage: page) }
            } label: {
                HStack {
                    Text(entry.title)
                        .lineLimit(2)
                        .padding(.leading, CGFloat(entry.level) * 12)
                    Spacer()
                    if let page = entry.pageIndex {
                        Text("\(page + 1)")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .listStyle(.sidebar)
    }
}

private struct PDFKitView: NSViewRepresentable {
    let url: URL
    let initialPage: Int
    let continuous: Bool
    let controller: PDFReaderController
    let onPageChange: (Int) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayDirection = .vertical
        view.displaysPageBreaks = true
        apply(continuous, to: view)
        controller.view = view
        guard let document = PDFDocument(url: url) else {
            controller.failedToOpen = true
            return view
        }
        view.document = document
        controller.pageCount = document.pageCount
        controller.outline = PDFReaderController.entries(of: document)
        let start = min(max(initialPage, 0), max(document.pageCount - 1, 0))
        context.coordinator.lastReported = start
        controller.pageIndex = start
        context.coordinator.onPageChange = onPageChange
        context.coordinator.observe(view, controller: controller)
        // PDFView ignores go(to:) until it has laid out.
        DispatchQueue.main.async {
            if let page = document.page(at: start) { view.go(to: page) }
        }
        return view
    }

    func updateNSView(_ view: PDFView, context: Context) {
        context.coordinator.onPageChange = onPageChange
        if (view.displayMode == .singlePageContinuous) != continuous {
            let page = view.currentPage
            apply(continuous, to: view)
            if let page { view.go(to: page) }
        }
    }

    static func dismantleNSView(_ view: PDFView, coordinator: Coordinator) {
        coordinator.stopObserving()
    }

    private func apply(_ continuous: Bool, to view: PDFView) {
        view.displayMode = continuous ? .singlePageContinuous : .singlePage
    }

    @MainActor
    final class Coordinator {
        var lastReported = 0
        var onPageChange: (Int) -> Void = { _ in }
        private var observer: NSObjectProtocol?

        func observe(_ view: PDFView, controller: PDFReaderController) {
            observer = NotificationCenter.default.addObserver(
                forName: .PDFViewPageChanged, object: view, queue: .main
            ) { [weak self, weak view, weak controller] _ in
                MainActor.assumeIsolated {
                    guard let self, let view, let page = view.currentPage, let document = view.document else { return }
                    let index = document.index(for: page)
                    controller?.pageIndex = index
                    guard index != self.lastReported else { return }
                    self.lastReported = index
                    self.onPageChange(index)
                }
            }
        }

        func stopObserving() {
            if let observer { NotificationCenter.default.removeObserver(observer) }
            observer = nil
        }
    }
}
