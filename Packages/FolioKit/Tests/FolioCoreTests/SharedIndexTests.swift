import Foundation
import SQLite3
import Testing
import FolioCore

/// Parallel `folio` runs share one index file: SQLite's locking keeps them apart, and a lock held by another
/// process is waited out (or reported), never mistaken for a damaged index.
@Suite("多个进程共用一份索引")
struct SharedIndexTests {
    static let count = 8

    @Test("多个进程同时打开同一份新索引并各自写入、读取：都成功，谁写的都在")
    func concurrentProcessesShareOneIndex() throws {
        let t = try TestVault()
        let shared = t.indexURL.deletingLastPathComponent().appending(path: "shared/index.sqlite")
        let (root, clock) = (t.root, t.clock.vaultClock)

        try concurrently(Self.count) { i in
            let vault = try Vault.openExisting(at: root, indexURL: shared, clock: clock)
            for n in 0..<5 {
                _ = try vault.createNote(in: .notebook("收件箱"), title: "进程\(i)-\(n)", body: "x")
                _ = try vault.notes(in: .allNotes)
            }
        }

        let vault = try Vault.openExisting(at: t.root, indexURL: shared, clock: t.clock.vaultClock)
        #expect(try vault.notes(in: .allNotes).count == Self.count * 5)
    }

    @Test("另一个进程正占着索引的写锁：打开索引时等它放开，不当成损坏删掉重建")
    func aBriefLockIsWaitedOut() throws {
        let t = try TestVault()
        let url = t.indexURL.deletingLastPathComponent().appending(path: "locked/index.sqlite")
        let other = try SQLiteConnection(url)
        try other.execute("PRAGMA journal_mode = WAL; CREATE TABLE marker (x); BEGIN EXCLUSIVE")
        let commit = other.execute("COMMIT", after: 1)

        let vault = try Vault.openExisting(at: t.root, indexURL: url, clock: t.clock.vaultClock)
        try vault.reconcile()
        try commit.wait()

        #expect(try other.tableExists("marker"))
        #expect(try other.tableExists("note"))
    }

    @Test("另一个进程一直占着索引的写锁（超过 5 秒）：打开时报错，不删除索引")
    func aLockHeldTooLongIsReportedNotDeleted() throws {
        let t = try TestVault()
        let url = t.indexURL.deletingLastPathComponent().appending(path: "locked/index.sqlite")
        let other = try SQLiteConnection(url)
        try other.execute("PRAGMA journal_mode = WAL; CREATE TABLE marker (x); BEGIN EXCLUSIVE")

        #expect(throws: (any Error).self) {
            try Vault.openExisting(at: t.root, indexURL: url, clock: t.clock.vaultClock)
        }
        try other.execute("COMMIT")

        #expect(FileManager.default.fileExists(atPath: url.path))
        #expect(try other.tableExists("marker"))
        let vault = try Vault.openExisting(at: t.root, indexURL: url, clock: t.clock.vaultClock)
        #expect(try vault.notes(in: .allNotes).isEmpty)
        #expect(try other.tableExists("marker"))
    }
}

/// A raw SQLite connection standing in for another process holding the index open.
private final class SQLiteConnection: @unchecked Sendable {
    private var db: OpaquePointer?

    init(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard sqlite3_open(url.path, &db) == SQLITE_OK else { throw CocoaError(.fileReadUnknown) }
    }

    deinit { sqlite3_close(db) }

    func execute(_ sql: String) throws {
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else {
            throw NSError(domain: "sqlite", code: Int(sqlite3_errcode(db)),
                          userInfo: [NSLocalizedDescriptionKey: String(cString: sqlite3_errmsg(db))])
        }
    }

    /// Runs `sql` `delay` seconds from now on a thread of its own, the way another process would, whatever this
    /// process is busy with. Not a GCD block: when GCD's threads are taken by higher-priority CPU-bound work (CI
    /// runs the 10,000-Note performance suite alongside), a default-QoS block can start seconds late, which kept
    /// the lock past the opener's busy timeout.
    func execute(_ sql: String, after delay: TimeInterval) -> Pending {
        let pending = Pending()
        let thread = Thread { [self] in
            Thread.sleep(forTimeInterval: delay)
            pending.finish(Result { try execute(sql) })
        }
        thread.qualityOfService = .userInteractive
        thread.start()
        return pending
    }

    /// The outcome of `execute(_:after:)`.
    final class Pending: @unchecked Sendable {
        private let done = DispatchSemaphore(value: 0)
        private var result: Result<Void, any Error>?

        fileprivate func finish(_ result: Result<Void, any Error>) {
            self.result = result
            done.signal()
        }

        /// Waits for the statement to have run, and rethrows its error.
        func wait() throws {
            done.wait()
            try result?.get()
        }
    }

    /// Whether the database file this connection has open (even if it was deleted meanwhile) has the table.
    func tableExists(_ name: String) throws -> Bool {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT count(*) FROM sqlite_master WHERE name = ?", -1, &statement, nil) == SQLITE_OK
        else { throw CocoaError(.fileReadUnknown) }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_text(statement, 1, name, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        guard sqlite3_step(statement) == SQLITE_ROW else { throw CocoaError(.fileReadUnknown) }
        return sqlite3_column_int(statement, 0) > 0
    }
}
