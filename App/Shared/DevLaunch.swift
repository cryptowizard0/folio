import Foundation

/// Hooks for measuring the dev build (the SwiftPM `FolioDevApp`) without Instruments; see docs/perf.md.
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
        guard vaultPath != nil, let start = processStart else { return }
        let ms = Date().timeIntervalSince(start) * 1000
        FileHandle.standardError.write(Data(String(format: "[DevLaunch] %7.1f ms  %@\n", ms, label).utf8))
    }

    private static let processStart: Date? = {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&mib, u_int(mib.count), &info, &size, nil, 0) == 0 else { return nil }
        let t = info.kp_proc.p_un.__p_starttime
        return Date(timeIntervalSince1970: Double(t.tv_sec) + Double(t.tv_usec) / 1_000_000)
    }()
}
