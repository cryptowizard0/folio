import ArgumentParser
import FolioCore

/// How a command names one Note (spec #16 addressing), shared by `note get` and the write commands:
///
/// - `<id>`: the NoteID (Vault-relative path). Exact; checked on disk; no sync.
/// - `--notebook <name> --title <title>`: looked up in that Notebook's folder on disk; no sync.
/// - `--title <title>` alone: looked up in the index across the Vault, so it syncs first unless `--no-sync`.
///
/// Several Notes with the Title fail with `ambiguous` (exit 5) and list every candidate; nothing is guessed.
///
///     @OptionGroup var address: NoteAddressOptions
///     let id = try address.locate(in: session)
public struct NoteAddressOptions: ParsableArguments {
    @Argument(help: ArgumentHelp("The NoteID: the Note's path in the Vault (Notebooks/<Notebook>/<Title>.md).", valueName: "id"))
    public var id: String?

    @Option(help: ArgumentHelp("The Note's Title (case-insensitive). Alone it searches the whole Vault.", valueName: "title"))
    public var title: String?

    @Option(help: ArgumentHelp("With --title: look only in this Notebook (read straight from disk).", valueName: "name"))
    public var notebook: String?

    @Flag(name: .customLong("no-sync"), help: "With --title alone: skip reconciling the index first (faster; may be stale).")
    public var noSync = false

    public init() {}

    public func validate() throws {
        if id == nil && title == nil {
            throw ValidationError("Name the Note: give its <id>, or --title (with --notebook to look in one Notebook).")
        }
        if id != nil && (title != nil || notebook != nil) {
            throw ValidationError("Give either the Note's <id> or --title / --notebook, not both.")
        }
    }

    /// The address, as `Vault.locate` takes it.
    public var address: NoteAddress {
        if let id { return .id(NoteID(path: id)) }
        return .title(title ?? "", notebook: notebook)
    }

    /// Whether finding the Note needs the index, i.e. a sync first: `--title` without `--notebook`.
    public var needsSync: Bool { id == nil && notebook == nil }

    /// Finds the Note, syncing first only for a Title-only address (unless `--no-sync`).
    public func locate(in session: VaultSession) throws -> NoteID {
        if needsSync && !noSync { try session.sync() }
        return try session.vault.locate(address)
    }
}
