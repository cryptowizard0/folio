import Foundation

/// What ⌘K search found, in groups the UI shows one after another: "笔记", then "书".
public struct SearchResults: Hashable, Sendable {
    /// The query as searched (trimmed).
    public let query: String
    /// Notes whose Title or body contains the query, best match first.
    public internal(set) var notes: [NoteSearchHit] = []
    /// Books whose title or author contains the query (never their text or file name); title hits first.
    public internal(set) var books: [BookSearchHit] = []

    public var isEmpty: Bool { notes.isEmpty && books.isEmpty }
}

/// A Note that matched, with a snippet around the match.
public struct NoteSearchHit: Hashable, Sendable, Identifiable {
    public let note: Note
    public let snippet: SearchSnippet
    public var id: NoteID { note.id }
}

/// A short excerpt of the body around a match: single-line, with the matched text marked.
/// Empty-highlight snippets happen when only the Title matched (the excerpt is then the start of the body).
public struct SearchSnippet: Hashable, Sendable {
    public let text: String
    /// Ranges of `text` that matched the query.
    public let highlights: [Range<String.Index>]

    static let highlightStart: Character = "\u{E000}"
    static let highlightEnd: Character = "\u{E001}"

    /// Parses text in which matches are wrapped in `highlightStart` / `highlightEnd`, collapsing
    /// whitespace (newlines included) to single spaces.
    init(marked: String) {
        var text = ""
        var offsets: [(start: Int, end: Int)] = []
        var count = 0
        var openedAt: Int?
        var pendingSpace = false
        for character in marked {
            switch character {
            case Self.highlightStart:
                openedAt = count + (pendingSpace && count > 0 ? 1 : 0)
            case Self.highlightEnd:
                if let start = openedAt, count > start { offsets.append((start, count)) }
                openedAt = nil
            case _ where character.isWhitespace:
                pendingSpace = true
            default:
                if pendingSpace && count > 0 {
                    text.append(" ")
                    count += 1
                }
                pendingSpace = false
                text.append(character)
                count += 1
            }
        }
        self.text = text
        self.highlights = offsets.map { offset in
            text.index(text.startIndex, offsetBy: offset.start)..<text.index(text.startIndex, offsetBy: offset.end)
        }
    }
}
