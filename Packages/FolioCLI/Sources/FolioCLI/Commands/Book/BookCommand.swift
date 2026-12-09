import ArgumentParser

/// `folio book …`
struct BookCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "book",
        abstract: "List, import and manage Books on the Bookshelf.",
        subcommands: [
            BookList.self,
            BookInfo.self,
            BookImportCommand.self,
            BookFinish.self,
            BookDelete.self,
        ]
    )
}
