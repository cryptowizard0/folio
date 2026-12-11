import ArgumentParser

/// `folio note …`
struct NoteCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "note",
        abstract: "List, read and edit Notes.",
        subcommands: [
            NoteList.self,
            NoteGet.self,
            NoteMget.self,
            NoteRelated.self,
            NoteCreate.self,
            NoteEditCommand.self,
            NoteRename.self,
            NoteMove.self,
            NotePin.self,
            NoteUnpin.self,
            NoteDelete.self,
        ]
    )
}
