import Foundation
import GRDB

/// The term index: for each Note, how often each of its words (`Terms`) occurs. It ranks related Notes with BM25,
/// using the source Note's most distinctive words as the query. Only in an index opened with `indexesTerms`
/// (the CLI's, ADR-0002).
///
/// The trigram `note_fts` can't serve this: it can't index words shorter than 3 characters, and most Chinese
/// words are 2.
///
/// Kept in step by `upsert` / `remove` (so every write, and the incremental reconcile, updates it).
/// A migration that empties `note` to have every file re-read must empty `term_doc` and `term_posting` too
/// when they exist. Words are never removed from `term`: they are only names, and a word unused today will
/// likely be used again.
///
/// Postings are stored Note by Note (`PRIMARY KEY (doc_id, term_id)`), with no index by term: each Note's write
/// then appends to the end of the table instead of touching a page per word, which kept indexing a
/// 10,000-Note Vault from taking three times as long. A query scans the postings instead (docs/dev/perf.md).
extension NoteIndex {
    static func registerTermMigrations(in migrator: inout DatabaseMigrator) {
        migrator.registerMigration("v7-ticket32-term-index") { db in
            try db.execute(sql: """
                CREATE TABLE term (
                  id   INTEGER PRIMARY KEY,
                  text TEXT NOT NULL UNIQUE
                );
                -- One row per indexed Note; length is its number of terms (BM25's document length).
                CREATE TABLE term_doc (
                  id     INTEGER PRIMARY KEY,
                  path   TEXT NOT NULL UNIQUE,
                  length INTEGER NOT NULL
                );
                -- tf: how many times the term occurs in the Note. A term's document frequency is its row count.
                CREATE TABLE term_posting (
                  doc_id  INTEGER NOT NULL,
                  term_id INTEGER NOT NULL,
                  tf      INTEGER NOT NULL,
                  PRIMARY KEY (doc_id, term_id)
                ) WITHOUT ROWID;
                -- Re-read every Note on the next reconcile, so the term index covers them all.
                DELETE FROM note; DELETE FROM note_fts;
                """)
        }
    }

    /// Replaces what the term index has for the Note at `path` with `counts` (term → occurrences); empty removes it.
    /// A rewritten Note gets a new `doc_id`, so its postings go to the end of the table too.
    static func writeTerms(_ counts: [String: Int], of path: String, in db: Database) throws {
        if let existing = try Int64.fetchOne(db, sql: "SELECT id FROM term_doc WHERE path = ?", arguments: [path]) {
            try db.execute(sql: "DELETE FROM term_posting WHERE doc_id = ?", arguments: [existing])
            try db.execute(sql: "DELETE FROM term_doc WHERE id = ?", arguments: [existing])
        }
        guard !counts.isEmpty else { return }
        try db.execute(
            sql: "INSERT INTO term_doc (path, length) VALUES (?, ?)", arguments: [path, counts.values.reduce(0, +)])
        let docID = db.lastInsertedRowID
        let findTerm = try db.cachedStatement(sql: "SELECT id FROM term WHERE text = ?")
        let addTerm = try db.cachedStatement(sql: "INSERT INTO term (text) VALUES (?)")
        let addPosting = try db.cachedStatement(sql: "INSERT INTO term_posting (doc_id, term_id, tf) VALUES (?, ?, ?)")
        for (term, tf) in counts {
            var termID = try Int64.fetchOne(findTerm, arguments: [term])
            if termID == nil {
                try addTerm.execute(arguments: [term])
                termID = db.lastInsertedRowID
            }
            try addPosting.execute(arguments: [docID, termID, tf])
        }
    }

    // MARK: Ranking

    /// BM25's parameters (the usual defaults).
    private static let k1 = 1.2, b = 0.75
    /// How many of the source Note's words make up the query: its most distinctive ones (highest tf·idf).
    static let queryTermLimit = 32

    /// The indexed Notes most similar to a text whose terms are `counts`, best first, leaving out `excludedPath`
    /// (the source Note itself). Only Notes sharing at least one query term are returned.
    func relatedNotes(to counts: [String: Int], excluding excludedPath: String, limit: Int) throws -> [RelatedNote] {
        guard limit > 0, !counts.isEmpty else { return [] }
        return try db.read { db in
            let excludedDoc = try Int64.fetchOne(
                db, sql: "SELECT id FROM term_doc WHERE path = ?", arguments: [excludedPath]) ?? -1
            var lengths: [Int64: Double] = [:]
            for row in try Row.fetchAll(db, sql: "SELECT id, length FROM term_doc WHERE id != ?", arguments: [excludedDoc]) {
                lengths[row[0]] = Double(row[1] as Int)
            }
            let documents = Double(lengths.count)
            let averageLength = lengths.values.reduce(0, +) / max(documents, 1)
            guard documents > 0, averageLength > 0 else { return [] }

            // The source's terms that the index knows.
            var known: [Int64: String] = [:]
            let terms = Array(counts.keys)
            for start in stride(from: 0, to: terms.count, by: 500) {
                let chunk = Array(terms[start..<min(start + 500, terms.count)])
                for row in try Row.fetchAll(
                    db, sql: "SELECT id, text FROM term WHERE text IN (\(databaseQuestionMarks(count: chunk.count)))",
                    arguments: StatementArguments(chunk)) {
                    known[row[0]] = row[1]
                }
            }
            guard !known.isEmpty else { return [] }

            // Their document frequencies (one scan of the postings), then the query: the terms other Notes have,
            // weighted by (1 + ln tf) · idf, the top ones.
            struct QueryTerm { let id: Int64; let text: String; let weight: Double }
            var candidates: [QueryTerm] = []
            let ids = Array(known.keys)
            for row in try Row.fetchAll(db, sql: """
                SELECT term_id, COUNT(*) FROM term_posting
                WHERE term_id IN (\(databaseQuestionMarks(count: ids.count))) AND doc_id != ?
                GROUP BY term_id
                """, arguments: StatementArguments(ids + [excludedDoc])) {
                let id: Int64 = row[0], df = Double(row[1] as Int)
                guard let text = known[id] else { continue }
                let idf = log(1 + (documents - df + 0.5) / (df + 0.5))
                candidates.append(QueryTerm(id: id, text: text, weight: (1 + log(Double(counts[text] ?? 1))) * idf))
            }
            let query = candidates
                .sorted { ($0.weight, $1.text) > ($1.weight, $0.text) }
                .prefix(Self.queryTermLimit)
            guard !query.isEmpty else { return [] }
            let queryByID = Dictionary(uniqueKeysWithValues: query.map { ($0.id, $0) })

            // Score every Note that has a query term (a second scan).
            var scores: [Int64: Double] = [:]
            var matched: [Int64: [QueryTerm]] = [:]
            let postings = try Row.fetchCursor(db, sql: """
                SELECT doc_id, term_id, tf FROM term_posting
                WHERE term_id IN (\(databaseQuestionMarks(count: query.count))) AND doc_id != ?
                """, arguments: StatementArguments(query.map(\.id) + [excludedDoc]))
            while let row = try postings.next() {
                let docID: Int64 = row[0], termID: Int64 = row[1], tf = Double(row[2] as Int)
                guard let term = queryByID[termID], let length = lengths[docID] else { continue }
                let saturated = tf * (Self.k1 + 1) / (tf + Self.k1 * (1 - Self.b + Self.b * length / averageLength))
                scores[docID, default: 0] += term.weight * saturated
                matched[docID, default: []].append(term)
            }

            // The best ones that are still Notes in the index, with their text for the snippets.
            let ranked = scores.sorted { ($0.value, $1.key) > ($1.value, $0.key) }
            var results: [RelatedNote] = []
            let noteRow = try db.cachedStatement(sql: """
                SELECT note.*, note_fts.body AS body FROM term_doc
                JOIN note ON note.path = term_doc.path
                LEFT JOIN note_fts ON note_fts.rowid = note.fts_rowid
                WHERE term_doc.id = ?
                """)
            for (docID, score) in ranked {
                guard let row = try Row.fetchOne(noteRow, arguments: [docID]) else { continue }
                let shared = (matched[docID] ?? []).sorted { ($0.weight, $1.text) > ($1.weight, $0.text) }.map(\.text)
                results.append(RelatedNote(
                    note: Self.note(from: row),
                    score: score,
                    snippets: RelatedSnippets.excerpts(of: row["body"] ?? "", sharing: shared)))
                if results.count == limit { break }
            }
            return results
        }
    }
}
