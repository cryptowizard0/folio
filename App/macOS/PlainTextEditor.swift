import AppKit
import SwiftUI

/// A plain-text TextKit 2 `NSTextView` for the Note body. Ticket #3 adds syntax highlighting
/// (an `NSTextStorageDelegate`) and font-size settings.
///
/// Never touch `textView.layoutManager`: merely reading it switches the view back to TextKit 1.
struct PlainTextEditor: NSViewRepresentable {
    /// The text to show when `loadToken` changes (a Note was opened or reloaded from disk).
    let text: String
    let loadToken: Int
    let onChange: (String) -> Void
    let onEndEditing: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSScrollView {
        let textView = NSTextView(usingTextLayoutManager: true)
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
        textView.font = .systemFont(ofSize: 14)
        textView.textColor = .textColor
        textView.backgroundColor = .textBackgroundColor
        textView.textContainerInset = NSSize(width: 16, height: 12)
        textView.minSize = .zero
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.delegate = context.coordinator

        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.drawsBackground = true
        scrollView.backgroundColor = .textBackgroundColor
        scrollView.documentView = textView
        context.coordinator.textView = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        let coordinator = context.coordinator
        coordinator.onChange = onChange
        coordinator.onEndEditing = onEndEditing
        guard coordinator.loadedToken != loadToken, let textView = coordinator.textView else { return }
        coordinator.loadedToken = loadToken
        coordinator.isLoading = true
        textView.string = text
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        textView.undoManager?.removeAllActions()
        textView.scrollToBeginningOfDocument(nil)
        coordinator.isLoading = false
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        weak var textView: NSTextView?
        var loadedToken: Int?
        var isLoading = false
        var onChange: (String) -> Void = { _ in }
        var onEndEditing: () -> Void = {}

        func textDidChange(_ notification: Notification) {
            guard !isLoading, let textView else { return }
            onChange(textView.string)
        }

        func textDidEndEditing(_ notification: Notification) {
            onEndEditing()
        }
    }
}
