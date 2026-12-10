import ArgumentParser
import FolioCore

/// `folio sync`: reconciles the CLI index with the disk now (incrementally), e.g. after a batch of external edits
/// or before a run of `--no-sync` queries. iCloud conflict versions are reported, never resolved.
struct SyncCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "sync",
        abstract: "Bring the CLI index up to date with the Vault on disk.",
        discussion: "Then later queries can pass --no-sync to skip their own check.")

    @OptionGroup var global: GlobalOptions

    func run() throws {
        let session = try global.openVault()
        var result = Result()
        for change in try session.sync() {
            switch change {
            case .noteAdded: result.added += 1
            case .noteModified: result.modified += 1
            case .noteRemoved: result.removed += 1
            case .iCloudConflictUnresolved: result.unresolvedConflicts += 1
            case .conflictCopyCreated, .unsavedEditsKept: break // only with unsaved edits or resolving, which the CLI never does
            }
        }
        try global.output.emit(result) {
            "Synced: \(result.added) added, \(result.modified) modified, \(result.removed) removed"
                + (result.unresolvedConflicts > 0 ? "; \(result.unresolvedConflicts) iCloud conflicts left for Folio.app" : "")
        }
    }

    struct Result: Encodable {
        var added = 0
        var modified = 0
        var removed = 0
        /// Notes with iCloud conflict versions, left for Folio.app to resolve.
        var unresolvedConflicts = 0
    }
}
