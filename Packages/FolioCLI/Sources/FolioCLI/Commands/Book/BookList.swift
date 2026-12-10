import ArgumentParser
import FolioCore

/// `folio book list`: the Bookshelf (a global query: syncs first unless `--no-sync`).
struct BookList: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "list",
        abstract: "List the Books on the Bookshelf, by title.")

    @OptionGroup var global: GlobalOptions
    @OptionGroup var sync: SyncOptions

    @Flag(help: "Only Currently reading: opened and not Finished, most recently read first.")
    var reading = false

    @Flag(help: "Only Books marked Finished.")
    var finished = false

    func validate() throws {
        if reading && finished { throw ValidationError("Use either --reading or --finished, not both.") }
    }

    func run() throws {
        let session = try global.openVault()
        try session.sync(unless: sync)
        var books = try reading ? session.vault.currentlyReading() : session.vault.books()
        if finished { books = books.filter(\.isFinished) }
        let payloads = books.map(BookPayload.init)
        try global.output.emit(Result(books: payloads)) {
            payloads.map(HumanFormat.bookLine).joined(separator: "\n")
        }
    }

    struct Result: Encodable {
        let books: [BookPayload]
    }
}
