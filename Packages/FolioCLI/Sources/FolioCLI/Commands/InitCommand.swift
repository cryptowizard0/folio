import ArgumentParser
import Foundation
import FolioCore

/// `folio init <path>`: the only command that creates a Vault (folders, Inbox). Idempotent on an existing Vault.
struct InitCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "init",
        abstract: "Create a new Vault at <path> (Notebooks/, Inbox, Attachments/, Books/, …).",
        discussion: "Does nothing to an existing Vault. Doesn't change the default Vault: run 'folio config set-vault <path>' for that.")

    @Argument(help: ArgumentHelp("The folder to make a Vault (created if missing).", valueName: "path"))
    var path: String

    @Flag(name: .long, help: "Print the result as JSON on stdout (errors as JSON on stderr).")
    var json = false

    func run() throws {
        let environment = CLIEnvironment.current
        let root = environment.resolve(path)
        let existed = VaultDiscovery.isVault(root)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let indexURL = environment.indexURL(for: root)
        try FileManager.default.createDirectory(at: indexURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        _ = try Vault.open(at: root, indexURL: indexURL)
        try Output(json: json).emit(Result(path: root.path, created: !existed)) {
            existed ? "Already a Vault: \(root.path)" : "Created a Vault at \(root.path)"
        }
    }

    struct Result: Encodable {
        let path: String
        /// `false` if the folder already was a Vault.
        let created: Bool
    }
}
