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

    @OptionGroup public var lookup: NoteTitleLookupOptions

    public init() {}

    public func validate() throws {
        try lookup.validate(id: id, given: "<id>")
    }

    /// Finds the Note, syncing first only for a Title-only address (unless `--no-sync`).
    /// - Parameter synced: The command has already synced (a global query does), so the lookup needn't again.
    public func locate(in session: VaultSession, synced: Bool = false) throws -> NoteID {
        try lookup.locate(id: id, in: session, synced: synced)
    }
}

/// `--title`, `--notebook` and `--no-sync`: finding a Note by its Title instead of its id. `NoteAddressOptions`
/// pairs them with an `<id>` argument; commands whose positional arguments aren't just the Note's id
/// (`note rename <id> <new-title>`, `attachment add <file> --note <id>`) take the id their own way and pass it in.
public struct NoteTitleLookupOptions: ParsableArguments {
    @Option(help: ArgumentHelp("Find the Note by its Title (case-insensitive) instead of its id. Alone it searches the whole Vault.", valueName: "title"))
    public var title: String?

    @Option(help: ArgumentHelp("With --title: look only in this Notebook (read straight from disk).", valueName: "name"))
    public var notebook: String?

    @OptionGroup public var sync: SyncOptions

    public init() {}

    /// Checks that exactly one way of naming the Note was used: `id` (as the command takes it, e.g. "<id>" or
    /// "--note <id>"), or `--title` (with or without `--notebook`).
    public func validate(id: String?, given: String) throws {
        if id == nil && title == nil {
            throw ValidationError("Name the Note: \(given), or --title (with --notebook to look in one Notebook).")
        }
        if id != nil && (title != nil || notebook != nil) {
            throw ValidationError("Give either \(given) or --title / --notebook, not both.")
        }
    }

    /// The Note named by `id`, or else by these options. Only a Title-only lookup needs the index, so only it
    /// syncs first (unless `--no-sync`, or the command has `synced` already).
    public func locate(id: String?, in session: VaultSession, synced: Bool = false) throws -> NoteID {
        if let id { return try session.vault.locate(.id(NoteID(path: id))) }
        if notebook == nil, !synced { try session.sync(unless: sync) }
        return try session.vault.locate(.title(title ?? "", notebook: notebook))
    }
}
