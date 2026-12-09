import ArgumentParser

/// `folio notebook …`
struct NotebookCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "notebook",
        abstract: "List and manage Notebooks.",
        subcommands: [
            NotebookList.self,
            NotebookCreate.self,
            NotebookRename.self,
            NotebookDelete.self,
        ]
    )
}
