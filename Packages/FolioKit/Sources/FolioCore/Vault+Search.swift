import Foundation

extension Vault {
    /// ⌘K search. Notes match on Title or body (Chinese included, case-insensitive for Latin letters); queries of
    /// 1–2 characters use substring matching. Each Note hit carries a snippet around the match. Books match on
    /// title or author only. Served from the index. An empty query returns no results.
    public func search(_ query: String, limit: Int = 50) throws -> SearchResults {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var results = SearchResults(query: query)
        guard !query.isEmpty else { return results }
        results.notes = try index.searchNotes(query, limit: limit)
        results.books = try index.searchBooks(query, limit: limit)
        return results
    }
}
