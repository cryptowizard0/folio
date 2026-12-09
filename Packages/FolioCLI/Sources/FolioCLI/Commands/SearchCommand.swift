import ArgumentParser
import FolioCore

/// `folio search <query>`: full-text search of the CLI index (a global query: syncs first unless `--no-sync`).
struct SearchCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "search",
        abstract: "Search Notes (Title and body) and Books (title and author).",
        discussion: "Chinese and 1–2 character queries work. Each Note hit has a snippet around the match.")

    @OptionGroup var global: GlobalOptions
    @OptionGroup var sync: SyncOptions

    @Argument(help: "What to look for.")
    var query: String

    @Option(help: "What to search: all, note or book.")
    var type: Kind = .all

    @Option(help: ArgumentHelp("Only Notes in this Notebook (no Books).", valueName: "name"))
    var notebook: String?

    @Option(help: "At most this many Notes, and this many Books.")
    var limit = 20

    enum Kind: String, ExpressibleByArgument, CaseIterable {
        case all, note, book
    }

    func validate() throws {
        if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { throw ValidationError("The query is empty.") }
        if limit < 1 { throw ValidationError("--limit must be 1 or more.") }
        if notebook != nil && type == .book { throw ValidationError("--notebook only applies to Notes, not to --type book.") }
    }

    func run() throws {
        let session = try global.openVault()
        try session.sync(unless: sync)
        // The index caps each kind at the limit; when filtering by Notebook, filter first and cap after.
        let results = try session.vault.search(query, limit: notebook == nil ? limit : 100_000)
        var notes: [NotePayload] = []
        var books: [BookPayload] = []
        if type != .book {
            notes = results.notes
                .filter { notebook == nil || $0.note.notebook == notebook }
                .prefix(limit)
                .map { NotePayload($0.note, snippet: $0.snippet.text) }
        }
        if type != .note && notebook == nil {
            books = results.books.prefix(limit).map { BookPayload($0.book) }
        }
        try global.output.emit(Result(query: results.query, notes: notes, books: books)) {
            (notes.map { "\($0.id)  \($0.snippet)" } + books.map { "\($0.path)  \($0.title)\($0.author.map { " — \($0)" } ?? "")" })
                .joined(separator: "\n")
        }
    }

    struct Result: Encodable {
        let query: String
        /// Note hits; `snippet` is the text around the match.
        let notes: [NotePayload]
        let books: [BookPayload]
    }
}
