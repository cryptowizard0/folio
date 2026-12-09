import Foundation

/// Counts the Vault's files that iCloud hasn't downloaded and the Notes with unresolved iCloud conflict versions,
/// for `folio status`. Only reads resource values: it never asks iCloud to download anything and never resolves a
/// conflict (Folio.app does that). Honors the `FOLIO_TEST_ICLOUD_*` hooks like the Vault does.
struct ICloudProbe {
    let root: URL
    let environment: CLIEnvironment

    struct Counts: Encodable {
        /// Notes and Books not on this Mac yet.
        var notDownloaded = 0
        /// Notes with unresolved iCloud conflict versions.
        var unresolvedConflicts = 0
    }

    func counts() -> Counts {
        let simulatedNotDownloaded = environment.simulatedPaths("FOLIO_TEST_ICLOUD_NOT_DOWNLOADED")
        let simulatedConflicts = environment.simulatedPaths("FOLIO_TEST_ICLOUD_CONFLICTS")
        var counts = Counts()
        let files = files(under: "Notebooks", recursive: true) { $0 == "md" }
            + files(under: "Books", recursive: false) { ["pdf", "epub"].contains($0) }
        for path in files {
            let values = try? root.appending(path: path).resourceValues(forKeys: [
                .isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey, .ubiquitousItemHasUnresolvedConflictsKey,
            ])
            let ubiquitous = values?.isUbiquitousItem == true
            if simulatedNotDownloaded.contains(path) || (ubiquitous && values?.ubiquitousItemDownloadingStatus == .notDownloaded) {
                counts.notDownloaded += 1
            }
            if path.hasSuffix(".md"),
               simulatedConflicts.contains(path) || (ubiquitous && values?.ubiquitousItemHasUnresolvedConflicts == true) {
                counts.unresolvedConflicts += 1
            }
        }
        return counts
    }

    /// Whether iCloud reports unresolved conflict versions of the file (not counting the test hooks).
    static func hasUnresolvedConflicts(_ url: URL) -> Bool {
        let values = try? url.resourceValues(forKeys: [.isUbiquitousItemKey, .ubiquitousItemHasUnresolvedConflictsKey])
        return values?.isUbiquitousItem == true && values?.ubiquitousItemHasUnresolvedConflicts == true
    }

    /// Vault-relative paths of the visible files under `directory` whose extension (lower-cased) passes `accept`.
    private func files(under directory: String, recursive: Bool, accept: (String) -> Bool) -> [String] {
        let base = root.appending(path: directory).path
        let names: [String]
        if recursive {
            guard let enumerator = FileManager.default.enumerator(atPath: base) else { return [] }
            var found: [String] = []
            while let relative = enumerator.nextObject() as? String {
                if (relative as NSString).lastPathComponent.hasPrefix(".") {
                    enumerator.skipDescendants()
                    continue
                }
                if enumerator.fileAttributes?[.type] as? FileAttributeType == .typeRegular { found.append(relative) }
            }
            names = found
        } else {
            names = ((try? FileManager.default.contentsOfDirectory(atPath: base)) ?? []).filter { !$0.hasPrefix(".") }
        }
        return names
            .filter { accept(($0 as NSString).pathExtension.lowercased()) }
            .map { "\(directory)/\($0)" }
    }
}
