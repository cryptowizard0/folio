import Foundation
import FolioReader

/// Unpacked EPUBs, in `Caches/Folio/epub/<bookId>/` (MVP §4.7). A cache: safe to delete at any time. A Book's
/// content never changes under the same Book ID, so an unpacked copy stays valid; only the most recently opened
/// few are kept.
enum EPUBCache {
    static let keptBooks = 5
    /// Written last, so a half-finished unpack is never mistaken for a good one.
    private static let completeMarker = ".folio-unpacked"

    /// The unpacked folder for the Book at `url`, unpacking it first if needed, and the parsed package.
    /// Blocks on I/O (may wait for iCloud to download the file).
    nonisolated static func unpacked(_ url: URL, id: BookID) throws -> (directory: URL, book: EPUBBook) {
        let fileManager = FileManager.default
        let root = try fileManager.url(for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appending(path: "Folio/epub", directoryHint: .isDirectory)
        let directory = root.appending(path: id.rawValue, directoryHint: .isDirectory)
        let marker = directory.appending(path: completeMarker)

        if !fileManager.fileExists(atPath: marker.path(percentEncoded: false)) {
            try? fileManager.removeItem(at: directory)
            var coordinationError: NSError?
            var unpackError: (any Error)?
            NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: url, options: [], error: &coordinationError) { url in
                do { try EPUBBook.unpack(url, into: directory) } catch { unpackError = error }
            }
            if let error = coordinationError ?? unpackError {
                try? fileManager.removeItem(at: directory)
                throw error
            }
            try Data().write(to: marker)
        } else {
            // Most recently opened = newest marker.
            try? fileManager.setAttributes([.modificationDate: Date()], ofItemAtPath: marker.path(percentEncoded: false))
        }
        evictOldBooks(in: root)
        return (directory, try EPUBBook.open(unpackedAt: directory))
    }

    private nonisolated static func evictOldBooks(in root: URL) {
        let fileManager = FileManager.default
        guard let names = try? fileManager.contentsOfDirectory(atPath: root.path(percentEncoded: false)) else { return }
        let books = names.map { root.appending(path: $0, directoryHint: .isDirectory) }.map { directory in
            let marker = directory.appending(path: completeMarker).path(percentEncoded: false)
            let date = (try? fileManager.attributesOfItem(atPath: marker)[.modificationDate] as? Date) ?? .distantPast
            return (directory, date)
        }
        for (directory, _) in books.sorted(by: { $0.1 > $1.1 }).dropFirst(keptBooks) {
            try? fileManager.removeItem(at: directory)
        }
    }
}
