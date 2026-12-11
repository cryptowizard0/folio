import Foundation

/// Hooks for measuring the dev build (the SwiftPM `FolioDevApp`) without Instruments; see docs/dev/perf.md.
/// Everything here is compiled out of the shipping app (built by Xcode, where `SWIFT_PACKAGE` isn't set).
///
///   FOLIO_DEV_VAULT=/path/to/vault .build/release/FolioDevApp
///
/// opens that folder as the Vault (no picker, no bookmark: a security-scoped bookmark only resolves in the app
/// that made it) and logs launch milestones to stderr as milliseconds since the process started.
enum DevLaunch {
    #if SWIFT_PACKAGE
    private static let vaultPath = ProcessInfo.processInfo.environment["FOLIO_DEV_VAULT"]
    #else
    private static let vaultPath: String? = nil
    #endif

    /// The Vault folder given by `FOLIO_DEV_VAULT`, if any.
    static var vaultOverride: URL? {
        vaultPath.map { URL(filePath: $0, directoryHint: .isDirectory) }
    }

    /// Logs `label` with the time since the process started (only when `FOLIO_DEV_VAULT` is set).
    static func mark(_ label: String) {
        guard vaultPath != nil, let start = ProcessStart.date else { return }
        let ms = Date().timeIntervalSince(start) * 1000
        FileHandle.standardError.write(Data(String(format: "[DevLaunch] %7.1f ms  %@\n", ms, label).utf8))
    }
}
