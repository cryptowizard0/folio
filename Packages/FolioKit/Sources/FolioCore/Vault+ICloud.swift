import Foundation

/// Whether a Note's or Book's file is on this Mac.
public enum DownloadState: Hashable, Sendable {
    /// The file is here (or isn't in iCloud at all): reading it won't wait.
    case local
    /// iCloud hasn't downloaded the file yet; a download has been requested. Show "下载中"; once it lands the
    /// watcher reports the path and `reconcile` re-reads it (`.noteModified`).
    case downloading
}

/// Which Vault files iCloud hasn't downloaded yet, and which have unresolved iCloud conflict versions.
/// `.system` asks the file system; tests simulate iCloud by passing their own answers (like `VaultClock` for time).
public struct ICloudDownloads: Sendable {
    /// `true`/`false` overrides the file system's answer for that file; `nil` asks the file system.
    let isNotDownloaded: @Sendable (URL) -> Bool?
    /// Same, for "has unresolved conflict versions".
    let hasUnresolvedConflicts: @Sendable (URL) -> Bool?

    public init(
        isNotDownloaded: @escaping @Sendable (URL) -> Bool?,
        hasUnresolvedConflicts: @escaping @Sendable (URL) -> Bool? = { _ in nil }
    ) {
        self.isNotDownloaded = isNotDownloaded
        self.hasUnresolvedConflicts = hasUnresolvedConflicts
    }

    public static var system: ICloudDownloads { ICloudDownloads { _ in nil } }
}

/// What reconciling needs to know about one Vault file on disk, read in a single resource-value fetch.
struct VaultFileState {
    var modified: Double
    /// iCloud Drive holds only a dataless placeholder: reading it would block on a download.
    var needsDownload: Bool
    /// iCloud has an older or newer local copy than the server's: ask for the current one, but it's readable.
    var isStale: Bool
    var hasICloudConflicts: Bool

    init(_ url: URL, downloads: ICloudDownloads) throws {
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
        needsDownload = downloads.isNotDownloaded(url) ?? (ubiquitous && status == .notDownloaded)
        isStale = ubiquitous && status != nil && status != .current
        hasICloudConflicts = downloads.hasUnresolvedConflicts(url) ?? (ubiquitous && values.ubiquitousItemHasUnresolvedConflicts == true)
    }
}

extension Vault {
    /// Call before opening a Note: if iCloud hasn't downloaded its file yet, starts the download and returns
    /// `.downloading` (don't call `body(of:)` yet, it would block until the download finishes).
    public func downloadState(of id: NoteID) -> DownloadState {
        downloadState(at: id.path)
    }

    /// Reads the file's state in one resource-value fetch (see `VaultFileState`).
    func fileState(at path: String) throws -> VaultFileState {
        try VaultFileState(layout.url(path), downloads: downloads)
    }

    /// `.downloading` (and asks iCloud for the file) if it isn't on this Mac yet; a stale copy is refreshed too.
    func downloadState(at path: String) -> DownloadState {
        guard let state = try? fileState(at: path) else { return .local }
        if state.isStale || state.needsDownload {
            try? FileManager.default.startDownloadingUbiquitousItem(at: layout.url(path))
        }
        return state.needsDownload ? .downloading : .local
    }

    /// An index entry for a Note whose file isn't downloaded yet: listed with its title and date but no text.
    /// Its recorded modification time is nudged off the file's, so the first reconcile after the download
    /// lands sees a difference and reads the real text.
    func indexPlaceholder(at path: String, modified: Double) throws {
        guard let notePath = NotePath(path) else { return }
        try index.upsert(IndexedNote(
            path: path, notebook: notePath.notebook, title: notePath.title,
            snippet: "", modified: modified - Self.notDownloadedOffset, body: "", isPlaceholder: true))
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
        try files.writing(url, options: []) { try NSFileVersion.removeOtherVersionsOfItem(at: $0) }
        return changes
    }
}
