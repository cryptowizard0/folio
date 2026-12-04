import Foundation
import FolioCore

/// Runs Vault calls off the main thread on one serial queue, so they never block the UI
/// (file coordination may wait on iCloud) and always execute in the order they were submitted:
/// a save submitted before a read of the same Note is guaranteed to land first.
final class VaultWorker: Sendable {
    let vault: Vault
    private let queue = DispatchQueue(label: "folio.vault", qos: .userInitiated)

    init(vault: Vault) {
        self.vault = vault
    }

    /// Opens a Vault on a background queue.
    static func open(at root: URL) async throws -> VaultWorker {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(with: Result {
                    VaultWorker(vault: try Vault.open(at: root, indexURL: try Vault.defaultIndexURL(for: root)))
                })
            }
        }
    }

    /// Enqueues `operation` immediately (in call order) and awaits its result.
    @MainActor
    func run<T: Sendable>(_ operation: @escaping @Sendable (Vault) throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { [vault] in continuation.resume(with: Result { try operation(vault) }) }
        }
    }

    /// Runs a read-only `operation` beside the serial queue: it neither waits for nor holds up the calls queued
    /// there. Only for Vault calls documented as safe to run alongside others, such as `checkForChanges()`.
    @MainActor
    func runAlongside<T: Sendable>(_ operation: @escaping @Sendable (Vault) throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .utility).async { [vault] in continuation.resume(with: Result { try operation(vault) }) }
        }
    }

    /// Enqueues `operation` immediately (in call order); `completion` runs on the main actor afterwards.
    @MainActor
    func submit<T: Sendable>(
        _ operation: @escaping @Sendable (Vault) throws -> T,
        completion: @escaping @MainActor @Sendable (Result<T, Error>) -> Void
    ) {
        queue.async { [vault] in
            let result = Result { try operation(vault) }
            Task { @MainActor in completion(result) }
        }
    }

    /// Blocks until everything submitted so far has run. Only for app termination.
    func drain() {
        queue.sync {}
    }
}
