import Foundation

/// Every file read and write of the Vault goes through here: `NSFileCoordinator`, atomic writes (docs/dev/MVP.md §4.2).
/// Calls block (iCloud may make them wait), so call them off the main thread. The app uses `read(_:)` for files
/// it serves to web views straight from the Vault.
public struct CoordinatedFiles: Sendable {
    // The Vault's own writes do echo back through VaultWatcher (no presenter is passed here); that's
    // harmless: reconcile sees the file's modification time already matches the index and reports nothing.

    public init() {}

    public func read(_ url: URL) throws -> Data {
        // Drained per file: reconcile reads every Note in one Vault worker call.
        try autoreleasepool {
            try reading(url) { try Data(contentsOf: $0) }
        }
    }

    /// Runs `body` with coordinated read access to the file (iCloud may make it wait).
    func reading<T>(_ url: URL, _ body: (URL) throws -> T) throws -> T {
        var result: T?
        try withoutActuallyEscaping(body) { body in
            try coordinate { coordinator, error, attempt in
                coordinator.coordinate(readingItemAt: url, options: [], error: error) { url in
                    attempt { result = try body(url) }
                }
            }
        }
        guard let result else { throw CocoaError(.fileReadUnknown) }
        return result
    }

    /// Writes `data` atomically, creating missing folders. `modificationDate` keeps the file's date when Folio
    /// rewrites it on the user's behalf (re-pointed links after a move) rather than because the user edited it.
    func write(_ data: Data, to url: URL, modificationDate: Date? = nil) throws {
        try writing(url, options: [.forReplacing]) { url in
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
            if let modificationDate {
                try FileManager.default.setAttributes([.modificationDate: modificationDate], ofItemAtPath: url.path)
            }
        }
    }

    /// Read-modify-write in one coordinated write, so no other process coordinating on the file (Folio.app, another
    /// `folio`, iCloud) can write between the read and the write and have its change lost. `change` gets the file's
    /// current bytes (`nil` if there's no file) and edits them in place; if they end up different (and not `nil`)
    /// they're written atomically, creating missing folders. Returns what `change` returns. Don't call other
    /// `CoordinatedFiles` methods on the same file from inside `change` (nested coordination can deadlock).
    @discardableResult
    public func update<T>(_ url: URL, _ change: (inout Data?) throws -> T) throws -> T {
        var result: T?
        try writing(url, options: [.forReplacing]) { url in
            let original = FileManager.default.fileExists(atPath: url.path) ? try Data(contentsOf: url) : nil
            var data = original
            result = try change(&data)
            if let data, data != original {
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: url, options: .atomic)
            }
        }
        guard let result else { throw CocoaError(.fileWriteUnknown) }
        return result
    }

    /// Writes `data` as a new file at `url`, creating missing folders, and never replaces anything already there:
    /// the data goes to a hidden temporary file next to `url`, which is then renamed into place only if nothing is
    /// at `url` (`renamex_np` with `RENAME_EXCL`, atomic even against other processes). Throws
    /// `CocoaError(.fileWriteFileExists)` if `url` is taken; pick another name and try again.
    public func create(_ data: Data, at url: URL) throws {
        try writing(url, options: []) { url in
            let folder = url.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let temporary = Self.temporaryURL(in: folder)
            try data.write(to: temporary)
            defer { try? FileManager.default.removeItem(at: temporary) } // still there only if placing it failed
            try Self.renameExclusively(temporary, to: url)
        }
    }

    /// Creates a folder (and missing parents); an existing folder is left alone.
    func createDirectory(_ url: URL) throws {
        try writing(url, options: []) { url in
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
    }

    /// Moves a file or folder, creating the destination's missing folders. Never replaces anything at
    /// `destination` (like `create`): throws `CocoaError(.fileWriteFileExists)` if it's taken. Changing only the
    /// case of a name (the same item on a case-insensitive volume) is allowed.
    func move(_ source: URL, to destination: URL) throws {
        try coordinate { coordinator, error, attempt in
            coordinator.coordinate(
                writingItemAt: source, options: [.forMoving],
                writingItemAt: destination, options: [],
                error: error
            ) { source, destination in
                attempt {
                    try FileManager.default.createDirectory(
                        at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                    coordinator.item(at: source, willMoveTo: destination)
                    if Self.isSameItem(source, destination) {
                        try FileManager.default.moveItem(at: source, to: destination) // a case-only rename
                    } else {
                        try Self.renameExclusively(source, to: destination)
                    }
                    coordinator.item(at: source, didMoveTo: destination)
                }
            }
        }
    }

    /// Copies a file into the Vault (coordinated on both sides). Never replaces anything at `destination` (like
    /// `create`): throws `CocoaError(.fileWriteFileExists)` if it's taken.
    func copy(_ source: URL, to destination: URL) throws {
        try coordinate { coordinator, error, attempt in
            coordinator.coordinate(
                readingItemAt: source, options: [], writingItemAt: destination, options: [],
                error: error
            ) { source, destination in
                attempt {
                    let folder = destination.deletingLastPathComponent()
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    let temporary = Self.temporaryURL(in: folder)
                    try FileManager.default.copyItem(at: source, to: temporary)
                    defer { try? FileManager.default.removeItem(at: temporary) }
                    try Self.renameExclusively(temporary, to: destination)
                }
            }
        }
    }

    // MARK: - Placing without replacing

    /// A hidden name in `folder` (hidden files are ignored by reconcile, Title clashes and the Bookshelf).
    private static func temporaryURL(in folder: URL) -> URL {
        folder.appending(path: ".folio-\(UUID().uuidString).tmp")
    }

    /// Renames `source` to `destination` only if nothing is at `destination`, atomically. On a volume without
    /// `RENAME_EXCL` (some network and FAT volumes) a file is hard-linked into place instead (also atomic); a folder
    /// falls back to checking first.
    private static func renameExclusively(_ source: URL, to destination: URL) throws {
        let from = source.path(percentEncoded: false)
        let to = destination.path(percentEncoded: false)
        if renamex_np(from, to, UInt32(RENAME_EXCL)) == 0 { return }
        var code = errno
        if code == ENOTSUP || code == EINVAL {
            var isDirectory: ObjCBool = false
            _ = FileManager.default.fileExists(atPath: from, isDirectory: &isDirectory)
            if !isDirectory.boolValue {
                if link(from, to) == 0 {
                    unlink(from)
                    return
                }
                code = errno
            } else if !FileManager.default.fileExists(atPath: to) {
                try FileManager.default.moveItem(at: source, to: destination)
                return
            } else {
                code = EEXIST
            }
        }
        if code == EEXIST || code == ENOTEMPTY {
            throw CocoaError(.fileWriteFileExists, userInfo: [NSFilePathErrorKey: to])
        }
        throw NSError(domain: NSPOSIXErrorDomain, code: Int(code), userInfo: [NSFilePathErrorKey: from])
    }

    /// Whether both URLs name the same existing file system item (e.g. `周报.md` and `周报.MD` on APFS).
    private static func isSameItem(_ a: URL, _ b: URL) -> Bool {
        let key: Set<URLResourceKey> = [.fileResourceIdentifierKey]
        guard let first = try? a.resourceValues(forKeys: key).fileResourceIdentifier,
              let second = try? b.resourceValues(forKeys: key).fileResourceIdentifier else { return false }
        return first.isEqual(second)
    }

    /// Permanently deletes a file or folder. Missing items are ignored.
    func remove(_ url: URL) throws {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        try writing(url, options: [.forDeleting]) { try FileManager.default.removeItem(at: $0) }
    }

    func modificationDate(_ url: URL) throws -> Date {
        try url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate ?? .distantPast
    }

    // MARK: - Coordination plumbing

    /// Runs `body` with coordinated write access to the item at `url`.
    func writing(_ url: URL, options: NSFileCoordinator.WritingOptions, _ body: (URL) throws -> Void) throws {
        try withoutActuallyEscaping(body) { body in
            try coordinate { coordinator, error, attempt in
                coordinator.coordinate(writingItemAt: url, options: options, error: error) { url in
                    attempt { try body(url) }
                }
            }
        }
    }

    /// Runs one coordinated access and rethrows whichever failed: the coordination itself, or the work inside it.
    /// The coordinator's blocks can't throw, so `access` runs its work through the `attempt` it is handed.
    private func coordinate(
        _ access: (NSFileCoordinator, NSErrorPointer, _ attempt: (() throws -> Void) -> Void) -> Void
    ) throws {
        var coordinationError: NSError?
        var workError: Error?
        access(NSFileCoordinator(filePresenter: nil), &coordinationError) { work in
            do { try work() } catch { workError = error }
        }
        if let error = coordinationError ?? workError { throw error }
    }
}
