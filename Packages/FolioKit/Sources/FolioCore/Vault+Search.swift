import Foundation

extension Vault {
    /// ⌘K search. Notes match on Title or body (Chinese included, case-insensitive for Latin letters); queries of
    /// 1–2 characters use substring matching. Each Note hit carries a snippet around the match. Served from the index.
    /// An empty query returns no results.
    ///
    /// Extending (#6): fill `results.books` here from the `book` table (Title and author only).
    public func search(_ query: String, limit: Int = 50) throws -> SearchResults {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var results = SearchResults(query: query)
        guard !query.isEmpty else { return results }
        results.notes = try index.searchNotes(query, limit: limit)
        return results
    }
}
