import ArgumentParser
import Foundation

/// `folio setup` (spec #16, ADR 0002): one command to make folio usable from a terminal and by Agents.
///
/// - links `~/.local/bin/folio` (or `--bin-dir`) to this binary, normally `Folio.app/Contents/MacOS/folio`;
/// - links `folio` in each detected Agent's skills folder (or each `--skill-dir`) to the Skill that ships with this
///   binary (`Folio.app/Contents/Resources/Skills/folio`; in development the repository's `Skills/folio`), so
///   updating Folio.app updates the Skill too. `--copy` copies it instead;
/// - with `--vault`, makes that Vault the default (`~/.config/folio/config.json`).
///
/// Checks everything before changing anything: a file or folder in the way that setup didn't make (`protected`),
/// a `--vault` that isn't a Vault (`vault_missing`) or a missing Skill (`not_found`) fails the whole command with
/// nothing changed. Running it again is harmless: what is already right is reported `unchanged`.
struct SetupCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "setup",
        abstract: "Put folio on your PATH, install the folio Skill for your Agents, and set the default Vault.",
        discussion: """
            Agents are detected by their config folders: Claude Code ($CLAUDE_CONFIG_DIR or ~/.claude → \
            <it>/skills), Codex ($CODEX_HOME or ~/.codex → ~/.agents/skills), Antigravity (~/.gemini → \
            ~/.gemini/config/skills). The Skill is linked, not copied, so it stays the same version as Folio.app.
            """)

    @Option(name: .customLong("bin-dir"), help: ArgumentHelp(
        "Where to link the folio command.", valueName: "path"))
    var binDirectory = "~/.local/bin"

    @Option(name: .customLong("skill-dir"), help: ArgumentHelp(
        "An Agent's skills folder to install the Skill into, as <path>/folio. Repeatable; turns off detection.",
        valueName: "path"))
    var skillDirectories: [String] = []

    @Flag(name: .long, help: "Copy the Skill instead of linking it (for Agents that don't follow symlinks; rerun setup after updating Folio.app).")
    var copy = false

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

        // Check first; change nothing until everything is known to work.
        let vaultRoot = vault.map(environment.resolve)
        if let vaultRoot, !VaultDiscovery.isVault(vaultRoot) {
            throw CLIError(.vaultMissing, "No Vault at '\(vaultRoot.path)': it has no Notebooks/ folder.",
                           hint: "Pass an existing Vault, or create one first with 'folio init <path>'.",
                           details: ["path": .string(vaultRoot.path)])
        }
        let skillFolders = skillDirectories.isEmpty
            ? AgentSkillFolder.detected(in: environment)
            : skillDirectories.map { AgentSkillFolder(agent: nil, url: environment.resolve($0)) }
        var skillSource: URL?
        if !skillFolders.isEmpty {
            guard let source = Self.skillSource(next: binary) else {
                throw CLIError(.notFound, "The folio Skill isn't next to this folio binary (\(binary.path)).",
                               hint: "Run the folio inside Folio.app: /Applications/Folio.app/Contents/MacOS/folio setup")
            }
            skillSource = source
        }
        let skills = skillFolders.map { folder in
            (folder, Placement(path: folder.url.appending(path: "folio"), source: skillSource!, mode: copy ? .copy : .link))
        }
        let conflicts = ([cli] + skills.map(\.1)).filter { $0.state == .foreign }.map(\.path.path)
        guard conflicts.isEmpty else {
            throw CLIError(
                .protected,
                "Not replacing what's already there (setup didn't put it there): \(conflicts.joined(separator: ", "))",
                hint: "Move it away and run setup again, or choose another place with --bin-dir / --skill-dir.",
                details: ["conflicts": .array(conflicts.map(JSONValue.string))])
        }

        let cliChange = try cli.apply()
        var skillResults: [Result.Skill] = []
        for (folder, placement) in skills {
            let change = try placement.apply()
            skillResults.append(.init(agent: folder.agent, path: placement.path.path, target: placement.source.path,
                                      mode: placement.mode, status: change.status, previous: change.previous))
        }
        var vaultResult: Result.VaultConfig?
        if let vaultRoot {
            var config = try CLIConfig.load(from: environment.configFile)
            config.vault = vaultRoot.path
            try config.save(to: environment.configFile)
            vaultResult = .init(path: vaultRoot.path, configFile: environment.configFile.path)
        }

        let binFolder = cli.path.deletingLastPathComponent()
        let inPath = environment.isInPath(binFolder)
        var hints: [String] = []
        if !inPath { hints.append(environment.pathHint(for: binFolder)) }
        if skills.isEmpty {
            hints.append("No Agent found (~/.claude, ~/.codex, ~/.gemini), so the Skill wasn't installed. "
                + "Pass --skill-dir <your Agent's skills folder> to install it.")
        }

        let result = Result(
            cli: .init(path: cli.path.path, target: binary.path, status: cliChange.status,
                       previous: cliChange.previous, inPath: inPath),
            skillSource: skillSource?.path, skills: skillResults, vault: vaultResult, hints: hints)
        try output.emit(result) {
            var lines = ["folio:  \(cli.path.path) -> \(binary.path) (\(cliChange.status.rawValue))"]
            for skill in skillResults {
                let arrow = skill.mode == .link ? "->" : "copied from"
                let agent = skill.agent.map { "\($0), " } ?? ""
                lines.append("Skill:  \(skill.path) \(arrow) \(skill.target) (\(agent)\(skill.status.rawValue))")
            }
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

    /// The Skill that belongs to `binary`: `Folio.app/Contents/Resources/Skills/folio` next to
    /// `Contents/MacOS/folio`; for a development build, the `Skills/folio` of the repository it was built from.
    static func skillSource(next binary: URL) -> URL? {
        func isSkill(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.appending(path: "SKILL.md").path) }
        let bundled = binary.deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Resources/Skills/folio", directoryHint: .isDirectory)
        if isSkill(bundled) { return bundled }
        var folder = URL(filePath: #filePath).deletingLastPathComponent()
        while folder.pathComponents.count > 1 {
            let candidate = folder.appending(path: "Skills/folio", directoryHint: .isDirectory)
            if isSkill(candidate) { return candidate.resolvingSymlinksInPath() }
            folder.deleteLastPathComponent()
        }
        return nil
    }

    struct Result: Encodable {
        let cli: Link
        /// The Skill folder the links point to (or the copies were made from); `null` if no Agent was found.
        let skillSource: String?
        let skills: [Skill]
        /// The default Vault written with `--vault`, otherwise `null`.
        let vault: VaultConfig?
        /// Things the user still has to do (also printed on stderr).
        let hints: [String]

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

        struct Skill: Encodable {
            /// "Claude Code", "Codex", "Antigravity"; `null` for a `--skill-dir`.
            let agent: String?
            let path: String
            let target: String
            let mode: Placement.Mode
            let status: Placement.Status
            let previous: String?

            private enum CodingKeys: String, CodingKey { case agent, path, target, mode, status, previous }
            func encode(to encoder: any Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(agent, forKey: .agent)
                try c.encode(path, forKey: .path)
                try c.encode(target, forKey: .target)
                try c.encode(mode, forKey: .mode)
                try c.encode(status, forKey: .status)
                try c.encode(previous, forKey: .previous)
            }
        }

        struct VaultConfig: Encodable {
            let path: String
            let configFile: String
        }

        private enum CodingKeys: String, CodingKey { case cli, skillSource, skills, vault, hints }
        func encode(to encoder: any Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(cli, forKey: .cli)
            try c.encode(skillSource, forKey: .skillSource)
            try c.encode(skills, forKey: .skills)
            try c.encode(vault, forKey: .vault)
            try c.encode(hints, forKey: .hints)
        }
    }
}

/// A skills folder of an Agent installed on this Mac: the Skill goes in `<url>/folio`.
/// (User-level folders, checked against each Agent's docs in December 2026.)
struct AgentSkillFolder {
    /// `nil` for a folder given with `--skill-dir`.
    let agent: String?
    let url: URL

    /// The Agents whose config folder exists, in a fixed order.
    static func detected(in environment: CLIEnvironment) -> [AgentSkillFolder] {
        func exists(_ url: URL) -> Bool {
            var isDirectory: ObjCBool = false
            return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
        }
        let home = environment.home
        var folders: [AgentSkillFolder] = []
        // Claude Code reads ~/.claude/skills ($CLAUDE_CONFIG_DIR moves ~/.claude).
        let claude = environment.value("CLAUDE_CONFIG_DIR").map(environment.resolve)
            ?? home.appending(path: ".claude", directoryHint: .isDirectory)
        if exists(claude) { folders.append(.init(agent: "Claude Code", url: claude.appending(path: "skills"))) }
        // Codex reads ~/.agents/skills ($CODEX_HOME/skills is the deprecated location).
        let codex = environment.value("CODEX_HOME").map(environment.resolve)
            ?? home.appending(path: ".codex", directoryHint: .isDirectory)
        if exists(codex) { folders.append(.init(agent: "Codex", url: home.appending(path: ".agents/skills"))) }
        // Antigravity (app, CLI and IDE) all read ~/.gemini/config/skills.
        let gemini = home.appending(path: ".gemini", directoryHint: .isDirectory)
        if exists(gemini) { folders.append(.init(agent: "Antigravity", url: gemini.appending(path: "config/skills"))) }
        return folders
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
