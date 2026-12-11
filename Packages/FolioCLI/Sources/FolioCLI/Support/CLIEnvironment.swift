import CryptoKit
import Foundation
import FolioCore

/// The process environment the CLI depends on, and the per-user locations derived from it. Everything hangs off
/// `$HOME`, so the black-box tests isolate a run just by pointing `HOME` at a temporary folder.
///
/// - config file: `~/.config/folio/config.json`
/// - index cache: `~/Library/Caches/folio-cli/Index/<hash of the Vault path>.sqlite` (never the app's index, ADR 0002)
/// - default Vault: `~/Library/Mobile Documents/com~apple~CloudDocs/Folio` (iCloud Drive/Folio)
public struct CLIEnvironment: Sendable {
    public var variables: [String: String]
    /// The directory relative paths are resolved against.
    public var currentDirectory: URL

    public init(variables: [String: String], currentDirectory: URL) {
        self.variables = variables
        self.currentDirectory = currentDirectory
    }

    public static var current: CLIEnvironment {
        CLIEnvironment(
            variables: ProcessInfo.processInfo.environment,
            currentDirectory: URL(filePath: FileManager.default.currentDirectoryPath, directoryHint: .isDirectory))
    }

    /// A non-empty environment variable.
    public func value(_ name: String) -> String? {
        guard let value = variables[name], !value.isEmpty else { return nil }
        return value
    }

    public var home: URL {
        URL(filePath: value("HOME") ?? NSHomeDirectory(), directoryHint: .isDirectory)
    }

    public var configFile: URL { home.appending(path: ".config/folio/config.json") }

    public var indexDirectory: URL { home.appending(path: "Library/Caches/folio-cli/Index", directoryHint: .isDirectory) }

    public var defaultVault: URL {
        home.appending(path: "Library/Mobile Documents/com~apple~CloudDocs/Folio", directoryHint: .isDirectory)
    }

    /// The CLI's own index for the Vault at `root`: one per Vault folder (keyed by its resolved path).
    public func indexURL(for root: URL) -> URL {
        let path = root.standardizedFileURL.resolvingSymlinksInPath().path
        let key = SHA256.hash(data: Data(path.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
        return indexDirectory.appending(path: "\(key).sqlite")
    }

    /// The folder `path` names, as given on the command line or in the environment: `~` expanded, relative to the
    /// current directory.
    public func resolve(_ path: String) -> URL {
        resolve(path, directoryHint: .isDirectory)
    }

    /// `path` as given on the command line or in the environment: `~` expanded, relative to the current directory.
    /// Pass `.notDirectory` for a file (a Book or image to import).
    public func resolve(_ path: String, directoryHint: URL.DirectoryHint) -> URL {
        var path = path
        if path == "~" || path.hasPrefix("~/") { path = home.path + path.dropFirst() }
        let url = path.hasPrefix("/")
            ? URL(filePath: path, directoryHint: directoryHint)
            : currentDirectory.appending(path: path, directoryHint: directoryHint)
        return url.standardizedFileURL
    }

    /// "Now" and the local time zone (`TZ`), for reading relative durations and dates on the command line.
    /// Test hook: `FOLIO_TEST_NOW` (ISO 8601, `2026-11-08T12:00:00Z`) fixes "now" so the black-box tests don't depend
    /// on when they run. Honoured in release builds too, like the iCloud hooks (ADR 0002): it only changes which Notes a
    /// query reports, never what is written, and it is read nowhere else.
    public var clock: VaultClock {
        if let text = value("FOLIO_TEST_NOW"), let now = try? Date(text, strategy: .iso8601) {
            return VaultClock { now }
        }
        return .system
    }

    /// The iCloud states the black-box tests simulate (see `ICloudTestHooks`). The only place they're read.
    var iCloudTestHooks: ICloudTestHooks {
        func paths(_ name: String) -> Set<String> {
            Set((value(name) ?? "").split(whereSeparator: \.isNewline).map(String.init))
        }
        return ICloudTestHooks(
            notDownloaded: paths("FOLIO_TEST_ICLOUD_NOT_DOWNLOADED"), conflicts: paths("FOLIO_TEST_ICLOUD_CONFLICTS"))
    }

    /// How the Vault learns which files iCloud hasn't downloaded or has conflict versions of: the file system,
    /// unless `iCloudTestHooks` simulate them.
    public func iCloud(for root: URL) -> ICloudDownloads {
        let hooks = iCloudTestHooks
        guard !hooks.isEmpty else { return .system }
        let rootPath = root.standardizedFileURL.path
        let relative: @Sendable (URL) -> String = { url in
            let path = url.standardizedFileURL.path
            guard path.hasPrefix(rootPath) else { return path }
            return String(path.dropFirst(rootPath.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        }
        return ICloudDownloads(
            isNotDownloaded: { hooks.notDownloaded.contains(relative($0)) ? true : nil },
            hasUnresolvedConflicts: { hooks.conflicts.contains(relative($0)) ? true : nil })
    }
}

/// Test hooks: `FOLIO_TEST_ICLOUD_NOT_DOWNLOADED` and `FOLIO_TEST_ICLOUD_CONFLICTS` hold newline-separated
/// Vault-relative paths that the CLI then treats as not downloaded from iCloud, or as having unresolved iCloud
/// conflict versions. That is how the black-box tests reach exit code 7 and the iCloud counts of `status` without
/// iCloud.
///
/// They are honoured in release builds too, on purpose: CI runs the same black-box suite against the `folio` inside
/// the Release Folio.app (ADR 0002). They only change what is reported (a Note read fails with `not_downloaded`, a
/// count goes up), never what is written, and they are read nowhere but `CLIEnvironment.iCloudTestHooks`.
struct ICloudTestHooks: Sendable {
    var notDownloaded: Set<String>
    var conflicts: Set<String>

    var isEmpty: Bool { notDownloaded.isEmpty && conflicts.isEmpty }
}
