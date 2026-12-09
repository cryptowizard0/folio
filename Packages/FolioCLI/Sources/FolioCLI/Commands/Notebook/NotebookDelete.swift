import ArgumentParser
import FolioCore

/// `folio notebook delete <name>`: moves a Notebook and every Note in it to the Trash, as one Trash item (restore
/// brings it all back). Inbox can't be deleted (`protected`). `--dry-run` lists the Notes that would go and changes
/// nothing.
///
/// A point command: it brings the index up to date for this Notebook's folder only (so the list of Notes is what's
/// on disk now), never the whole Vault.
struct NotebookDelete: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "delete",
        abstract: "Move a Notebook and all its Notes to the Trash. Inbox can't be deleted.")

    @OptionGroup var global: GlobalOptions

    @Argument(help: ArgumentHelp("The Notebook's name.", valueName: "name"))
    var name: String

    @Flag(name: .customLong("dry-run"), help: "Only list what would be moved to the Trash; change nothing.")
    var dryRun = false

    func run() throws {
        let session = try global.openVault()
        let vault = session.vault
        guard name != Notebook.inboxName else { throw VaultError.inboxIsProtected }
        guard try vault.notebooks().contains(where: { $0.name == name }) else { throw VaultError.notebookNotFound(name) }

        try vault.reconcile(.paths(["Notebooks/\(name)"]), resolvingICloudConflicts: false)
        let notes = try vault.notes(in: .notebook(name)).map(\.id).sorted { $0.path < $1.path }
        let trashItem = dryRun ? nil : try vault.deleteNotebook(name)

        let result = Result(
            dryRun: dryRun, notebook: name, notes: notes.map(NotePayload.Reference.init),
            trashItem: trashItem.map(TrashItemPayload.init))
        try global.output.emit(result) {
            let count = notes.count == 1 ? "1 Note" : "\(notes.count) Notes"
            let head = dryRun
                ? "Would move Notebook \(name) and its \(count) to the Trash:"
                : "Moved Notebook \(name) and its \(count) to the Trash (\(trashItem!.id)):"
            return ([head] + notes.map { "  \($0.path)" }).joined(separator: "\n")
        }
    }

    struct Result: Encodable {
        let dryRun: Bool
        let notebook: String
        /// The Notes that went (or would go) with it.
        let notes: [NotePayload.Reference]
        /// The Trash item it became (what `folio trash restore` takes); `null` with `--dry-run`.
        let trashItem: TrashItemPayload?

        private enum CodingKeys: String, CodingKey { case dryRun, notebook, notes, trashItem }

        func encode(to encoder: any Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(dryRun, forKey: .dryRun)
            try c.encode(notebook, forKey: .notebook)
            try c.encode(notes, forKey: .notes)
            try c.encode(trashItem, forKey: .trashItem) // explicit null
        }
    }
}
