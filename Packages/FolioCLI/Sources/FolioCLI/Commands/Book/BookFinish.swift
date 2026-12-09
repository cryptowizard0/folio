import ArgumentParser
import FolioCore
import FolioReader

/// `folio book finish <bookId> [--undo]`: marks the Book Finished (it leaves Currently reading) or clears the mark.
/// The last read time and the Reading position are left as they are. A point command: only the Bookshelf is
/// brought up to date first, so a Book that synced in from another device is found.
struct BookFinish: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "finish",
        abstract: "Mark a Book Finished (--undo clears the mark). The last read time isn't changed.")

    @OptionGroup var global: GlobalOptions

    @Argument(help: ArgumentHelp("The Book's id (from 'folio book list').", valueName: "bookId"))
    var bookID: String

    @Flag(help: "Clear the Finished mark instead.")
    var undo = false

    func run() throws {
        let session = try global.openVault()
        try session.syncBooks()
        let book = BookPayload(try session.vault.setFinished(!undo, for: BookID(rawValue: bookID)))
        try global.output.emit(Result(book: book)) {
            "\(undo ? "Marked not Finished" : "Marked Finished"): \(book.title) (\(book.id))"
        }
    }

    struct Result: Encodable {
        let book: BookPayload
    }
}
