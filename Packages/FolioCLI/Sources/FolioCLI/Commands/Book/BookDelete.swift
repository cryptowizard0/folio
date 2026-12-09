import ArgumentParser
import FolioCore
import FolioReader

/// `folio book delete <bookId>`: moves the Book's file to the Trash. Its state file in `.folio/books/` stays, so a
/// restore (or importing the same file again) gets the Reading position back. `--dry-run` shows the Book that would
/// go and changes nothing.
struct BookDelete: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "delete",
        abstract: "Move a Book to the Trash (its Reading position is kept for a restore).")

    @OptionGroup var global: GlobalOptions

    @Argument(help: ArgumentHelp("The Book's id (from 'folio book list').", valueName: "bookId"))
    var bookID: String

    @Flag(name: .customLong("dry-run"), help: "Only show what would be moved to the Trash; change nothing.")
    var dryRun = false

    func run() throws {
        let session = try global.openVault()
        try session.syncBooks()
        let id = BookID(rawValue: bookID)
        let book = BookPayload(try session.vault.book(id))
        let trashItem = dryRun ? nil : try session.vault.deleteBook(id)

        try global.output.emit(Result(dryRun: dryRun, book: book, trashItem: trashItem.map(TrashItemPayload.init))) {
            dryRun
                ? "Would move \(book.title) (\(book.path)) to the Trash"
                : "Moved \(book.title) (\(book.path)) to the Trash (\(trashItem!.id))"
        }
    }

    struct Result: Encodable {
        let dryRun: Bool
        let book: BookPayload
        /// The Trash item it became (what `folio trash restore` takes); `null` with `--dry-run`.
        let trashItem: TrashItemPayload?

        private enum CodingKeys: String, CodingKey { case dryRun, book, trashItem }

        func encode(to encoder: any Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(dryRun, forKey: .dryRun)
            try c.encode(book, forKey: .book)
            try c.encode(trashItem, forKey: .trashItem) // explicit null
        }
    }
}
