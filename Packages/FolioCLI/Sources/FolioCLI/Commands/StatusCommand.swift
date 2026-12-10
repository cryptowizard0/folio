import ArgumentParser
import FolioCore

/// `folio status`: the whole Vault at a glance, for an Agent to build its context cheaply. A global query: syncs
/// first unless `--no-sync`. With `--no-sync` the counts come from the index as it was, and nothing walks the Vault to
/// check for changes, so `pendingChanges` is unknown (`null`).
struct StatusCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "status",
        abstract: "Show the Vault: Notebooks and their Note counts, Books, Trash, iCloud and index state.")

    @OptionGroup var global: GlobalOptions
    @OptionGroup var sync: SyncOptions

    func run() throws {
        let session = try global.openVault()
        let vault = session.vault
        try session.sync(unless: sync)
        let notebooks = try vault.notebooks().map { notebook in
            NotebookStatus(name: notebook.name, isInbox: notebook.isInbox, notes: try vault.notes(in: .notebook(notebook.name)).count)
        }
        let iCloud = ICloudProbe(root: session.location.url, environment: session.environment).counts()
        let result = Result(
            vault: .init(path: session.location.url.path, source: session.location.source),
            notebooks: notebooks,
            notes: try vault.notes(in: .allNotes).count,
            books: try vault.books().count,
            trash: try vault.trashItems().count,
            iCloud: iCloud,
            index: .init(path: session.indexURL.path, synced: !sync.noSync, pendingChanges: sync.noSync ? nil : 0))
        try global.output.emit(result) {
            var lines = ["Vault: \(result.vault.path) (from \(result.vault.source.description))", ""]
            lines += notebooks.map { "  \($0.name)  \($0.notes)" }
            lines += [
                "",
                "Notes: \(result.notes)   Books: \(result.books)   Trash: \(result.trash)",
                "iCloud: \(iCloud.notDownloaded) not downloaded, \(iCloud.unresolvedConflicts) unresolved conflicts",
                "Index: \(result.index.path)" + (sync.noSync ? " (not synced; pending changes unknown)" : ""),
            ]
            return lines.joined(separator: "\n")
        }
    }

    struct NotebookStatus: Encodable {
        let name: String
        let isInbox: Bool
        /// Its Notes, sub-folders included.
        let notes: Int
    }

    struct Result: Encodable {
        let vault: VaultInfo
        let notebooks: [NotebookStatus]
        /// Every Note (All notes), including any outside a Notebook.
        let notes: Int
        let books: Int
        let trash: Int
        let iCloud: ICloudProbe.Counts
        let index: IndexInfo

        struct VaultInfo: Encodable {
            let path: String
            let source: VaultSource
        }

        struct IndexInfo: Encodable {
            /// The CLI's own index cache.
            let path: String
            /// Whether this run reconciled it with the disk first.
            let synced: Bool
            /// Notes that changed on disk since the index last saw them: 0 after a sync, `null` (unknown) with
            /// `--no-sync`, which doesn't walk the Vault to find out.
            let pendingChanges: Int?

            private enum CodingKeys: String, CodingKey { case path, synced, pendingChanges }

            func encode(to encoder: any Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(path, forKey: .path)
                try c.encode(synced, forKey: .synced)
                try c.encode(pendingChanges, forKey: .pendingChanges) // explicit null
            }
        }
    }
}
