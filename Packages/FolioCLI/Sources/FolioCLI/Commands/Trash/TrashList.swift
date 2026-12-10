import ArgumentParser

/// `folio trash list`: the Trash, most recently deleted first (from `.Trash/manifest.json`). A global query, so it
/// syncs the index first like the others unless `--no-sync`.
struct TrashList: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "list",
        abstract: "List the Trash: deleted Notes, Notebooks and Books, most recent first.")

    @OptionGroup var global: GlobalOptions
    @OptionGroup var sync: SyncOptions

    func run() throws {
        let session = try global.openVault()
        try session.sync(unless: sync)
        let items = try session.vault.trashItems().map(TrashItemPayload.init)
        try global.output.emit(Result(items: items)) {
            items.map(HumanFormat.trashLine).joined(separator: "\n")
        }
    }

    struct Result: Encodable {
        let items: [TrashItemPayload]
    }
}
