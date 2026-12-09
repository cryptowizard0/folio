import ArgumentParser
import FolioCore

/// `folio note create`: a new Note with its Title and body in one step (a point command: no sync).
struct NoteCreate: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "create",
        abstract: "Create a Note with a Title and body in one step.",
        discussion: """
            The Title follows Folio's rules: characters a file name can't hold become '-', and a Title already in \
            the Notebook gets a number suffix (' 2'). Without --title the Note is an Untitled note. The body must not \
            start with YAML front matter. Prints the new Note's id, Title and revision.
            """)

    @OptionGroup var global: GlobalOptions

    @Option(help: ArgumentHelp("The Notebook to create it in. Default: Inbox (\(Notebook.inboxName)).", valueName: "name"))
    var notebook: String?

    @Option(parsing: .unconditional, help: ArgumentHelp("The Note's Title. Default: an Untitled note named after the time.", valueName: "title"))
    var title: String?

    @OptionGroup var body: NoteBodyOptions

    func run() throws {
        let session = try global.openVault()
        let scope: NoteScope = notebook.map { .notebook($0) } ?? .allNotes
        let created = try session.vault.createNote(in: scope, title: title ?? "", body: body.text() ?? "")
        try global.output.emit(NoteRevisionPayload(created)) {
            "Created \(created.note.id.path)\nrevision \(created.revision)"
        }
    }
}
