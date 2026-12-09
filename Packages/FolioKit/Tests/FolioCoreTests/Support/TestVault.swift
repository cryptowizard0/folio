import Foundation
import Synchronization
import FolioCore

/// A clock the test controls. Starts at 2026-12-04 15:30:00 in Asia/Shanghai.
final class TestClock: Sendable {
    static let timeZone = TimeZone(identifier: "Asia/Shanghai")!
    private let current: Mutex<Date>

    init(_ date: Date = TestClock.date("2026-12-04 15:30:00")) {
        current = Mutex(date)
    }

    var now: Date { current.withLock { $0 } }
    func set(_ date: Date) { current.withLock { $0 = date } }
    func advance(by seconds: TimeInterval) { current.withLock { $0 = $0.addingTimeInterval(seconds) } }

    var vaultClock: VaultClock {
        VaultClock(timeZone: Self.timeZone) { [self] in now }
    }

    /// Parses "yyyy-MM-dd HH:mm:ss" in the test time zone.
    static func date(_ string: String) -> Date {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = timeZone
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f.date(from: string)!
    }
}

/// A thread-safe set of absolute paths.
final class PathSet: Sendable {
    let paths = Mutex<Set<String>>([])
}

/// A fresh temporary directory used as the Vault, plus a separate directory for the index.
/// Real file system, real SQLite. Removed on deinit.
final class TestVault {
    let root: URL
    let indexURL: URL
    let clock = TestClock()
    private(set) var vault: Vault!
    private let base: URL
    /// Absolute paths of the files simulated as "in iCloud, not downloaded yet".
    private let notDownloaded = PathSet()
    /// Absolute paths of the files simulated as having unresolved iCloud conflict versions.
    private let conflicted = PathSet()

    init() throws {
        base = FileManager.default.temporaryDirectory
            .appending(path: "FolioTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        root = base.appending(path: "Vault", directoryHint: .isDirectory)
        indexURL = base.appending(path: "Index/index.sqlite")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try reopen()
    }

    deinit {
        vault = nil
        try? FileManager.default.removeItem(at: base)
    }

    /// Closes the current Vault and opens the same folder again with the same index (like an app relaunch).
    func reopen() throws {
        vault = nil
        vault = try Vault.open(at: root, indexURL: indexURL, clock: clock.vaultClock, downloads: iCloud)
    }

    /// Another process on this Mac (the `folio` CLI, a second CLI run) using the same Vault folder: opened like the
    /// CLI opens it, with its own index named `name`, the same clock and simulated iCloud state.
    func openAnother(_ name: String) throws -> Vault {
        try Vault.openExisting(
            at: root, indexURL: base.appending(path: "\(name)/index.sqlite"), clock: clock.vaultClock, downloads: iCloud)
    }

    /// The simulated iCloud state of this Vault's files (see `setNotDownloaded`, `setHasICloudConflicts`).
    var iCloud: ICloudDownloads {
        let notDownloaded = self.notDownloaded
        let conflicted = self.conflicted
        return ICloudDownloads(
            isNotDownloaded: { url in
                notDownloaded.paths.withLock { $0.contains(url.standardizedFileURL.path) } ? true : nil
            },
            hasUnresolvedConflicts: { url in
                conflicted.paths.withLock { $0.contains(url.standardizedFileURL.path) } ? true : nil
            })
    }

    /// Simulates iCloud: the file at `relativePath` has (`true`) or no longer has unresolved conflict versions.
    /// There are no actual `NSFileVersion`s behind it, so resolving finds nothing to save.
    func setHasICloudConflicts(_ relativePath: String, _ conflicted: Bool = true) {
        let path = url(relativePath).standardizedFileURL.path
        self.conflicted.paths.withLock { if conflicted { $0.insert(path) } else { $0.remove(path) } }
    }

    /// Simulates iCloud: the file at `relativePath` is (`false`) or isn't yet (`true`) downloaded to this Mac.
    /// Reading it still works here; in the app it would block until the download lands.
    func setNotDownloaded(_ relativePath: String, _ notDownloaded: Bool = true) {
        let path = url(relativePath).standardizedFileURL.path
        self.notDownloaded.paths.withLock { if notDownloaded { $0.insert(path) } else { $0.remove(path) } }
    }

    // MARK: - Simulated external tools (Finder, Obsidian, iCloud)

    func url(_ relativePath: String) -> URL {
        root.appending(path: relativePath)
    }

    func exists(_ relativePath: String) -> Bool {
        FileManager.default.fileExists(atPath: url(relativePath).path)
    }

    func isDirectory(_ relativePath: String) -> Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: url(relativePath).path, isDirectory: &isDir) && isDir.boolValue
    }

    func read(_ relativePath: String) throws -> String {
        try String(contentsOf: url(relativePath), encoding: .utf8)
    }

    /// Writes a file the way an external editor would, optionally stamping its modification date.
    func write(_ relativePath: String, _ contents: String = "", modified: Date? = nil) throws {
        let fileURL = url(relativePath)
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(contents.utf8).write(to: fileURL)
        if let modified {
            try setModified(relativePath, modified)
        }
    }

    func setModified(_ relativePath: String, _ date: Date) throws {
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url(relativePath).path)
    }

    func mkdir(_ relativePath: String) throws {
        try FileManager.default.createDirectory(at: url(relativePath), withIntermediateDirectories: true)
    }

    func remove(_ relativePath: String) throws {
        try FileManager.default.removeItem(at: url(relativePath))
    }

    func files(in relativeDirectory: String) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: url(relativeDirectory).path)
            .filter { !$0.hasPrefix(".") }
            .sorted()
    }
}

/// Runs `body(0..<count)` on as many threads at once as the system allows; rethrows the first error thrown.
func concurrently(_ count: Int, _ body: @Sendable (Int) throws -> Void) throws {
    let errors = Mutex<[any Error]>([])
    DispatchQueue.concurrentPerform(iterations: count) { i in
        do { try body(i) } catch { errors.withLock { $0.append(error) } }
    }
    if let error = errors.withLock({ $0.first }) { throw error }
}
