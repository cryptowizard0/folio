import ArgumentParser
import FolioCore

/// `folio note delete`: moves a Note to the Trash (restorable for 30 days with `folio trash restore`). Its
/// Attachments stay where they are. A point command: no sync unless addressed by Title alone.
struct NoteDelete: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "delete",
        abstract: "Move a Note to the Trash.",
        discussion: """
            Nothing is deleted for good: the Note can be restored for 30 days with 'folio trash restore <id>'. \
            Attachments it shows stay in Attachments/. --dry-run names the Note without moving it.
            """)

    @OptionGroup var global: GlobalOptions
    @OptionGroup var address: NoteAddressOptions

    @Flag(name: .customLong("dry-run"), help: "Show which Note would go to the Trash without moving it.")
    var dryRun = false

    func run() throws {
        let session = try global.openVault()
        let id = try address.locate(in: session)
        let note = NotePayload.Reference(id)
        guard !dryRun else {
            try global.output.emit(Result(dryRun: true, note: note, trashItem: nil)) {
                "Dry run: would move \(id.path) to the Trash"
            }
            return
        }
        let item = try session.vault.delete(id)
        try global.output.emit(Result(dryRun: false, note: note, trashItem: TrashItemPayload(item))) {
            "Moved \(id.path) to the Trash as '\(item.id)'\nUndo with: folio trash restore '\(item.id)'"
        }
    }

    /// `{dryRun, note: {id, title, notebook}, trashItem}` (`trashItem` is `null` in a dry run).
    struct Result: Encodable {
        let dryRun: Bool
        let note: NotePayload.Reference
        let trashItem: TrashItemPayload?

        private enum CodingKeys: String, CodingKey { case dryRun, note, trashItem }

        func encode(to encoder: any Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(dryRun, forKey: .dryRun)
            try c.encode(note, forKey: .note)
            try c.encode(trashItem, forKey: .trashItem) // explicit null
        }
    }
}
