import Foundation
import FolioReader
import GRDB

/// Everything the index stores about one Book file. Derived from the file and its state file; the files win.
struct IndexedBook: Sendable {
    var id: BookID
    var path: String
    var title: String
    var author: String?
    var format: BookFormat
    /// Absolute path of the cover cached on this device.
    var cover: String?
    var lastRead: Double?
    var finished: Bool
    /// The Book file's size and modification time when it was last identified (skips re-hashing unchanged files).
    var size: Int64
    var modified: Double
    /// The state file's modification time when it was last read; `nil` if it didn't exist.
    var stateModified: Double?

    var book: Book {
        Book(
            id: id, path: path, title: title, author: author, format: format,
            coverURL: cover.map { URL(filePath: $0) },
            lastRead: lastRead.map(Date.init(timeIntervalSince1970:)),
            isFinished: finished)
    }
}

/// The `book` table (ticket #6): the Bookshelf, Currently reading and Book search are served from it.
extension NoteIndex {
    static func createBookTable(_ db: Database) throws {
        try db.execute(sql: """
            CREATE TABLE book (
              id             TEXT PRIMARY KEY,   -- bookId
              path           TEXT NOT NULL UNIQUE,
              title          TEXT NOT NULL,
              author         TEXT,
              format         TEXT NOT NULL,      -- 'pdf' | 'epub'
              cover          TEXT,               -- cover cached on this device (absolute path)
              last_read      REAL,               -- from .folio/books/<bookId>.json
              finished       INTEGER NOT NULL DEFAULT 0,
              size           INTEGER NOT NULL,
              modified       REAL NOT NULL,
              state_modified REAL
            );
            CREATE INDEX book_last_read ON book(last_read DESC);
            """)
    }

    // MARK: Writes

    func upsertBook(_ book: IndexedBook) throws {
        try db.write { db in
            try db.execute(sql: "DELETE FROM book WHERE path = ? AND id <> ?", arguments: [book.path, book.id.rawValue])
            try db.execute(
                sql: """
                    INSERT OR REPLACE INTO book
                      (id, path, title, author, format, cover, last_read, finished, size, modified, state_modified)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """,
                arguments: [book.id.rawValue, book.path, book.title, book.author, book.format.rawValue, book.cover,
                            book.lastRead, book.finished, book.size, book.modified, book.stateModified])
        }
    }

    func updateBookState(_ id: BookID, _ state: BookState?, stateModified: Double?) throws {
        try db.write { db in
            try db.execute(
                sql: "UPDATE book SET last_read = ?, finished = ?, state_modified = ? WHERE id = ?",
                arguments: [state?.lastRead?.timeIntervalSince1970, state?.finished ?? false, stateModified, id.rawValue])
        }
    }

    func removeBook(_ id: BookID) throws {
        try db.write { db in
            try db.execute(sql: "DELETE FROM book WHERE id = ?", arguments: [id.rawValue])
        }
    }

    // MARK: Reads

    func indexedBooks() throws -> [IndexedBook] {
        try db.read { db in try Row.fetchAll(db, sql: "SELECT * FROM book").map(Self.indexedBook(from:)) }
    }

    func indexedBook(_ id: BookID) throws -> IndexedBook? {
        try db.read { db in
            try Row.fetchOne(db, sql: "SELECT * FROM book WHERE id = ?", arguments: [id.rawValue]).map(Self.indexedBook(from:))
        }
    }

    /// Opened at least once and not Finished, most recently read first.
    func currentlyReadingBooks() throws -> [Book] {
        try db.read { db in
            try Row.fetchAll(db, sql: """
                SELECT * FROM book WHERE last_read IS NOT NULL AND finished = 0 ORDER BY last_read DESC, title
                """).map { Self.indexedBook(from: $0).book }
        }
    }

    /// Books whose title or author contains `query` (case-insensitive for Latin letters); title hits first.
    func searchBooks(_ query: String, limit: Int) throws -> [BookSearchHit] {
        let escaped = query
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "%", with: "\\%")
            .replacingOccurrences(of: "_", with: "\\_")
        return try db.read { db in
            try Row.fetchAll(db, sql: """
                SELECT *, title LIKE ?1 ESCAPE '\\' AS title_hit FROM book
                WHERE title LIKE ?1 ESCAPE '\\' OR author LIKE ?1 ESCAPE '\\'
                ORDER BY title_hit DESC, title
                LIMIT ?2
                """, arguments: ["%\(escaped)%", limit])
            .map { BookSearchHit(book: Self.indexedBook(from: $0).book) }
        }
    }

    static func indexedBook(from row: Row) -> IndexedBook {
        IndexedBook(
            id: BookID(rawValue: row["id"]),
            path: row["path"],
            title: row["title"],
            author: row["author"],
            format: BookFormat(rawValue: row["format"]) ?? .pdf,
            cover: row["cover"],
            lastRead: row["last_read"],
            finished: row["finished"],
            size: row["size"],
            modified: row["modified"],
            stateModified: row["state_modified"])
    }
}
