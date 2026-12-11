import ArgumentParser
import FolioCore
import Foundation

/// `folio note list`: a global query (syncs first unless `--no-sync`), served from the CLI index.
struct NoteList: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "list",
        abstract: "List Notes: Pinned first, then by modification time (or Title).",
        discussion: """
            Lists All notes, or one Notebook's Notes (sub-folders included) with --notebook.

            --modified-since and --modified-before take a relative duration (12h, 7d, 2w: that long before now) or a \
            date YYYY-MM-DD (midnight, local time zone). The range includes --modified-since and excludes \
            --modified-before: e.g. --modified-since 2026-11-01 --modified-before 2026-12-01 is November.
            """)

    @OptionGroup var global: GlobalOptions
    @OptionGroup var sync: SyncOptions

    @Option(help: ArgumentHelp("Only this Notebook's Notes.", valueName: "name"))
    var notebook: String?

    @Option(name: .customLong("tag"), help: ArgumentHelp(
        "Only Notes whose front matter has this tag (repeatable: every tag must match; case-insensitive).", valueName: "tag"))
    var tags: [String] = []

    @Flag(help: "Only Pinned Notes.")
    var pinned = false

    @Option(name: .customLong("modified-since"), help: ArgumentHelp(
        "Only Notes modified at or after this time: 12h, 7d, 2w (before now) or YYYY-MM-DD (local midnight).",
        valueName: "time"))
    var modifiedSince: String?

    @Option(name: .customLong("modified-before"), help: ArgumentHelp(
        "Only Notes modified before this time: 12h, 7d, 2w (before now) or YYYY-MM-DD (local midnight).",
        valueName: "time"))
    var modifiedBefore: String?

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
        let range = try modifiedRange(clock: CLIEnvironment.current.clock)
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
        var notes = try session.vault.notes(in: scope, sortedBy: sort, taggedWith: Set(tags), modified: range)
        if pinned { notes = notes.filter(\.isPinned) }
        let page = notes.dropFirst(offset).prefix(limit ?? Int.max).map { NotePayload($0) }
        try global.output.emit(Result(total: notes.count, offset: offset, notes: Array(page))) {
            page.map(HumanFormat.noteLine).joined(separator: "\n")
        }
    }

    /// The range --modified-since / --modified-before give; `invalid_arguments` if either is malformed or the range
    /// is empty.
    private func modifiedRange(clock: VaultClock) throws -> ModifiedRange {
        let example = "e.g. --modified-since 7d, --modified-since 12h --modified-before 2h, "
            + "--modified-since 2026-11-01 --modified-before 2026-12-01"
        func bound(_ text: String?, _ option: String) throws -> Date? {
            guard let text else { return nil }
            guard let date = ModifiedRange.bound(text, clock: clock) else {
                throw CLIError.invalidArguments(
                    "\(option) '\(text)' is neither a duration (12h, 7d, 2w) nor a date (YYYY-MM-DD).", hint: example)
            }
            return date
        }
        let range = ModifiedRange(
            since: try bound(modifiedSince, "--modified-since"), before: try bound(modifiedBefore, "--modified-before"))
        if range.isEmpty {
            throw CLIError.invalidArguments("--modified-since must be earlier than --modified-before.", hint: example)
        }
        return range
    }

    struct Result: Encodable {
        /// How many Notes matched, before --offset / --limit.
        let total: Int
        let offset: Int
        let notes: [NotePayload]
    }
}

extension NoteOrder: @retroactive ExpressibleByArgument {}
