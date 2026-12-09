import ArgumentParser
import Foundation

/// Options every command that touches a Vault takes: `@OptionGroup var global: GlobalOptions`.
public struct GlobalOptions: ParsableArguments {
    @Option(name: .long, help: ArgumentHelp(
        "The Vault folder. Default: FOLIO_VAULT, then the config file, then iCloud Drive/Folio.", valueName: "path"))
    public var vault: String?

    @Flag(name: .long, help: "Print the result as JSON on stdout (errors as JSON on stderr).")
    public var json = false

    public init() {}

    public var output: Output { Output(json: json) }

    /// Finds the Vault (discovery chain) and opens it with the CLI's own index. Never creates anything in it.
    public func openVault() throws -> VaultSession {
        try VaultSession.open(vaultFlag: vault, output: output)
    }
}

/// `--no-sync`, for the global queries that reconcile the CLI index with the disk first by default.
public struct SyncOptions: ParsableArguments {
    @Flag(name: .customLong("no-sync"), help: "Skip reconciling the index with the disk first (faster; may be stale).")
    public var noSync = false

    public init() {}
}
