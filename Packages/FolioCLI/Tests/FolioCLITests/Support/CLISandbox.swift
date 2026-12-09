import Foundation

/// One isolated world for running the built `folio` binary as a subprocess: a temporary `HOME` (so the config file
/// `~/.config/folio/config.json`, the index cache `~/Library/Caches/folio-cli/` and the default iCloud Drive Vault
/// all live inside it) and a Vault folder. Real file system, real SQLite. Removed on deinit.
///
/// Tests only look at what a user could see: `run(...)`'s stdout, stderr and exit code, and files on disk.
///
///     let s = try CLISandbox()                       // an initialized Vault at `s.vault`, FOLIO_VAULT points at it
///     try s.write("Notebooks/工作/周报.md", "本周…")
///     let r = try s.run("note", "list", "--json")
///     #expect(r.exitCode == 0)
///     #expect(try r.json()["notes"][0]["title"] == "周报")
final class CLISandbox {
    /// Everything lives below this temporary directory.
    let base: URL
    /// `HOME` for the subprocess.
    let home: URL
    /// The Vault folder: `<base>/Vault`. Initialized (Notebooks/收件箱 etc.) unless `init(initializeVault: false)`.
    let vault: URL
    /// The environment every `run` gets: a minimal one with `HOME` = `home` and `FOLIO_VAULT` = `vault`.
    /// Change it to test the discovery chain (`environment["FOLIO_VAULT"] = nil`).
    var environment: [String: String]

    /// - Parameter initializeVault: `false` leaves `vault` an empty folder (no `Notebooks/`), i.e. not a Vault.
    init(initializeVault: Bool = true) throws {
        base = FileManager.default.temporaryDirectory
            .appending(path: "FolioCLITests-\(UUID().uuidString)", directoryHint: .isDirectory)
            .resolvingSymlinksInPath()
        home = base.appending(path: "Home", directoryHint: .isDirectory)
        vault = base.appending(path: "Vault", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: vault, withIntermediateDirectories: true)
        if initializeVault {
            for directory in ["Notebooks/收件箱", "Attachments", "Books", ".folio", ".Trash"] {
                try FileManager.default.createDirectory(
                    at: vault.appending(path: directory), withIntermediateDirectories: true)
            }
        }
        environment = [
            "HOME": home.path,
            "PATH": "/usr/bin:/bin",
            "FOLIO_VAULT": vault.path,
        ]
    }

    deinit {
        // Undo any chmod a test did so the directory can be removed.
        if let paths = FileManager.default.enumerator(atPath: base.path) {
            for case let path as String in paths {
                try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: base.appending(path: path).path)
            }
        }
        try? FileManager.default.removeItem(at: base)
    }

    // MARK: - Running folio

    /// The binary under test: `$FOLIO_CLI_PATH` if set (e.g. the one inside a built Folio.app), otherwise the
    /// `folio` that SwiftPM built next to this test bundle.
    static var binary: URL {
        if let path = ProcessInfo.processInfo.environment["FOLIO_CLI_PATH"], !path.isEmpty {
            return URL(filePath: path)
        }
        return Bundle(for: CLISandbox.self).bundleURL.deletingLastPathComponent().appending(path: "folio")
    }

    /// Runs `folio <arguments>` with `environment`, in `directory` (default: `base`), feeding `stdin` if given,
    /// and waits for it to exit.
    @discardableResult
    func run(_ arguments: String..., stdin: String? = nil, in directory: URL? = nil) throws -> CLIResult {
        try run(arguments, stdin: stdin, in: directory)
    }

    @discardableResult
    func run(_ arguments: [String], stdin: String? = nil, in directory: URL? = nil) throws -> CLIResult {
        let process = Process()
        process.executableURL = Self.binary
        process.arguments = arguments
        process.environment = environment
        process.currentDirectoryURL = directory ?? base
        // stdin, stdout and stderr are files, not pipes: nothing to drain while it runs, so nothing can block
        // (tests run in parallel and would starve reader threads).
        let io = base.appending(path: "io-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: io, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: io) }
        let files = ["stdin", "stdout", "stderr"].map { io.appending(path: $0) }
        try Data((stdin ?? "").utf8).write(to: files[0])
        for file in files.dropFirst() { try Data().write(to: file) }
        let input = try FileHandle(forReadingFrom: files[0])
        let output = try FileHandle(forWritingTo: files[1])
        let errors = try FileHandle(forWritingTo: files[2])
        defer { try? input.close(); try? output.close(); try? errors.close() }
        process.standardInput = input
        process.standardOutput = output
        process.standardError = errors
        try process.run()
        process.waitUntilExit()
        return CLIResult(
            arguments: arguments,
            exitCode: process.terminationStatus,
            stdout: String(decoding: try Data(contentsOf: files[1]), as: UTF8.self),
            stderr: String(decoding: try Data(contentsOf: files[2]), as: UTF8.self))
    }

    // MARK: - Files

    /// `~/.config/folio/config.json` of the sandboxed `HOME`.
    var configFile: URL { home.appending(path: ".config/folio/config.json") }
    /// The CLI's index cache directory, `~/Library/Caches/folio-cli/Index`.
    var indexDirectory: URL { home.appending(path: "Library/Caches/folio-cli/Index", directoryHint: .isDirectory) }
    /// The default Vault location, `iCloud Drive/Folio`.
    var iCloudVault: URL { home.appending(path: "Library/Mobile Documents/com~apple~CloudDocs/Folio", directoryHint: .isDirectory) }

    /// The URL of a Vault-relative path.
    func url(_ path: String) -> URL { vault.appending(path: path) }

    /// Writes a file in the Vault (creating folders), optionally with a given modification date —
    /// as another editor or iCloud would.
    func write(_ path: String, _ text: String, modified: Date? = nil) throws {
        try write(url(path), text, modified: modified)
    }

    func write(_ url: URL, _ text: String, modified: Date? = nil) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
        if let modified { try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: url.path) }
    }

    func read(_ path: String) throws -> String {
        String(decoding: try Data(contentsOf: url(path)), as: UTF8.self)
    }

    func exists(_ path: String) -> Bool {
        FileManager.default.fileExists(atPath: url(path).path)
    }

    /// Every path below `directory`, relative to it, sorted: to assert that nothing was created.
    func contents(of directory: URL) -> [String] {
        (FileManager.default.subpaths(atPath: directory.path) ?? []).sorted()
    }

    /// A fixed date: `"2026-11-01 09:00"` in UTC.
    static func date(_ string: String) -> Date {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f.date(from: string)!
    }
}

/// What one `folio` run printed and returned.
struct CLIResult: CustomStringConvertible {
    let arguments: [String]
    let exitCode: Int32
    let stdout: String
    let stderr: String

    /// stdout parsed as JSON (throws if it isn't exactly one JSON document).
    func json() throws -> JSON { try JSON(parsing: stdout) }

    /// stderr parsed as JSON: the error object `{"error": {"code", "message", "hint", …}}` in `--json` mode.
    func errorJSON() throws -> JSON { try JSON(parsing: stderr) }

    /// The `error.code` of a `--json` run's stderr, or `nil`.
    var errorCode: String? { (try? errorJSON())?["error"]["code"].string }

    var description: String {
        "folio \(arguments.joined(separator: " ")) → exit \(exitCode)\n--- stdout\n\(stdout)\n--- stderr\n\(stderr)"
    }
}
