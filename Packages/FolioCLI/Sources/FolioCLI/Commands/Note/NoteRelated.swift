import ArgumentParser
import Foundation
import FolioCore

/// `folio note related`: the Notes most similar to one Note, from the CLI index's term index (a global query:
/// syncs first unless `--no-sync`). Computed locally; no model, no network.
struct NoteRelated: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "related",
        abstract: "Find Notes similar to a Note (computed locally; works for Chinese).",
        discussion: """
            Ranks other Notes by the words they share with this one (word frequencies, BM25), best first. Each has \
            a score (higher is more similar; only comparable within one run) and snippets: its lines sharing the \
            most words. Never lists the Note itself or Notes in the Trash.
            """)

    @OptionGroup var global: GlobalOptions
    @OptionGroup var address: NoteAddressOptions

    @Option(help: "At most this many Notes.")
    var limit = 10

    func validate() throws {
        if limit < 1 { throw ValidationError("--limit must be 1 or more.") }
    }

    func run() throws {
        let session = try global.openVault()
        // Sync once, before a Title-only lookup (which would otherwise sync itself).
        try session.sync(unless: address.lookup.sync)
        let id = try session.vault.locate(address.id.map { .id(NoteID(path: $0)) }
            ?? .title(address.lookup.title ?? "", notebook: address.lookup.notebook))
        let related = try session.vault.relatedNotes(to: id, limit: limit).map(Candidate.init)
        try global.output.emit(Result(note: NotePayload.Reference(id), notes: related)) {
            related.map { candidate in
                ([String(format: "%.3f  %@", candidate.score, candidate.id)] + candidate.snippets.map { "    \($0)" })
                    .joined(separator: "\n")
            }.joined(separator: "\n")
        }
    }

    struct Result: Encodable {
        /// The Note the others are related to.
        let note: NotePayload.Reference
        /// Best first.
        let notes: [Candidate]
    }

    /// `{id, title, notebook, score, snippets}`.
    struct Candidate: Encodable {
        let id: String
        let title: String
        let notebook: String?
        let score: Double
        let snippets: [String]

        init(_ related: RelatedNote) {
            id = related.note.id.path
            title = related.note.title
            notebook = related.note.notebook
            score = (related.score * 1000).rounded() / 1000
            snippets = related.snippets
        }

        private enum CodingKeys: String, CodingKey { case id, title, notebook, score, snippets }

        func encode(to encoder: any Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(id, forKey: .id)
            try c.encode(title, forKey: .title)
            try c.encode(notebook, forKey: .notebook) // explicit null
            try c.encode(score, forKey: .score)
            try c.encode(snippets, forKey: .snippets)
        }
    }
}
