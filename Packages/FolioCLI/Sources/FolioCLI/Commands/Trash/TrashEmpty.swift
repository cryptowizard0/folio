import ArgumentParser
import FolioCore

/// `folio trash empty --confirm`: permanently deletes everything in the Trash, the 30-day safety net. Refuses
/// without `--confirm` (`invalid_arguments`), so an Agent can't empty it by accident; `--dry-run` lists what would
/// go and needs no `--confirm`.
struct TrashEmpty: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "empty",
        abstract: "Permanently delete everything in the Trash. Requires --confirm.",
        discussion: "This can't be undone. Run with --dry-run first to see what would be deleted.")

    @OptionGroup var global: GlobalOptions

    @Flag(help: "Really delete everything in the Trash, permanently.")
    var confirm = false

    @Flag(name: .customLong("dry-run"), help: "Only list what would be deleted; delete nothing.")
    var dryRun = false

    func run() throws {
        // Checked in run() (not validate()) so the error keeps its hint.
        guard confirm || dryRun else {
            throw CLIError(
                .invalidArguments, "Emptying the Trash deletes its items permanently; it needs --confirm.",
                hint: "List what would be deleted with 'folio trash empty --dry-run', then run 'folio trash empty --confirm'.")
        }
        let session = try global.openVault()
        let items = try session.vault.trashItems().map(TrashItemPayload.init)
        if !dryRun { try session.vault.emptyTrash() }

        try global.output.emit(Result(dryRun: dryRun, items: items)) {
            let count = items.count == 1 ? "1 item" : "\(items.count) items"
            let head = dryRun ? "Would permanently delete \(count) from the Trash:" : "Permanently deleted \(count) from the Trash."
            return ([head] + items.map { "  " + HumanFormat.trashLine($0) }).joined(separator: "\n")
        }
    }

    struct Result: Encodable {
        let dryRun: Bool
        /// What was (or would be) permanently deleted.
        let items: [TrashItemPayload]
    }
}
