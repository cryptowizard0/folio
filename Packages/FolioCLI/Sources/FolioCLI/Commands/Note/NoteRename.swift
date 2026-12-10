import ArgumentParser
import FolioCore

/// `folio note rename <id> <new-title>` (or `--notebook … --title … <new-title>`, `--title … <new-title>`):
/// renames the Note's file. A point command: no sync unless addressed by Title alone.
struct NoteRename: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "rename",
        abstract: "Rename a Note: give it a new Title (its file is renamed to match).",
        discussion: """
            The body is not touched: a '# heading' in it keeps its text. Characters a file name can't hold become \
            '-', a Title already in the Notebook gets a number suffix (' 2'), and a Pinned Note stays Pinned. \
            With --title (and --notebook) instead of <id>, give just <new-title>.
            """)

    @OptionGroup var global: GlobalOptions

    @Argument(help: ArgumentHelp("The NoteID (Notebooks/<Notebook>/<Title>.md). Leave out with --title.", valueName: "id"))
    var first: String?

    @Argument(help: ArgumentHelp("The new Title.", valueName: "new-title"))
    var second: String?

    @OptionGroup var lookup: NoteTitleLookupOptions

    /// `<id> <new-title>`, or `<new-title>` alone after `--title`.
    private var target: (id: String?, newTitle: String?) {
        second != nil ? (first, second) : (lookup.title != nil ? (nil, first) : (first, nil))
    }

    func validate() throws {
        guard target.newTitle != nil else { throw ValidationError("Give the new Title: folio note rename <id> <new-title>.") }
        try lookup.address(id: target.id).validate()
    }

    func run() throws {
        let session = try global.openVault()
        let id = try lookup.address(id: target.id).locate(in: session)
        let renamed = try session.vault.rename(id, to: target.newTitle ?? "")
        try global.output.emit(MovedNotePayload(note: NotePayload(renamed), previousID: id)) {
            "Renamed \(id.path) → \(renamed.id.path)"
        }
    }
}

/// `--title`, `--notebook` and `--no-sync` for commands whose positional arguments aren't just the Note's `<id>`
/// (`note rename <id> <new-title>`, `attachment add <file> --note <id>`). `address(id:)` turns them, plus the id
/// the command took its own way, into the usual `NoteAddressOptions`.
struct NoteTitleLookupOptions: ParsableArguments {
    @Option(help: ArgumentHelp("Find the Note by its Title (case-insensitive) instead of its id. Alone it searches the whole Vault.", valueName: "title"))
    var title: String?

    @Option(help: ArgumentHelp("With --title: look only in this Notebook (read straight from disk).", valueName: "name"))
    var notebook: String?

    @Flag(name: .customLong("no-sync"), help: "With --title alone: skip reconciling the index first (faster; may be stale).")
    var noSync = false

    func address(id: String?) -> NoteAddressOptions {
        var options = NoteAddressOptions()
        options.id = id
        options.title = title
        options.notebook = notebook
        options.noSync = noSync
        return options
    }
}

/// A Note that got a new id (rename, move): its fields at the top level plus `previousId`.
struct MovedNotePayload: Encodable {
    let note: NotePayload
    let previousID: NoteID
    var dryRun: Bool?

    private enum CodingKeys: String, CodingKey { case previousId, dryRun }

    func encode(to encoder: any Encoder) throws {
        try note.encode(to: encoder)
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(previousID.path, forKey: .previousId)
        try c.encodeIfPresent(dryRun, forKey: .dryRun)
    }
}
