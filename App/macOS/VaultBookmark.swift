import AppKit
import Foundation

/// Remembers the Vault folder across launches as a security-scoped bookmark in UserDefaults
/// (device-local; a bookmark can't be synced anyway).
enum VaultBookmark {
    private static let key = "vaultBookmark"

    enum Resolution {
        /// First launch: no Vault chosen yet.
        case none
        /// A Vault was chosen before but its folder is gone (moved or deleted).
        case missing
        /// The folder, with security-scoped access already started. Stop it when switching Vaults.
        case found(URL)
    }

    static func save(_ url: URL) throws {
        let data = try url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil)
        UserDefaults.standard.set(data, forKey: key)
    }

    static func resolve() -> Resolution {
        if let url = DevLaunch.vaultOverride { return .found(url) } // dev build only
        guard let data = UserDefaults.standard.data(forKey: key) else { return .none }
        var isStale = false
        guard let url = try? URL(
            resolvingBookmarkData: data, options: [.withSecurityScope], relativeTo: nil, bookmarkDataIsStale: &isStale)
        else { return .missing }
        let accessing = url.startAccessingSecurityScopedResource()
        guard (try? url.checkResourceIsReachable()) == true, !isTrashed(url) else {
            if accessing { url.stopAccessingSecurityScopedResource() }
            return .missing
        }
        if isStale { try? save(url) } // refresh while we hold access
        return .found(url)
    }

    /// A Vault folder dragged to the Finder (or iCloud Drive) Trash still resolves; treat it as missing.
    private static func isTrashed(_ url: URL) -> Bool {
        url.standardizedFileURL.pathComponents.contains(".Trash")
    }
}

/// The folder picker for choosing (or changing) the Vault.
enum VaultPicker {
    /// `~/Library/Mobile Documents/com~apple~CloudDocs` — iCloud Drive. Built from the real home directory,
    /// because inside the sandbox `homeDirectoryForCurrentUser` points at the app container.
    static var iCloudDrive: URL {
        let home = getpwuid(getuid()).flatMap { String(validatingCString: $0.pointee.pw_dir) } ?? NSHomeDirectory()
        return URL(filePath: home, directoryHint: .isDirectory)
            .appending(path: "Library/Mobile Documents/com~apple~CloudDocs", directoryHint: .isDirectory)
    }

    /// Suggests `iCloud Drive/Folio` (or iCloud Drive itself if that folder doesn't exist yet).
    @MainActor
    static func choose() -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "选择"
        panel.message = "选择一个文件夹作为 Vault。建议放在 iCloud Drive 里，例如新建一个「Folio」文件夹。"
        let suggested = iCloudDrive.appending(path: "Folio", directoryHint: .isDirectory)
        if FileManager.default.fileExists(atPath: suggested.path) {
            panel.directoryURL = suggested
        } else if FileManager.default.fileExists(atPath: iCloudDrive.path) {
            panel.directoryURL = iCloudDrive
        }
        return panel.runModal() == .OK ? panel.url : nil
    }
}
