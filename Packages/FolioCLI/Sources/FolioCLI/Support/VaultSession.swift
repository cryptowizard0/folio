import Foundation
import FolioCore

/// An open Vault for one command, with the CLI's own index (ADR 0002) and the layered sync rules (spec #16):
///
/// - Point commands (a Note by `NoteID` or Notebook + Title, a Book by id) don't scan the Vault: they act on the
///   target and update the index for it only.
/// - Global queries (lists, search, status, a Note by Title alone) call `sync(unless:)` first: an incremental
///   `reconcile(checkForChanges())` that leaves iCloud conflict versions for Folio.app to resolve.
public struct VaultSession {
    public let vault: Vault
    public let location: VaultLocation
    public let indexURL: URL
    public let environment: CLIEnvironment
    public let output: Output

    public static func open(
        vaultFlag: String?, output: Output, environment: CLIEnvironment = .current
    ) throws -> VaultSession {
        let location = try VaultDiscovery(environment: environment).locate(flag: vaultFlag)
        let indexURL = environment.indexURL(for: location.url)
        try FileManager.default.createDirectory(at: indexURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        // The CLI's index also keeps the term index (for `note related`); Folio.app's doesn't.
        let vault = try Vault.openExisting(
            at: location.url, indexURL: indexURL, downloads: environment.iCloud(for: location.url), indexesTerms: true)
        return VaultSession(vault: vault, location: location, indexURL: indexURL, environment: environment, output: output)
    }

    /// Reconciles the index with every change on disk since the last run (never resolves iCloud conflicts).
    @discardableResult
    public func sync() throws -> [VaultChange] {
        try vault.reconcile(vault.checkForChanges(), resolvingICloudConflicts: false)
    }

    /// `sync()` unless `--no-sync` was given.
    @discardableResult
    public func sync(unless options: SyncOptions) throws -> [VaultChange] {
        options.noSync ? [] : try sync()
    }

    /// Brings just the Bookshelf (`Books/` and the Book state files) up to date: cheap, no Note is looked at.
    public func syncBooks() throws {
        try vault.reconcile(.bookshelf, resolvingICloudConflicts: false)
    }
}
