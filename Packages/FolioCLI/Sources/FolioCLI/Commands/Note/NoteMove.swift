import ArgumentParser
import FolioCore

/// `folio note move <id> --to <notebook>`: moves a Note into the top level of another Notebook. A point command:
/// no sync unless addressed by Title alone.
struct NoteMove: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "move",
        abstract: "Move a Note to another Notebook.",
        discussion: """
            A Title already in the target Notebook gets a number suffix (' 2'). The Note keeps its modification time \
            and its Pinned state, and relative links in its body (Attachments) are rewritten to still work from the \
            new folder. --dry-run prints where it would go without moving anything.
            """)

    @OptionGroup var global: GlobalOptions
    @OptionGroup var address: NoteAddressOptions

    @Option(help: ArgumentHelp("The Notebook to move it to.", valueName: "notebook"))
    var to: String

    @Flag(name: .customLong("dry-run"), help: "Show where the Note would go without moving it.")
    var dryRun = false

    func run() throws {
        let session = try global.openVault()
        let id = try address.locate(in: session)
        let moved = try session.vault.move(id, to: to, dryRun: dryRun)
        try global.output.emit(MovedNotePayload(note: NotePayload(moved), previousID: id, dryRun: dryRun)) {
            dryRun ? "Dry run: would move \(id.path) → \(moved.id.path)" : "Moved \(id.path) → \(moved.id.path)"
        }
    }
}
