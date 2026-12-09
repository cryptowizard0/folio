import Foundation

/// Every file read and write of the Vault goes through here: `NSFileCoordinator`, atomic writes (docs/MVP.md §4.2).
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

    /// Creates a folder (and missing parents); an existing folder is left alone.
    func createDirectory(_ url: URL) throws {
        try writing(url, options: []) { url in
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
    }

    func move(_ source: URL, to destination: URL) throws {
        try coordinate { coordinator, error, attempt in
            coordinator.coordinate(
                writingItemAt: source, options: [.forMoving],
                writingItemAt: destination, options: [.forReplacing],
                error: error
            ) { source, destination in
                attempt {
                    try FileManager.default.createDirectory(
                        at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                    coordinator.item(at: source, willMoveTo: destination)
                    try FileManager.default.moveItem(at: source, to: destination)
                    coordinator.item(at: source, didMoveTo: destination)
                }
            }
        }
    }

    /// Copies a file into the Vault (coordinated on both sides). The destination must not exist.
    func copy(_ source: URL, to destination: URL) throws {
        try coordinate { coordinator, error, attempt in
            coordinator.coordinate(
                readingItemAt: source, options: [], writingItemAt: destination, options: [.forReplacing],
                error: error
            ) { source, destination in
                attempt {
                    try FileManager.default.createDirectory(
                        at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try FileManager.default.copyItem(at: source, to: destination)
                }
            }
        }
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
