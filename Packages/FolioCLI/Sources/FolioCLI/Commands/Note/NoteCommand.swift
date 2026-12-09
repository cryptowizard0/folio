import ArgumentParser

/// `folio note …`
struct NoteCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "note",
        abstract: "List, read and edit Notes.",
        subcommands: [
            NoteList.self,
            NoteGet.self,
            NoteCreate.self,
            NoteEdit.self,
            NoteRename.self,
            NoteMove.self,
            NotePin.self,
            NoteUnpin.self,
            NoteDelete.self,
        ]
    )
}
