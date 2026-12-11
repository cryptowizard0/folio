import Foundation
import GRDB

/// Everything the index stores about one Note file. Derived from the file; the file always wins.
struct IndexedNote: Sendable {
    var path: String
    var notebook: String?
    var title: String
    var snippet: String
    var modified: Double
    var body: String
    var tags: [String] = []
    /// Listed before iCloud downloaded the file: title only, no text yet (see `Vault.indexPlaceholder`).
    var isPlaceholder = false
}

/// The local SQLite index (not synced; one per device). It's a cache: if it is damaged it is deleted and rebuilt,
/// and `Vault.reconcile()` repopulates it from the files.
///
/// Several processes may use one index file at once (parallel `folio` runs): each waits up to `busyTimeout` for
/// another's write lock, and opening it (creating and migrating) is serialized through `<index>.lock`. A lock still
/// held after that is thrown as the `SQLITE_BUSY` error it is; only a damaged file is ever deleted.
///
/// Schema changes: append a new migration to `migrator` (never edit a shipped one). A migration
/// that changes data derived from Note files should `DELETE FROM note` / `DELETE FROM note_fts`
/// so the next reconcile re-reads every file (and, in an index with terms, clear the term index the same way:
/// see `NoteIndex+Terms.swift`).
///
/// The term index (`NoteIndex+Terms.swift`, for related Notes) exists only in an index opened with
/// `indexesTerms` — the CLI's (ADR-0002); Folio.app's index never has its tables. Its migrations are registered
/// after the shared ones, and only then.
final class NoteIndex: Sendable {
    let db: any DatabaseWriter
    /// Whether this index has the term index and keeps it in step with every write.
    let indexesTerms: Bool

    /// How long a write (or opening the index) waits for another connection's lock before failing with
    /// `SQLITE_BUSY`.
    static let busyTimeout: TimeInterval = 5

    init(url: URL, indexesTerms: Bool = false) throws {
        self.indexesTerms = indexesTerms
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        db = try Self.whileHoldingOpenLock(for: url) {
            do {
                return try Self.openAndMigrate(url, indexesTerms: indexesTerms)
            } catch let error as DatabaseError where Self.isDamaged(error) {
                // Damaged: drop it and start over. (Busy or locked isn't damage: that error is thrown as it is.)
                for suffix in ["", "-wal", "-shm"] {
                    try? FileManager.default.removeItem(at: URL(filePath: url.path + suffix))
                }
                return try Self.openAndMigrate(url, indexesTerms: indexesTerms)
            }
        }
    }

    private static func openAndMigrate(_ url: URL, indexesTerms: Bool) throws -> DatabasePool {
        var configuration = Configuration()
        configuration.busyMode = .timeout(busyTimeout)
        let pool = try DatabasePool(path: url.path, configuration: configuration)
        try migrator(indexesTerms: indexesTerms).migrate(pool)
        return pool
    }

    /// The errors that mean the file isn't a usable SQLite database.
    private static func isDamaged(_ error: DatabaseError) -> Bool {
        [.SQLITE_CORRUPT, .SQLITE_NOTADB].contains(error.resultCode)
    }

    /// Runs `body` holding an exclusive `flock` on `<index>.lock`, so only one process at a time creates or migrates
    /// the index (GRDB's migrator reads which migrations are applied outside its transaction, so two processes
    /// migrating a new index at once would both run the first one). Waits up to `busyTimeout`, then throws
    /// `SQLITE_BUSY`.
    private static func whileHoldingOpenLock<T>(for url: URL, _ body: () throws -> T) throws -> T {
        let descriptor = open(url.path + ".lock", O_RDWR | O_CREAT | O_CLOEXEC, 0o644)
        guard descriptor >= 0 else { return try body() } // can't lock (read-only folder?): rely on SQLite's locks
        defer { close(descriptor) } // also releases the lock
        let deadline = Date().addingTimeInterval(busyTimeout)
        while flock(descriptor, LOCK_EX | LOCK_NB) != 0 {
            guard errno == EWOULDBLOCK, Date() < deadline else {
                throw DatabaseError(resultCode: .SQLITE_BUSY, message: "the index is being opened by another process")
            }
            usleep(20_000)
        }
        return try body()
    }

    private static func migrator(indexesTerms: Bool) -> DatabaseMigrator {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("v1-note") { db in
            try db.execute(sql: """
                CREATE TABLE note (
                  path     TEXT PRIMARY KEY,
                  notebook TEXT,
                  title    TEXT NOT NULL,
                  snippet  TEXT NOT NULL,
                  modified REAL NOT NULL,
                  tags     TEXT NOT NULL DEFAULT '[]'  -- front matter tags (JSON array)
                );
                CREATE INDEX note_notebook_modified ON note(notebook, modified DESC);
                CREATE VIRTUAL TABLE note_fts USING fts5(path UNINDEXED, title, body, tokenize='trigram');
                """)
        }
        migrator.registerMigration("v2-ticket6-book", migrate: createBookTable) // NoteIndex+Books.swift
        migrator.registerMigration("v3-ticket8-note-fts-rowid") { db in
            // note_fts.path is UNINDEXED, so finding a Note's text by path scanned every Note: each write was
            // O(n) and indexing a Vault O(n²). `note.fts_rowid` points at the Note's note_fts row instead.
            try db.execute(sql: """
                ALTER TABLE note ADD COLUMN fts_rowid INTEGER;
                CREATE TEMP TABLE fts_paths AS SELECT rowid AS fts_rowid, path FROM note_fts;
                CREATE INDEX temp.fts_paths_path ON fts_paths(path);
                UPDATE note SET fts_rowid = fts_paths.fts_rowid FROM fts_paths WHERE fts_paths.path = note.path;
                DROP TABLE fts_paths;
                """)
        }
        migrator.registerMigration("v4-review-note-placeholder") { db in
            // Remembers which entries were listed before iCloud downloaded the file, so the first edit after the
            // download lands isn't mistaken for a collision with an external edit.
            try db.execute(sql: "ALTER TABLE note ADD COLUMN placeholder INTEGER NOT NULL DEFAULT 0")
        }
        migrator.registerMigration("v5-review-note-tags") { db in
            // The tags column was never filled: re-read every Note on the next reconcile.
            try db.execute(sql: "DELETE FROM note; DELETE FROM note_fts")
        }
        migrator.registerMigration("v6-note-fts-rowid-index") { db in
            // Search joins its matches back to `note` through fts_rowid. Joining on path read every match's
            // path out of note_fts first: half of a search that matches all 10,000 Notes (docs/dev/perf.md).
            try db.execute(sql: "CREATE INDEX note_fts_rowid ON note(fts_rowid)")
        }
        // New shared migrations go above this line.
        if indexesTerms { registerTermMigrations(in: &migrator) } // NoteIndex+Terms.swift
        return migrator
    }

    // MARK: Writes

    func upsert(_ note: IndexedNote) throws {
        // Word segmentation is the slow part: done before taking the write lock. A placeholder has no text yet.
        let terms = indexesTerms ? (note.isPlaceholder ? [:] : Terms.counts(in: note.title + "\n" + note.body)) : nil
        try db.write { db in
            if let terms { try Self.writeTerms(terms, of: note.path, in: db) }
            try Self.removeText(of: note.path, in: db)
            try db.execute(
                sql: "INSERT INTO note_fts (path, title, body) VALUES (?, ?, ?)",
                arguments: [note.path, note.title, note.body])
            try db.execute(
                sql: """
                    INSERT INTO note (path, notebook, title, snippet, modified, fts_rowid, placeholder, tags)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                    ON CONFLICT(path) DO UPDATE SET notebook = excluded.notebook, title = excluded.title,
                      snippet = excluded.snippet, modified = excluded.modified, fts_rowid = excluded.fts_rowid,
                      placeholder = excluded.placeholder, tags = excluded.tags
                    """,
                arguments: [note.path, note.notebook, note.title, note.snippet, note.modified, db.lastInsertedRowID,
                            note.isPlaceholder, Self.encodeTags(note.tags)])
        }
    }

    func remove(paths: [String]) throws {
        guard !paths.isEmpty else { return }
        try db.write { db in
            for path in paths {
                if indexesTerms { try Self.writeTerms([:], of: path, in: db) }
                try Self.removeText(of: path, in: db)
                try db.execute(sql: "DELETE FROM note WHERE path = ?", arguments: [path])
            }
        }
    }

    /// Deletes the Note's note_fts row, found through `note.fts_rowid` (never by path: see the migration).
    private static func removeText(of path: String, in db: Database) throws {
        if let rowID = try Int64.fetchOne(db, sql: "SELECT fts_rowid FROM note WHERE path = ?", arguments: [path]) {
            try db.execute(sql: "DELETE FROM note_fts WHERE rowid = ?", arguments: [rowID])
        }
    }

    // MARK: Reads

    /// Notes in a scope, newest modification first.
    func notes(in scope: NoteScope) throws -> [Note] {
        try db.read { db in
            let rows: [Row]
            switch scope {
            case .allNotes:
                rows = try Row.fetchAll(db, sql: "SELECT * FROM note ORDER BY modified DESC, path")
            case .notebook(let name):
                rows = try Row.fetchAll(
                    db, sql: "SELECT * FROM note WHERE notebook = ? ORDER BY modified DESC, path", arguments: [name])
            }
            return rows.map(Self.note(from:))
        }
    }

    func note(at path: String) throws -> Note? {
        try db.read { db in
            try Row.fetchOne(db, sql: "SELECT * FROM note WHERE path = ?", arguments: [path]).map(Self.note(from:))
        }
    }

    /// Path → modification time for every indexed Note (for reconciling against the disk).
    func modificationTimes() throws -> [String: Double] {
        try db.read { db in
            var result: [String: Double] = [:]
            for row in try Row.fetchAll(db, sql: "SELECT path, modified FROM note") {
                result[row["path"]] = row["modified"]
            }
            return result
        }
    }

    /// Paths of the Notes listed as placeholders (iCloud hasn't downloaded them yet).
    func placeholderPaths() throws -> Set<String> {
        try db.read { db in Set(try String.fetchAll(db, sql: "SELECT path FROM note WHERE placeholder")) }
    }

    func isPlaceholder(at path: String) throws -> Bool {
        try db.read { db in
            try Bool.fetchOne(db, sql: "SELECT placeholder FROM note WHERE path = ?", arguments: [path]) ?? false
        }
    }

    static func note(from row: Row) -> Note {
        let path: String = row["path"]
        let notebook: String? = row["notebook"]
        return Note(
            id: NoteID(path: path),
            title: row["title"],
            notebook: notebook,
            subpath: NotePath(path)?.subpath,
            snippet: row["snippet"],
            modified: Date(timeIntervalSince1970: row["modified"]),
            tags: decodeTags(row["tags"])
        )
    }

    /// The `tags` column holds a JSON array of strings.
    private static func encodeTags(_ tags: [String]) -> String {
        (try? JSONEncoder().encode(tags)).map { String(decoding: $0, as: UTF8.self) } ?? "[]"
    }

    private static func decodeTags(_ json: String?) -> [String] {
        json.flatMap { try? JSONDecoder().decode([String].self, from: Data($0.utf8)) } ?? []
    }
}
