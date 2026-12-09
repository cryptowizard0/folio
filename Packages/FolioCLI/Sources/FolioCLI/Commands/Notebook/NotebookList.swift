import ArgumentParser

/// `folio notebook list`: every Notebook, Inbox first, the rest in pinyin order. Read from the folders on disk.
struct NotebookList: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "list",
        abstract: "List the Notebooks: Inbox first, the rest by name (pinyin order).")

    @OptionGroup var global: GlobalOptions

    func run() throws {
        let session = try global.openVault()
        let notebooks = try session.vault.notebooks().map(NotebookPayload.init)
        try global.output.emit(Result(notebooks: notebooks)) {
            notebooks.map(\.name).joined(separator: "\n")
        }
    }

    struct Result: Encodable {
        let notebooks: [NotebookPayload]
    }
}
