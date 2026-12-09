import ArgumentParser
import Foundation

/// `folio setup`: links `~/.local/bin/folio` to this binary, and optionally makes `--vault` the default Vault.
/// Checks everything before changing anything: a real file in the way (`protected`) or a folder that isn't a
/// Vault (`vault_missing`) fails the whole command with nothing changed. Running it again is harmless.
struct SetupCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "setup",
        abstract: "Put folio on your PATH and set the default Vault.")

    @Option(name: .customLong("bin-dir"), help: ArgumentHelp(
        "Where to link the folio command.", valueName: "path"))
    var binDirectory = "~/.local/bin"

    @Option(name: .long, help: ArgumentHelp(
        "Make this existing Vault the default (writes ~/.config/folio/config.json).", valueName: "path"))
    var vault: String?

    @Flag(name: .long, help: "Print the result as JSON on stdout (errors as JSON on stderr).")
    var json = false

    func run() throws {
        let environment = CLIEnvironment.current
        let output = Output(json: json)
        let binary = Self.currentBinary
        let cli = Placement(
            path: environment.resolve(binDirectory).appending(path: "folio"), source: binary, mode: .link)

        // Check first, change nothing until everything is known to work.
        let vaultRoot = vault.map(environment.resolve)
        if let vaultRoot, !VaultDiscovery.isVault(vaultRoot) {
            throw CLIError(.vaultMissing, "No Vault at '\(vaultRoot.path)': it has no Notebooks/ folder.",
                           hint: "Pass an existing Vault, or create one first with 'folio init <path>'.",
                           details: ["path": .string(vaultRoot.path)])
        }
        let conflicts = [cli].filter { $0.state == .foreign }.map(\.path.path)
        guard conflicts.isEmpty else {
            throw CLIError(
                .protected,
                "Not replacing what's already there (it isn't a link setup made): \(conflicts.joined(separator: ", "))",
                hint: "Move it away and run setup again, or choose another place with --bin-dir / --skill-dir.",
                details: ["conflicts": .array(conflicts.map(JSONValue.string))])
        }

        let (status, previous) = try cli.apply()
        var vaultResult: Result.VaultConfig?
        if let vaultRoot {
            var config = try CLIConfig.load(from: environment.configFile)
            config.vault = vaultRoot.path
            try config.save(to: environment.configFile)
            vaultResult = .init(path: vaultRoot.path, configFile: environment.configFile.path)
        }

        let binDirectory = cli.path.deletingLastPathComponent()
        let inPath = environment.isInPath(binDirectory)
        var hints: [String] = []
        if !inPath { hints.append(environment.pathHint(for: binDirectory)) }

        let result = Result(
            cli: .init(path: cli.path.path, target: binary.path, status: status, previous: previous, inPath: inPath),
            vault: vaultResult, hints: hints)
        try output.emit(result) {
            var lines = ["folio:  \(cli.path.path) -> \(binary.path) (\(status.rawValue))"]
            if let vaultResult { lines.append("Vault:  \(vaultResult.path) (default, in \(vaultResult.configFile))") }
            return lines.joined(separator: "\n")
        }
        for hint in hints { output.diagnostic("hint: \(hint)") }
    }

    /// This executable's real file (not a symlink in front of it, such as an earlier setup's link).
    static var currentBinary: URL {
        let launched = Bundle.main.executableURL ?? URL(filePath: CommandLine.arguments[0])
        return launched.resolvingSymlinksInPath()
    }

    struct Result: Encodable {
        let cli: Link
        /// The default Vault written with `--vault`, otherwise `null`.
        let vault: VaultConfig?

        struct Link: Encodable {
            let path: String
            let target: String
            let status: Placement.Status
            /// Where a replaced symlink pointed.
            let previous: String?
            /// Whether the link's folder is in `PATH` (otherwise `hints` says how to add it).
            let inPath: Bool

            private enum CodingKeys: String, CodingKey { case path, target, status, previous, inPath }
            func encode(to encoder: any Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(path, forKey: .path)
                try c.encode(target, forKey: .target)
                try c.encode(status, forKey: .status)
                try c.encode(previous, forKey: .previous)
                try c.encode(inPath, forKey: .inPath)
            }
        }

        struct VaultConfig: Encodable {
            let path: String
            let configFile: String
        }

        /// Things the user still has to do (also printed on stderr).
        let hints: [String]

        private enum CodingKeys: String, CodingKey { case cli, vault, hints }
        func encode(to encoder: any Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(cli, forKey: .cli)
            try c.encode(vault, forKey: .vault)
            try c.encode(hints, forKey: .hints)
        }
    }
}

extension CLIEnvironment {
    /// Whether `directory` is one of the `PATH` entries.
    func isInPath(_ directory: URL) -> Bool {
        let wanted = [directory.standardizedFileURL.path, directory.resolvingSymlinksInPath().path]
        return (value("PATH") ?? "").split(separator: ":").contains { entry in
            let url = resolve(String(entry))
            return wanted.contains(url.path) || wanted.contains(url.resolvingSymlinksInPath().path)
        }
    }

    /// How to add `directory` to `PATH` in zsh (macOS's default shell); written with `$HOME` when it's under it.
    func pathHint(for directory: URL) -> String {
        let path = directory.standardizedFileURL.path
        let homePath = home.standardizedFileURL.path
        let shown = path.hasPrefix(homePath + "/") ? "$HOME" + path.dropFirst(homePath.count) : path
        return "\(path) isn't in your PATH. Add it with: echo 'export PATH=\"\(shown):$PATH\"' >> ~/.zshrc, "
            + "then open a new terminal."
    }
}
