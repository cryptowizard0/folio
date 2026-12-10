import ArgumentParser
import FolioCore

/// `folio notebook create <name>`: a new top-level Notebook. Illegal characters (including `/`: Notebooks don't
/// nest) become `-`; a name that's taken gets a number suffix. Prints the name it got.
struct NotebookCreate: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "create",
        abstract: "Create a top-level Notebook (illegal characters become '-', a taken name gets a number suffix).")

    @OptionGroup var global: GlobalOptions

    @Argument(help: ArgumentHelp("The Notebook's name.", valueName: "name"))
    var name: String

    func validate() throws {
        try NotebookName.validate(name)
    }

    func run() throws {
        let session = try global.openVault()
        let notebook = NotebookPayload(try session.vault.createNotebook(named: name))
        try global.output.emit(Result(notebook: notebook)) { "Created Notebook \(notebook.name)" }
    }

    struct Result: Encodable {
        let notebook: NotebookPayload
    }
}

/// Rules the CLI adds on top of FolioCore's for a Notebook name given on the command line.
enum NotebookName {
    /// An empty (or all-blank) name is a mistake on the command line, not a request for the default name that
    /// FolioCore gives the app's "new Notebook" command.
    static func validate(_ name: String) throws {
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw ValidationError("The Notebook name is empty.")
        }
    }

    /// Checks that `name` names one of the Vault's Notebooks (Inbox: `protected`), as listed by `folio notebook
    /// list`, for commands that look inside the Notebook before FolioCore's own check (`notebook delete` reconciles
    /// its folder and supports `--dry-run`).
    static func requireExisting(_ name: String, in vault: Vault) throws {
        guard name != Notebook.inboxName else { throw VaultError.inboxIsProtected }
        guard try vault.notebooks().contains(where: { $0.name == name }) else { throw VaultError.notebookNotFound(name) }
    }
}
