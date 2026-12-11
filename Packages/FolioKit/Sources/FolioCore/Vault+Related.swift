import Foundation

/// A Note similar to another one (`Vault.relatedNotes(to:limit:)`).
public struct RelatedNote: Hashable, Sendable {
    public internal(set) var note: Note
    /// BM25 relevance: higher is more similar. Only comparable between results for the same source Note.
    public let score: Double
    /// Lines of the Note that share the most words with the source Note, most shared first (at most
    /// `RelatedSnippets.count`, each cut to about `RelatedSnippets.length` characters around the first shared word).
    public let snippets: [String]
}

extension Vault {
    /// The Notes whose text is most like the Note `id`'s (Title and body), best first: at most `limit`, only ones
    /// sharing at least one word with it, never the Note itself or a Note in the Trash. Computed on this Mac from
    /// the term index (word frequencies, BM25); no model, no network. Works for Chinese, two-character words
    /// included.
    ///
    /// Needs a Vault opened with `indexesTerms` (the CLI's index). Served from the index as it is: reconcile first
    /// to include changes made elsewhere. The source Note is read from its file, so it needn't be indexed. Throws
    /// `.noteNotFound` / `.noteNotDownloaded`.
    public func relatedNotes(to id: NoteID, limit: Int = 10) throws -> [RelatedNote] {
        precondition(index.indexesTerms, "relatedNotes needs a Vault opened with indexesTerms")
        let source = try contents(of: id)
        let terms = Terms.counts(in: source.note.title + "\n" + source.body)
        var related = try index.relatedNotes(to: terms, excluding: id.path, limit: limit)
        for i in related.indices { related[i].note = try withPin(related[i].note) }
        return related
    }
}

/// The snippets of a related Note: its lines that contain the most shared words.
enum RelatedSnippets {
    static let count = 3
    static let length = 80
    /// How much of a long line to keep before its first shared word.
    static let lead = 20

    /// `terms` are the shared words, most important first (lower-case).
    static func excerpts(of body: String, sharing terms: [String]) -> [String] {
        guard !terms.isEmpty else { return [] }
        let options: String.CompareOptions = [.caseInsensitive, .widthInsensitive]
        var scored: [(line: Substring, shared: Int, first: Range<Substring.Index>, order: Int)] = []
        for (order, raw) in body.split(whereSeparator: \.isNewline).enumerated() {
            let line = raw.trimmingCharacters(in: .whitespaces)[...]
            guard !line.isEmpty else { continue }
            let found = terms.compactMap { line.range(of: $0, options: options) }
            guard let first = found.min(by: { $0.lowerBound < $1.lowerBound }) else { continue }
            scored.append((line, found.count, first, order))
        }
        return scored
            .sorted { ($0.shared, $1.order) > ($1.shared, $0.order) }
            .prefix(count)
            .map { excerpt(of: $0.line, around: $0.first) }
    }

    private static func excerpt(of line: Substring, around match: Range<Substring.Index>) -> String {
        guard line.count > length else { return String(line) }
        let start = line.index(match.lowerBound, offsetBy: -lead, limitedBy: line.startIndex) ?? line.startIndex
        let end = line.index(start, offsetBy: length, limitedBy: line.endIndex) ?? line.endIndex
        return (start > line.startIndex ? "…" : "") + line[start..<end] + (end < line.endIndex ? "…" : "")
    }
}
