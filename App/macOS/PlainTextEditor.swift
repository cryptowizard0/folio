import AppKit
import SwiftUI

/// The Note body editor: a TextKit 2 `NSTextView` (`MarkdownTextView`) with incremental Markdown highlighting
/// (`MarkdownStyler`), ⌘B / ⌘I, and pasted or dropped images stored as Attachments.
///
/// Never touch `textView.layoutManager`: merely reading it switches the view back to TextKit 1.
struct PlainTextEditor: NSViewRepresentable {
    /// The text to show when `loadToken` changes (a Note was opened or reloaded from disk).
    let text: String
    let loadToken: Int
    var fontSize: Double = EditorPreferences.defaultEditorFontSize
    let onChange: (String) -> Void
    let onEndEditing: () -> Void
    /// Stores pasted / dropped images as Attachments and returns their links (empty on failure).
    var onAttachImages: (([DroppedImage]) async -> [String])?
    /// Split mode: called with the editor's top visible line (1-based) and the line count as it scrolls.
    var onScroll: ((_ line: Int, _ lineCount: Int) -> Void)?
    /// Called after a new `loadToken`'s text is in the text view (performance signposts).
    var onLoaded: () -> Void = {}
    var theme: ProtoTheme = .native // PROTOTYPE

    func makeCoordinator() -> Coordinator {
        Coordinator(fontSize: fontSize)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let coordinator = context.coordinator
        let textView = MarkdownTextView(usingTextLayoutManager: true)
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.isEditable = true
        textView.isSelectable = true
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.font = .systemFont(ofSize: fontSize)
        coordinator.styler.theme = theme
        textView.textColor = theme.text
        textView.typingAttributes = coordinator.styler.baseAttributes
        textView.backgroundColor = theme.editorBackground ?? .textBackgroundColor
        textView.insertionPointColor = theme.accent
        textView.textContainerInset = NSSize(width: 20, height: 12)
        textView.minSize = .zero
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.delegate = coordinator
        textView.textStorage?.delegate = coordinator.styler
        textView.onImages = { [weak coordinator] images in coordinator?.attach(images) }
        textView.updateDragTypeRegistration()

        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.drawsBackground = true
        scrollView.backgroundColor = theme.editorBackground ?? .textBackgroundColor
        scrollView.documentView = textView
        scrollView.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(
            coordinator, selector: #selector(Coordinator.didScroll(_:)),
            name: NSView.boundsDidChangeNotification, object: scrollView.contentView)
        coordinator.textView = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        let coordinator = context.coordinator
        coordinator.onChange = onChange
        coordinator.onEndEditing = onEndEditing
        coordinator.onAttachImages = onAttachImages
        let startsSyncing = coordinator.onScroll == nil && onScroll != nil
        coordinator.onScroll = onScroll
        guard let textView = coordinator.textView else { return }

        if coordinator.styler.theme != theme, let storage = textView.textStorage { // PROTOTYPE
            coordinator.styler.theme = theme
            textView.backgroundColor = theme.editorBackground ?? .textBackgroundColor
            scrollView.backgroundColor = theme.editorBackground ?? .textBackgroundColor
            textView.insertionPointColor = theme.accent
            coordinator.styler.restyle(storage, fontSize: CGFloat(fontSize))
            textView.typingAttributes = coordinator.styler.baseAttributes
        }
        if coordinator.styler.fontSize != CGFloat(fontSize), let storage = textView.textStorage {
            coordinator.styler.restyle(storage, fontSize: CGFloat(fontSize))
            textView.typingAttributes = coordinator.styler.baseAttributes
        }
        if coordinator.loadedToken != loadToken {
            coordinator.loadedToken = loadToken
            coordinator.isLoading = true
            textView.string = text // one full-range edit: the styler highlights it all
            textView.typingAttributes = coordinator.styler.baseAttributes
            textView.setSelectedRange(NSRange(location: 0, length: 0))
            textView.undoManager?.removeAllActions()
            textView.scrollToBeginningOfDocument(nil)
            coordinator.lineStarts = nil
            coordinator.isLoading = false
            onLoaded()
        }
        if startsSyncing { coordinator.reportScroll() }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        weak var textView: MarkdownTextView?
        let styler: MarkdownStyler
        var loadedToken: Int?
        var isLoading = false
        var onChange: (String) -> Void = { _ in }
        var onEndEditing: () -> Void = {}
        var onAttachImages: (([DroppedImage]) async -> [String])?
        var onScroll: ((Int, Int) -> Void)?
        /// UTF-16 offsets where each line starts; rebuilt lazily after edits (for scroll sync only).
        var lineStarts: [Int]?

        init(fontSize: Double) {
            styler = MarkdownStyler(fontSize: CGFloat(fontSize))
        }

        func textDidChange(_ notification: Notification) {
            lineStarts = nil
            guard !isLoading, let textView else { return }
            onChange(textView.string)
        }

        func textDidEndEditing(_ notification: Notification) {
            onEndEditing()
        }

        // MARK: Attachments

        /// Stores the images, then inserts `![](link)` for each at the cursor (one undoable edit).
        func attach(_ images: [DroppedImage]) {
            guard let onAttachImages else { return }
            Task {
                let links = await onAttachImages(images)
                guard !links.isEmpty, let textView else { return }
                let markdown = links.map { "![](\($0))" }.joined(separator: "\n")
                textView.insertText(markdown, replacementRange: textView.selectedRange())
            }
        }

        // MARK: Scroll sync

        @objc func didScroll(_ notification: Notification) {
            reportScroll()
        }

        func reportScroll() {
            guard let onScroll, let (line, count) = topVisibleLine() else { return }
            onScroll(line, count)
        }

        private func topVisibleLine() -> (Int, Int)? {
            guard let textView, let layout = textView.textLayoutManager, let content = layout.textContentManager else {
                return nil
            }
            let y = max(0, textView.visibleRect.minY - textView.textContainerOrigin.y)
            guard let fragment = layout.textLayoutFragment(for: CGPoint(x: 0, y: y)) else { return nil }
            let offset = content.offset(from: content.documentRange.location, to: fragment.rangeInElement.location)
            let starts = lineStarts ?? Self.lineStarts(of: textView.string)
            lineStarts = starts
            // The last line start at or before `offset`.
            var low = 0, high = starts.count - 1
            while low < high {
                let mid = (low + high + 1) / 2
                if starts[mid] <= offset { low = mid } else { high = mid - 1 }
            }
            return (low + 1, starts.count)
        }

        private static func lineStarts(of string: String) -> [Int] {
            var starts = [0]
            for (offset, unit) in string.utf16.enumerated() where unit == 0x0A {
                starts.append(offset + 1)
            }
            return starts
        }
    }
}
