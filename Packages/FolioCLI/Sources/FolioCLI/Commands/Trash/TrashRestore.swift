import ArgumentParser
import FolioCore

/// `folio trash restore <trashId>`: puts a deleted Note, Notebook or Book back where it was. A Note whose Notebook
/// is gone re-creates it; a name that's taken meanwhile gets a number suffix. Prints where it went.
struct TrashRestore: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "restore",
        abstract: "Put a deleted Note, Notebook or Book back where it was (a taken name gets a number suffix).")

    @OptionGroup var global: GlobalOptions

    @Argument(help: ArgumentHelp("The Trash item's id (from 'folio trash list').", valueName: "trashId"))
    var trashID: String

    func run() throws {
        let session = try global.openVault()
        guard let item = try session.vault.trashItems().first(where: { $0.id == trashID }) else {
            throw VaultError.trashItemNotFound(trashID)
        }
        let destination = try session.vault.restore(item.id)
        try global.output.emit(Result(item: TrashItemPayload(item), restoredTo: destination)) {
            "Restored \(item.kind.rawValue) \(item.name) to \(destination)"
        }
    }

    struct Result: Encodable {
        /// The Trash item as it was listed.
        let item: TrashItemPayload
        /// The Vault-relative path it went back to: a Note's new NoteID, a Notebook's folder, a Book's file.
        let restoredTo: String
    }
}
