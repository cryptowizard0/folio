import Foundation

/// Every file read/write of the Vault goes through here: `NSFileCoordinator`, atomic writes.
/// Calls block (iCloud may make them wait), so call the Vault off the main thread.
struct CoordinatedFiles: Sendable {
    // The Vault's own writes do echo back through VaultWatcher (no presenter is passed here); that's
    // harmless: reconcile sees the file's modification time already matches the index and reports nothing.

    func read(_ url: URL) throws -> Data {
        var coordinationError: NSError?
        var result: Result<Data, Error> = .failure(CocoaError(.fileReadUnknown))
        // Drained per file: reconcile reads every Note in one Vault worker call.
        autoreleasepool {
            NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: url, options: [], error: &coordinationError) { url in
                result = Result { try Data(contentsOf: url) }
            }
        }
        if let coordinationError { throw coordinationError }
        return try result.get()
    }

    func write(_ data: Data, to url: URL) throws {
        var coordinationError: NSError?
        var writeError: Error?
        NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: url, options: [.forReplacing], error: &coordinationError) { url in
            do {
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: url, options: .atomic)
            } catch {
                writeError = error
            }
        }
        if let error = coordinationError ?? writeError { throw error }
    }

    func move(_ source: URL, to destination: URL) throws {
        var coordinationError: NSError?
        var moveError: Error?
        let coordinator = NSFileCoordinator(filePresenter: nil)
        coordinator.coordinate(
            writingItemAt: source, options: [.forMoving],
            writingItemAt: destination, options: [.forReplacing],
            error: &coordinationError
        ) { source, destination in
            do {
                try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                coordinator.item(at: source, willMoveTo: destination)
                try FileManager.default.moveItem(at: source, to: destination)
                coordinator.item(at: source, didMoveTo: destination)
            } catch {
                moveError = error
            }
        }
        if let error = coordinationError ?? moveError { throw error }
    }

    func modificationDate(_ url: URL) throws -> Date {
        try url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate ?? .distantPast
    }
}
