import ArgumentParser
import FolioCore
import FolioReader

/// `folio book info <bookId>`: one Book's metadata and reading state. A point command: it brings only the
/// Bookshelf up to date (no Note is looked at) and reads the Book's state file from disk.
struct BookInfo: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "info",
        abstract: "Show a Book: metadata, Finished, last read time and Reading position.",
        discussion: """
            position: a PDF's {page} is the 0-based page index; an EPUB's {spine, progression} is the 0-based \
            chapter (spine item) and how far through it (0–1). description gives them 1-based, for people.
            """)

    @OptionGroup var global: GlobalOptions

    @Argument(help: ArgumentHelp("The Book's id (from 'folio book list').", valueName: "bookId"))
    var bookID: String

    func run() throws {
        let session = try global.openVault()
        try session.syncBooks()
        let id = BookID(rawValue: bookID)
        let book = try session.vault.book(id)
        let state = try session.vault.bookState(of: id)
        let result = Result(
            book: BookPayload(book),
            currentlyReading: state.lastRead != nil && !state.finished,
            position: state.position.map(ReadingPositionPayload.init))
        try global.output.emit(result) {
            """
            \(book.title)\(book.author.map { " — \($0)" } ?? "")
            id:        \(book.id.rawValue)
            file:      \(book.path) (\(book.format.rawValue))
            position:  \(result.position?.description ?? "not opened")
            last read: \(book.lastRead.map(HumanFormat.date) ?? "never")
            finished:  \(state.finished ? "yes" : "no")
            """
        }
    }

    struct Result: Encodable {
        let book: BookPayload
        /// Opened and not Finished.
        let currentlyReading: Bool
        let position: ReadingPositionPayload?

        private enum CodingKeys: String, CodingKey { case currentlyReading, position }

        /// The Book's fields at the top level, plus `currentlyReading` and `position` (`null` if never opened).
        func encode(to encoder: any Encoder) throws {
            try book.encode(to: encoder)
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(currentlyReading, forKey: .currentlyReading)
            try c.encode(position, forKey: .position)
        }
    }
}
