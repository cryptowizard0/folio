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
        let path = root.standardizedFileURL.resolvingSymlinksInPath().path(percentEncoded: false)
        let key = SHA256.hash(data: Data(path.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
        return indexDirectory.appending(path: "\(key).sqlite")
    }

    /// `path` as given on the command line or in the environment: `~` expanded, relative to the current directory.
    public func resolve(_ path: String) -> URL {
        var path = path
        if path == "~" || path.hasPrefix("~/") { path = home.path(percentEncoded: false) + path.dropFirst() }
        let url = path.hasPrefix("/")
            ? URL(filePath: path, directoryHint: .isDirectory)
            : currentDirectory.appending(path: path, directoryHint: .isDirectory)
        return url.standardizedFileURL
    }

    /// How the Vault learns which files iCloud hasn't downloaded or has conflict versions of: the file system,
    /// unless the test hooks `FOLIO_TEST_ICLOUD_NOT_DOWNLOADED` / `FOLIO_TEST_ICLOUD_CONFLICTS` (newline-separated
    /// Vault-relative paths) simulate them. The hooks only change what is reported, never what is written.
    public func iCloud(for root: URL) -> ICloudDownloads {
        let notDownloaded = simulatedPaths("FOLIO_TEST_ICLOUD_NOT_DOWNLOADED")
        let conflicts = simulatedPaths("FOLIO_TEST_ICLOUD_CONFLICTS")
        guard !notDownloaded.isEmpty || !conflicts.isEmpty else { return .system }
        let rootPath = root.standardizedFileURL.path(percentEncoded: false)
        let relative: @Sendable (URL) -> String = { url in
            let path = url.standardizedFileURL.path(percentEncoded: false)
            guard path.hasPrefix(rootPath) else { return path }
            return String(path.dropFirst(rootPath.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        }
        return ICloudDownloads(
            isNotDownloaded: { notDownloaded.contains(relative($0)) ? true : nil },
            hasUnresolvedConflicts: { conflicts.contains(relative($0)) ? true : nil })
    }

    func simulatedPaths(_ name: String) -> Set<String> {
        Set((value(name) ?? "").split(whereSeparator: \.isNewline).map(String.init))
    }
}
