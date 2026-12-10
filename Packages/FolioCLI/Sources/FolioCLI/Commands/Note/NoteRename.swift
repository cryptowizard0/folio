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

    /// `<id> <new-title>`, or just `<new-title>` with `--title`: which is which is sorted out by `target`.
    @Argument(help: ArgumentHelp("The NoteID (Notebooks/<Notebook>/<Title>.md). Leave out with --title.", valueName: "id"))
    var idOrNewTitle: String?

    @Argument(help: ArgumentHelp("The new Title.", valueName: "new-title"))
    var newTitleAfterID: String?

    @OptionGroup var lookup: NoteTitleLookupOptions

    /// `<id> <new-title>`, or `<new-title>` alone after `--title`.
    private var target: (id: String?, newTitle: String?) {
        if let newTitleAfterID { return (idOrNewTitle, newTitleAfterID) }
        return lookup.title != nil ? (nil, idOrNewTitle) : (idOrNewTitle, nil)
    }

    func validate() throws {
        guard target.newTitle != nil else { throw ValidationError("Give the new Title: folio note rename <id> <new-title>.") }
        try lookup.validate(id: target.id, given: "<id>")
    }

    func run() throws {
        let session = try global.openVault()
        let id = try lookup.locate(id: target.id, in: session)
        let renamed = try session.vault.rename(id, to: target.newTitle ?? "")
        try global.output.emit(MovedNotePayload(note: NotePayload(renamed), previousID: id)) {
            "Renamed \(id.path) → \(renamed.id.path)"
        }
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
