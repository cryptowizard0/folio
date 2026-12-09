import ArgumentParser

/// `folio book …`
struct BookCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "book",
        abstract: "List Books and their Reading positions.",
        subcommands: [
            BookList.self,
            BookInfo.self,
            BookImportCommand.self,
            BookFinish.self,
        ]
    )
}
