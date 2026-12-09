import ArgumentParser
import FolioCore

/// `folio notebook rename <old> <new>`: renames a Notebook's folder. Its Notes go with it and their pins follow.
/// Inbox can't be renamed (`protected`). The new name follows the same rules as `notebook create`.
struct NotebookRename: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "rename",
        abstract: "Rename a Notebook; its Notes and their pins go with it. Inbox can't be renamed.")

    @OptionGroup var global: GlobalOptions

    @Argument(help: ArgumentHelp("The Notebook's current name.", valueName: "old"))
    var name: String

    @Argument(help: ArgumentHelp("The new name (illegal characters become '-', a taken name gets a number suffix).",
                                 valueName: "new"))
    var newName: String

    func validate() throws {
        try NotebookName.validate(newName)
    }

    func run() throws {
        let session = try global.openVault()
        try NotebookName.requireExisting(name, in: session.vault)
        let notebook = NotebookPayload(try session.vault.renameNotebook(name, to: newName))
        try global.output.emit(Result(from: name, notebook: notebook)) {
            "Renamed Notebook \(name) to \(notebook.name)"
        }
    }

    struct Result: Encodable {
        /// The name it had.
        let from: String
        let notebook: NotebookPayload
    }
}
