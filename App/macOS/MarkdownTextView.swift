import AppKit
import UniformTypeIdentifiers

/// The Note body's `NSTextView`: adds ⌘B / ⌘I (wrap the selection in `**` / `*`) and turns pasted or dropped
/// images into Attachments through `onImages` (the caller stores them and inserts the links).
final class MarkdownTextView: NSTextView {
    var onImages: (([DroppedImage]) -> Void)?

    // MARK: - ⌘B / ⌘I

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if window?.firstResponder === self,
           event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command {
            switch event.charactersIgnoringModifiers {
            case "b":
                toggleMarker("**")
                return true
            case "i":
                toggleMarker("*")
                return true
            default:
                break
            }
        }
        return super.performKeyEquivalent(with: event)
    }

    /// Wraps the selection in `marker`, or removes it if the selection is already wrapped (inside or just outside).
    /// With no selection, inserts a pair and puts the cursor between them. Undoable.
    func toggleMarker(_ marker: String) {
        let text = string as NSString
        let selection = selectedRange()
        let selected = text.substring(with: selection)
        let width = (marker as NSString).length

        let outside = NSRange(location: selection.location - width, length: selection.length + 2 * width)
        if selection.location >= width, NSMaxRange(outside) <= text.length,
           text.substring(with: NSRange(location: outside.location, length: width)) == marker,
           text.substring(with: NSRange(location: NSMaxRange(selection), length: width)) == marker {
            replace(outside, with: selected, select: NSRange(location: outside.location, length: selection.length))
        } else if selection.length >= 2 * width, selected.hasPrefix(marker), selected.hasSuffix(marker) {
            let inner = (selected as NSString).substring(with: NSRange(location: width, length: selection.length - 2 * width))
            replace(selection, with: inner, select: NSRange(location: selection.location, length: (inner as NSString).length))
        } else {
            replace(selection, with: marker + selected + marker,
                    select: NSRange(location: selection.location + width, length: selection.length))
        }
    }

    private func replace(_ range: NSRange, with replacement: String, select newSelection: NSRange) {
        guard shouldChangeText(in: range, replacementString: replacement) else { return }
        textStorage?.replaceCharacters(in: range, with: replacement)
        didChangeText()
        setSelectedRange(newSelection)
    }

    // MARK: - Pasting and dropping images

    override func paste(_ sender: Any?) {
        let images = Self.images(on: .general)
        guard !images.isEmpty, let onImages else { return super.paste(sender) }
        onImages(images)
    }

    override var readablePasteboardTypes: [NSPasteboard.PasteboardType] {
        super.readablePasteboardTypes + [.png, .tiff]
    }

    override func dragOperation(for dragInfo: any NSDraggingInfo, type: NSPasteboard.PasteboardType) -> NSDragOperation {
        Self.images(on: dragInfo.draggingPasteboard).isEmpty ? super.dragOperation(for: dragInfo, type: type) : .copy
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        let images = Self.images(on: sender.draggingPasteboard)
        guard !images.isEmpty, let onImages else { return super.performDragOperation(sender) }
        let index = characterIndexForInsertion(at: convert(sender.draggingLocation, from: nil))
        window?.makeFirstResponder(self)
        setSelectedRange(NSRange(location: min(index, (string as NSString).length), length: 0))
        onImages(images)
        return true
    }

    /// Image files (from Finder) or raw image data (screenshots, "Copy Image"). Text on the pasteboard wins over
    /// raw image data, so pasting rich text that also carries a picture of itself still pastes text.
    static func images(on pasteboard: NSPasteboard) -> [DroppedImage] {
        let fileURLs = pasteboard.readObjects(forClasses: [NSURL.self], options: [
            .urlReadingFileURLsOnly: true,
            .urlReadingContentsConformToTypes: [UTType.image.identifier],
        ]) as? [URL] ?? []
        if !fileURLs.isEmpty {
            return fileURLs.compactMap { url in
                (try? Data(contentsOf: url)).map { DroppedImage(data: $0, fileExtension: url.pathExtension) }
            }
        }
        let types = pasteboard.types ?? []
        guard !types.contains(.string) else { return [] }
        if let png = pasteboard.data(forType: .png) {
            return [DroppedImage(data: png, fileExtension: "png")]
        }
        if let tiff = pasteboard.data(forType: .tiff),
           let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            return [DroppedImage(data: png, fileExtension: "png")]
        }
        return []
    }
}
