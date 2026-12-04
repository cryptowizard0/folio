import Foundation

/// Whether a Note's file is on this Mac.
public enum NoteDownloadState: Hashable, Sendable {
    /// The file is here (or isn't in iCloud at all): `body(of:)` won't wait.
    case local
    /// iCloud hasn't downloaded the file yet; a download has been requested. Show "下载中"; once it lands the
    /// watcher reports the path and `reconcile` re-reads it (`.noteModified`).
    case downloading
}

/// What reconciling needs to know about one Note file on disk, read in a single resource-value fetch.
struct NoteFileState {
    var modified: Double
    /// iCloud Drive holds only a dataless placeholder: reading it would block on a download.
    var needsDownload: Bool
    /// iCloud has an older or newer local copy than the server's: ask for the current one, but it's readable.
    var isStale: Bool
    var hasICloudConflicts: Bool

    init(_ url: URL) throws {
        // Drained here: reconcile calls this for every Note in one go (one autorelease pool per Vault worker
        // call), and the File Provider lookups behind these keys leave ~4 KB per file until the pool drains.
        let values = try autoreleasepool {
            try url.resourceValues(forKeys: [
                .contentModificationDateKey, .isUbiquitousItemKey,
                .ubiquitousItemDownloadingStatusKey, .ubiquitousItemHasUnresolvedConflictsKey,
            ])
        }
        modified = (values.contentModificationDate ?? .distantPast).timeIntervalSince1970
        let ubiquitous = values.isUbiquitousItem == true
        let status = values.ubiquitousItemDownloadingStatus
        needsDownload = ubiquitous && status == .notDownloaded
        isStale = ubiquitous && status != nil && status != .current
        hasICloudConflicts = ubiquitous && values.ubiquitousItemHasUnresolvedConflicts == true
    }
}

extension Vault {
    /// Call before opening a Note: if iCloud hasn't downloaded its file yet, starts the download and returns
    /// `.downloading` (don't call `body(of:)` yet, it would block until the download finishes).
    public func downloadState(of id: NoteID) -> NoteDownloadState {
        let url = layout.url(id.path)
        guard let state = try? NoteFileState(url) else { return .local }
        if state.isStale { try? FileManager.default.startDownloadingUbiquitousItem(at: url) }
        return state.needsDownload ? .downloading : .local
    }

    /// An index entry for a Note whose file isn't downloaded yet: listed with its title and date but no text.
    /// Its recorded modification time is nudged off the file's, so the first reconcile after the download
    /// lands sees a difference and reads the real text.
    func indexPlaceholder(at path: String, modified: Double) throws {
        guard let notePath = NotePath(path) else { return }
        try index.upsert(IndexedNote(
            path: path, notebook: notePath.notebook, title: notePath.title,
            snippet: "", modified: modified - Self.notDownloadedOffset, body: ""))
    }

    static let notDownloadedOffset = 0.001

    /// Saves each unresolved iCloud conflict version of the Note at `path` as a Conflict copy, marks it
    /// resolved and removes it. The current version stays at `path`. Call inside `mutation`.
    func resolveICloudConflicts(at path: String) throws -> [VaultChange] {
        let url = layout.url(path)
        guard let losers = NSFileVersion.unresolvedConflictVersionsOfItem(at: url), !losers.isEmpty else { return [] }
        var changes: [VaultChange] = []
        for version in losers {
            let text = String(decoding: try Data(contentsOf: version.url), as: UTF8.self)
            let copy = try saveConflictCopy(text, of: path)
            version.isResolved = true
            changes.append(.conflictCopyCreated(copy, of: NoteID(path: path)))
        }
        var coordinationError: NSError?
        var removeError: Error?
        NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: url, options: [], error: &coordinationError) { url in
            do { try NSFileVersion.removeOtherVersionsOfItem(at: url) } catch { removeError = error }
        }
        if let error = coordinationError ?? removeError { throw error }
        return changes
    }
}
