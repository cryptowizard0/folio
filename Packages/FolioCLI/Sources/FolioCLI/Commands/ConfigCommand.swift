import ArgumentParser
import Foundation

/// `folio config …`: the default Vault in `~/.config/folio/config.json`.
struct ConfigCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "config",
        abstract: "Show or change the CLI configuration (the default Vault).",
        subcommands: [
            ConfigShow.self,
            ConfigSetVault.self,
        ]
    )
}

/// `folio config show`: the config file, each source of the discovery chain, and the Vault it resolves to.
/// Works without a Vault (it's how to find out why there isn't one).
struct ConfigShow: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "show",
        abstract: "Show the config file, FOLIO_VAULT, and which Vault commands would use.")

    @OptionGroup var global: GlobalOptions

    func run() throws {
        let environment = CLIEnvironment.current
        let config = try CLIConfig.load(from: environment.configFile)
        let chosen = try VaultDiscovery(environment: environment).choose(flag: global.vault)
        let isVault = VaultDiscovery.isVault(chosen.url)
        let result = Result(
            configFile: environment.configFile.path,
            configVault: config.vault,
            environmentVault: environment.value("FOLIO_VAULT"),
            vault: .init(path: chosen.url.path, source: chosen.source, isVault: isVault),
            indexFile: environment.indexURL(for: chosen.url).path)
        try global.output.emit(result) {
            """
            Vault:        \(chosen.url.path) (from \(chosen.source.description))\(isVault ? "" : " — not a Vault: no Notebooks/ folder")
            Config file:  \(environment.configFile.path)
            Config vault: \(config.vault ?? "(not set)")
            FOLIO_VAULT:  \(environment.value("FOLIO_VAULT") ?? "(not set)")
            Index:        \(result.indexFile)
            """
        }
    }

    struct Result: Encodable {
        let configFile: String
        let configVault: String?
        let environmentVault: String?
        let vault: Resolved
        /// The CLI's index cache for that Vault.
        let indexFile: String

        struct Resolved: Encodable {
            let path: String
            let source: VaultSource
            /// Whether it has a Notebooks/ folder; commands fail with vault_missing otherwise.
            let isVault: Bool
        }

        private enum CodingKeys: String, CodingKey { case configFile, configVault, environmentVault, vault, indexFile }

        func encode(to encoder: any Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(configFile, forKey: .configFile)
            try c.encode(configVault, forKey: .configVault)
            try c.encode(environmentVault, forKey: .environmentVault)
            try c.encode(vault, forKey: .vault)
            try c.encode(indexFile, forKey: .indexFile)
        }
    }
}

/// `folio config set-vault <path>`: makes an existing Vault the default.
struct ConfigSetVault: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "set-vault",
        abstract: "Make <path> the default Vault (writes ~/.config/folio/config.json).",
        discussion: "The folder must already be a Vault; create one with 'folio init <path>'.")

    @Argument(help: ArgumentHelp("An existing Vault folder.", valueName: "path"))
    var path: String

    @Flag(name: .long, help: "Print the result as JSON on stdout (errors as JSON on stderr).")
    var json = false

    func run() throws {
        let environment = CLIEnvironment.current
        let root = environment.resolve(path)
        guard VaultDiscovery.isVault(root) else {
            throw CLIError(.vaultMissing, "No Vault at '\(root.path)': it has no Notebooks/ folder.",
                           hint: "Create one there first with 'folio init \(path)'.")
        }
        var config = try CLIConfig.load(from: environment.configFile)
        config.vault = root.path
        try config.save(to: environment.configFile)
        try Output(json: json).emit(Result(vault: root.path, configFile: environment.configFile.path)) {
            "Default Vault: \(root.path)"
        }
    }

    struct Result: Encodable {
        let vault: String
        let configFile: String
    }
}

extension VaultSource: CustomStringConvertible {
    public var description: String {
        switch self {
        case .flag: "--vault"
        case .environment: "FOLIO_VAULT"
        case .config: "config file"
        case .default: "default: iCloud Drive/Folio"
        }
    }
}
