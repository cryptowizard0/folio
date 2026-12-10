import Foundation

/// Where the Vault a command works on came from.
public enum VaultSource: String, Encodable, Sendable {
    /// `--vault <path>`
    case flag
    /// `FOLIO_VAULT`
    case environment
    /// `vault` in `~/.config/folio/config.json`
    case config
    /// iCloud Drive/Folio
    case `default`
}

public struct VaultLocation: Sendable {
    public let url: URL
    public let source: VaultSource
}

/// The Vault discovery chain (spec #16): `--vault` → `FOLIO_VAULT` → the config file → iCloud Drive/Folio.
/// The first one that is set decides; an explicit choice that isn't a Vault (no `Notebooks/`) is an error, never
/// a reason to fall through or to create anything. The default location is only taken if it is a Vault.
/// Only `folio init` creates a Vault.
public struct VaultDiscovery: Sendable {
    public let environment: CLIEnvironment

    public init(environment: CLIEnvironment) {
        self.environment = environment
    }

    /// The Vault to use; throws `vault_missing` if the chosen folder isn't a Vault or none was chosen.
    public func locate(flag: String?) throws -> VaultLocation {
        let candidate = try choose(flag: flag)
        guard Self.isVault(candidate.url) else {
            let message: String
            switch candidate.source {
            case .flag: message = "No Vault at '\(candidate.url.path)' (from --vault): it has no Notebooks/ folder."
            case .environment: message = "No Vault at '\(candidate.url.path)' (from FOLIO_VAULT): it has no Notebooks/ folder."
            case .config: message = "No Vault at '\(candidate.url.path)' (from \(environment.configFile.path)): it has no Notebooks/ folder."
            case .default: message = "No Vault found: none was given, and iCloud Drive/Folio has no Notebooks/ folder."
            }
            throw CLIError(.vaultMissing, message, hint: Self.hint,
                           details: ["path": .string(candidate.url.path), "source": .string(candidate.source.rawValue)])
        }
        return candidate
    }

    /// The first source in the chain that names a folder (the default always does), without checking it.
    public func choose(flag: String?) throws -> VaultLocation {
        if let flag, !flag.isEmpty { return VaultLocation(url: environment.resolve(flag), source: .flag) }
        if let path = environment.value("FOLIO_VAULT") {
            return VaultLocation(url: environment.resolve(path), source: .environment)
        }
        if let path = try CLIConfig.load(from: environment.configFile).vault, !path.isEmpty {
            return VaultLocation(url: environment.resolve(path), source: .config)
        }
        return VaultLocation(url: environment.defaultVault, source: .default)
    }

    /// A Vault is a folder with a `Notebooks/` directory.
    public static func isVault(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.appending(path: "Notebooks").path, isDirectory: &isDirectory)
            && isDirectory.boolValue
    }

    static let hint = "Pass --vault <path>, set FOLIO_VAULT, or run 'folio config set-vault <path>'; "
        + "to create a new Vault run 'folio init <path>'."
}

/// Making a Vault the default (`folio config set-vault`, `folio setup --vault`): only an existing Vault qualifies.
struct DefaultVault {
    let root: URL
    let environment: CLIEnvironment

    /// `root` if it is a Vault; `vault_missing` otherwise. Check before changing anything.
    init(_ root: URL, environment: CLIEnvironment) throws {
        guard VaultDiscovery.isVault(root) else {
            throw CLIError(.vaultMissing, "No Vault at '\(root.path)': it has no Notebooks/ folder.",
                           hint: "Pass an existing Vault, or create one there first with 'folio init <path>'.",
                           details: ["path": .string(root.path)])
        }
        self.root = root
        self.environment = environment
    }

    /// Writes it to the config file as the default Vault, keeping the file's other fields.
    func save() throws {
        var config = try CLIConfig.load(from: environment.configFile)
        config.vault = root.path
        try config.save(to: environment.configFile)
    }
}

/// `~/.config/folio/config.json`. Unknown keys (written by a newer folio or by `folio setup`) are kept.
public struct CLIConfig {
    /// The default Vault path.
    public var vault: String? {
        get { fields["vault"] as? String }
        set { fields["vault"] = newValue }
    }

    private var fields: [String: Any]

    public init() {
        fields = [:]
    }

    /// The config at `url`; empty if there's no file. A file that isn't a JSON object is an `io_error`.
    public static func load(from url: URL) throws -> CLIConfig {
        guard FileManager.default.fileExists(atPath: url.path) else { return CLIConfig() }
        let data: Data
        do { data = try Data(contentsOf: url) } catch { throw CLIError(error) ?? CLIError(.ioError, "\(error)") }
        guard let fields = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw CLIError(.ioError, "The config file '\(url.path)' isn't a JSON object.",
                           hint: "Fix or delete it, then run 'folio config set-vault <path>'.")
        }
        var config = CLIConfig()
        config.fields = fields
        return config
    }

    /// Writes the config atomically (creating `~/.config/folio/`).
    public func save(to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try JSONSerialization.data(withJSONObject: fields, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try (data + Data("\n".utf8)).write(to: url, options: .atomic)
    }
}
