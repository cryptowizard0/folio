import Foundation

/// What a Note's Vault-relative path says about it:
/// `Notebooks/<notebook>/<subpath…>/<title>.md`, or `Notebooks/<title>.md` for a Note outside any Notebook.
struct NotePath: Sendable {
    let path: String
    let notebook: String?
    let subpath: String?
    let title: String

    /// `nil` if the path isn't a Note (not a visible `.md` file under `Notebooks/`).
    init?(_ path: String) {
        var components = path.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        guard components.count >= 2, components.removeFirst() == VaultLayout.notebooks,
              let fileName = components.popLast(),
              (fileName as NSString).pathExtension.lowercased() == VaultLayout.noteExtension,
              !(components + [fileName]).contains(where: { $0.hasPrefix(".") })
        else { return nil }

        self.path = path
        self.title = (fileName as NSString).deletingPathExtension
        self.notebook = components.first
        self.subpath = components.count > 1 ? components.dropFirst().joined(separator: "/") : nil
    }

    /// The Notebook a Vault-relative directory belongs to (`Notebooks/工作/2026` → `工作`); `nil` for `Notebooks`
    /// itself or a directory outside it.
    static func notebook(ofDirectory directory: String) -> String? {
        let components = directory.split(separator: "/", omittingEmptySubsequences: true)
        guard components.count >= 2, components[0] == VaultLayout.notebooks, !components[1].hasPrefix(".") else { return nil }
        return String(components[1])
    }

    /// The Vault-relative directory that contains the file.
    var directory: String {
        (path as NSString).deletingLastPathComponent
    }
}
