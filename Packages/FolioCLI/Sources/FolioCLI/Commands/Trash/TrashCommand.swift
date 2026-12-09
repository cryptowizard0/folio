import ArgumentParser

/// `folio trash …`
struct TrashCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "trash",
        abstract: "List and restore what's in the Trash.",
        subcommands: [
            TrashList.self,
            TrashRestore.self,
        ]
    )
}
