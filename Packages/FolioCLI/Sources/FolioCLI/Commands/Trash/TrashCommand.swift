import ArgumentParser

/// `folio trash …`
struct TrashCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "trash",
        abstract: "List, restore and empty the Trash.",
        subcommands: [
            TrashList.self,
            TrashRestore.self,
            TrashEmpty.self,
        ]
    )
}
