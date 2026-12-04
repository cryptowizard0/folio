import Foundation

/// A Note file's text split into its front matter (kept byte-for-byte, never written by Folio)
/// and the body the user edits.
struct NoteText: Sendable, Equatable {
    /// The front matter block including both `---` fences and the newline after the closing fence; `""` if none.
    var frontMatter: String
    var body: String

    static let snippetLength = 120

    init(frontMatter: String, body: String) {
        self.frontMatter = frontMatter
        self.body = body
    }

    init(_ text: String) {
        guard let range = Self.frontMatterRange(in: text) else {
            self.init(frontMatter: "", body: text)
            return
        }
        self.init(frontMatter: String(text[range]), body: String(text[range.upperBound...]))
    }

    var text: String { frontMatter + body }

    /// The start of the body with whitespace collapsed, for note lists.
    var snippet: String {
        var result = ""
        var pendingSpace = false
        for character in body {
            if character.isWhitespace {
                pendingSpace = !result.isEmpty
                continue
            }
            if pendingSpace { result.append(" "); pendingSpace = false }
            result.append(character)
            if result.count >= Self.snippetLength { break }
        }
        return result
    }

    /// The range of a leading `---` … `---`/`...` block, including the newline after the closing fence.
    private static func frontMatterRange(in text: String) -> Range<String.Index>? {
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        guard let first = lines.first, first.trimmingCharacters(in: .whitespaces) == "---" else {
            return nil
        }
        for line in lines.dropFirst() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed == "---" || trimmed == "..." {
                let end = line.endIndex
                return text.startIndex..<(end < text.endIndex ? text.index(after: end) : end)
            }
        }
        return nil
    }
}
