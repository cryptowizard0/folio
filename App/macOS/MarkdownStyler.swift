import AppKit
import FolioEditor

/// Colours the editor's Markdown as you type. As the text storage's delegate it re-styles only what
/// `MarkdownHighlighter` says changed (the edited paragraph, or to the end of the text when a code fence
/// opened or closed), and only with attribute changes, so typing stays fast. Text over ~1 MB stays plain.
/// Markdown syntax (`#`, `>`, list markers, fences, link targets) is greyed out so the text reads first; the only
/// colour is the accent on links. Uses semantic / dynamic colours, so light / dark switches need no re-styling.
final class MarkdownStyler: NSObject, NSTextStorageDelegate {
    private var highlighter = MarkdownHighlighter()
    private(set) var fontSize: CGFloat

    init(fontSize: CGFloat) {
        self.fontSize = fontSize
    }

    /// The attributes of plain body text; also the text view's typing attributes.
    var baseAttributes: [NSAttributedString.Key: Any] {
        [.font: NSFont.systemFont(ofSize: fontSize), .foregroundColor: NSColor.textColor, .paragraphStyle: paragraph]
    }

    private let paragraph: NSParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 4
        return style
    }()

    func textStorage(
        _ textStorage: NSTextStorage, didProcessEditing editedMask: NSTextStorageEditActions,
        range editedRange: NSRange, changeInLength delta: Int
    ) {
        guard editedMask.contains(.editedCharacters) else { return }
        let text = textStorage.mutableString
        if let range = highlighter.textDidChange(text, editedRange: editedRange, changeInLength: delta) {
            style(textStorage, range: range)
        } else if editedRange.length == textStorage.length {
            textStorage.setAttributes(baseAttributes, range: editedRange) // a large Note was loaded: plain text
        }
    }

    /// Re-styles everything, e.g. after the font size changed.
    func restyle(_ textStorage: NSTextStorage, fontSize: CGFloat) {
        self.fontSize = fontSize
        let all = highlighter.reset(textStorage.mutableString)
        textStorage.beginEditing()
        if MarkdownHighlighter.isEnabled(forLength: textStorage.length) {
            style(textStorage, range: all)
        } else {
            textStorage.setAttributes(baseAttributes, range: all)
        }
        textStorage.endEditing()
    }

    private func style(_ textStorage: NSTextStorage, range: NSRange) {
        let text = textStorage.mutableString
        let lines = text.lineRange(for: range)
        textStorage.setAttributes(baseAttributes, range: lines)
        for token in highlighter.tokens(in: text, range: lines) {
            apply(token.kind, to: token.range, in: textStorage)
        }
    }

    private func apply(_ kind: MarkdownHighlighter.Kind, to range: NSRange, in textStorage: NSTextStorage) {
        switch kind {
        case .heading(let level):
            let scale: CGFloat = switch level {
            case 1: 1.5
            case 2: 1.3
            case 3: 1.15
            default: 1.0
            }
            textStorage.addAttribute(.font, value: NSFont.systemFont(ofSize: fontSize * scale, weight: .bold), range: range)
            greyLeading(0x23, in: range, of: textStorage)
        case .quote:
            textStorage.addAttribute(.foregroundColor, value: NSColor.secondaryLabelColor, range: range)
            greyLeading(0x3E, in: range, of: textStorage)
        case .listMarker:
            textStorage.addAttribute(.foregroundColor, value: NSColor.tertiaryLabelColor, range: range)
        case .codeFence:
            textStorage.addAttributes([.font: monospaced, .foregroundColor: NSColor.tertiaryLabelColor], range: range)
        case .codeBlock:
            textStorage.addAttribute(.font, value: monospaced, range: range)
        case .inlineCode:
            textStorage.addAttributes([.font: monospaced, .backgroundColor: NSColor.quaternarySystemFill], range: range)
        case .strong:
            add(.bold, to: range, in: textStorage)
        case .emphasis:
            add(.italic, to: range, in: textStorage)
        case .strikethrough:
            textStorage.addAttributes([
                .strikethroughStyle: NSUnderlineStyle.single.rawValue,
                .foregroundColor: NSColor.secondaryLabelColor,
            ], range: range)
        case .link:
            textStorage.addAttribute(.foregroundColor, value: NSColor.folioAccent, range: range)
        case .linkTarget:
            textStorage.addAttribute(.foregroundColor, value: NSColor.tertiaryLabelColor, range: range)
        }
    }

    /// Greys out a heading's leading `#`s or a quote's leading `>`s (and the spaces between them).
    private func greyLeading(_ marker: unichar, in range: NSRange, of textStorage: NSTextStorage) {
        let text = textStorage.mutableString
        var end = range.location
        while end < NSMaxRange(range), [marker, 0x20, 0x09].contains(text.character(at: end)) { end += 1 }
        guard end > range.location else { return }
        textStorage.addAttribute(.foregroundColor, value: NSColor.tertiaryLabelColor,
                                 range: NSRange(location: range.location, length: end - range.location))
    }

    private var monospaced: NSFont {
        .monospacedSystemFont(ofSize: fontSize * 0.95, weight: .regular)
    }

    /// Adds a font trait on top of whatever fonts the range already has (bold inside a heading, italic inside bold…).
    private func add(_ trait: NSFontDescriptor.SymbolicTraits, to range: NSRange, in textStorage: NSTextStorage) {
        textStorage.enumerateAttribute(.font, in: range) { value, subrange, _ in
            let font = (value as? NSFont) ?? NSFont.systemFont(ofSize: fontSize)
            let descriptor = font.fontDescriptor.withSymbolicTraits(font.fontDescriptor.symbolicTraits.union(trait))
            if let styled = NSFont(descriptor: descriptor, size: font.pointSize) {
                textStorage.addAttribute(.font, value: styled, range: subrange)
            }
        }
    }
}
