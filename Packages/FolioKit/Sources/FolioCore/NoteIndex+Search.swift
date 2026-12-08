import Foundation
import GRDB

/// Note full-text search over `note_fts` (trigram tokenizer: substring matching that works for Chinese).
/// Trigram can't match fewer than 3 characters, so shorter queries fall back to `LIKE`.
extension NoteIndex {
    /// The shortest query the trigram index can answer.
    static let minimumTrigramQueryLength = 3

    func searchNotes(_ query: String, limit: Int) throws -> [NoteSearchHit] {
        query.count >= Self.minimumTrigramQueryLength
            ? try fullTextSearch(query, limit: limit)
            : try substringSearch(query, limit: limit)
    }

    private func fullTextSearch(_ query: String, limit: Int) throws -> [NoteSearchHit] {
        // An FTS5 string (double quotes doubled): the trigram tokenizer turns it into one phrase, i.e. a
        // substring match. (GRDB's FTS5Pattern(matchingPhrase:) re-tokenizes with unicode61 and drops punctuation.)
        let phrase = "\"" + query.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        let start = String(SearchSnippet.highlightStart), end = String(SearchSnippet.highlightEnd)
        return try db.read { db in
            try Row.fetchAll(db, sql: """
                SELECT note.*, snippet(note_fts, 2, ?, ?, '…', 24) AS excerpt
                FROM note_fts JOIN note ON note.fts_rowid = note_fts.rowid
                WHERE note_fts MATCH ?
                ORDER BY bm25(note_fts, 0.0, 10.0, 1.0), note.modified DESC  -- a Title hit outranks body hits
                LIMIT ?
                """, arguments: [start, end, phrase, limit])
            .map { row in
                NoteSearchHit(note: Self.note(from: row), snippet: SearchSnippet(marked: row["excerpt"]))
            }
        }
    }

    private func substringSearch(_ query: String, limit: Int) throws -> [NoteSearchHit] {
        let escaped = query
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "%", with: "\\%")
            .replacingOccurrences(of: "_", with: "\\_")
        let pattern = "%\(escaped)%"
        return try db.read { db in
            try Row.fetchAll(db, sql: """
                SELECT note.*, note_fts.body AS body, note_fts.title LIKE ?1 ESCAPE '\\' AS title_hit
                FROM note_fts JOIN note ON note.fts_rowid = note_fts.rowid
                WHERE note_fts.title LIKE ?1 ESCAPE '\\' OR note_fts.body LIKE ?1 ESCAPE '\\'
                ORDER BY title_hit DESC, note.modified DESC
                LIMIT ?2
                """, arguments: [pattern, limit])
            .map { row in
                NoteSearchHit(note: Self.note(from: row), snippet: Self.excerpt(of: row["body"], around: query))
            }
        }
    }

    /// Builds a snippet like FTS5's `snippet()`: a window of the body around the first match, matches marked.
    static func excerpt(of body: String, around query: String, before: Int = 12, length: Int = 48) -> SearchSnippet {
        let options: String.CompareOptions = [.caseInsensitive, .widthInsensitive]
        guard let first = body.range(of: query, options: options) else {
            return SearchSnippet(marked: String(body.prefix(length)))
        }
        let lower = body.index(first.lowerBound, offsetBy: -before, limitedBy: body.startIndex) ?? body.startIndex
        let upper = body.index(lower, offsetBy: length, limitedBy: body.endIndex) ?? body.endIndex
        let windowEnd = max(upper, first.upperBound)
        var marked = lower > body.startIndex ? "…" : ""
        var cursor = lower
        while cursor < windowEnd, let match = body.range(of: query, options: options, range: cursor..<windowEnd) {
            marked += body[cursor..<match.lowerBound]
            marked += "\(SearchSnippet.highlightStart)\(body[match])\(SearchSnippet.highlightEnd)"
            cursor = match.upperBound
        }
        marked += body[cursor..<windowEnd]
        if windowEnd < body.endIndex { marked += "…" }
        return SearchSnippet(marked: marked)
    }
}
