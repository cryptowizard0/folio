import ArgumentParser
import FolioCore

/// `folio note list`: a global query (syncs first unless `--no-sync`), served from the CLI index.
struct NoteList: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "list",
        abstract: "List Notes: Pinned first, then by modification time (or Title).",
        discussion: "Lists All notes, or one Notebook's Notes (sub-folders included) with --notebook.")

    @OptionGroup var global: GlobalOptions
    @OptionGroup var sync: SyncOptions

    @Option(help: ArgumentHelp("Only this Notebook's Notes.", valueName: "name"))
    var notebook: String?

    @Option(name: .customLong("tag"), help: ArgumentHelp(
        "Only Notes whose front matter has this tag (repeatable: every tag must match; case-insensitive).", valueName: "tag"))
    var tags: [String] = []

    @Flag(help: "Only Pinned Notes.")
    var pinned = false

    @Option(help: "Order within the Pinned and unpinned groups: modified (newest first) or title (pinyin order).")
    var sort: NoteOrder = .modified

    @Option(help: "At most this many Notes.")
    var limit: Int?

    @Option(help: "Skip this many Notes first.")
    var offset = 0

    func validate() throws {
        if let limit, limit < 0 { throw ValidationError("--limit must be 0 or more.") }
        if offset < 0 { throw ValidationError("--offset must be 0 or more.") }
    }

    func run() throws {
        let session = try global.openVault()
        try session.sync(unless: sync)
        let scope: NoteScope
        if let notebook {
            guard try session.vault.notebooks().contains(where: { $0.name == notebook }) else {
                throw VaultError.notebookNotFound(notebook)
            }
            scope = .notebook(notebook)
        } else {
            scope = .allNotes
        }
        var notes = try session.vault.notes(in: scope, sortedBy: sort, taggedWith: Set(tags))
        if pinned { notes = notes.filter(\.isPinned) }
        let page = notes.dropFirst(offset).prefix(limit ?? Int.max).map { NotePayload($0) }
        try global.output.emit(Result(total: notes.count, offset: offset, notes: Array(page))) {
            page.map(HumanFormat.noteLine).joined(separator: "\n")
        }
    }

    struct Result: Encodable {
        /// How many Notes matched, before --offset / --limit.
        let total: Int
        let offset: Int
        let notes: [NotePayload]
    }
}

extension NoteOrder: @retroactive ExpressibleByArgument {}
