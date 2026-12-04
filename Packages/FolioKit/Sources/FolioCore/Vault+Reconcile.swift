import Foundation

/// What a reconcile looks at.
public enum ReconcileScope: Hashable, Sendable {
    /// Every Note in the Vault (launch, app becoming active, or the watcher can't say what changed).
    case everything
    /// Only these Vault-relative paths (files or folders, existing or not), as reported by `VaultWatcher`.
    /// A folder covers everything below it; a path that no longer exists drops whatever was indexed at or below it.
    case paths(Set<String>)
}

extension Vault {
    /// The reconciliation entry point (fed by `VaultWatcher` and the launch / became-active scan):
    /// brings the index in line with the files in `scope` and reports what changed.
    ///
    /// - Parameter unsavedEdits: the editor's text for each Note that has edits not yet saved. If such a Note
    ///   changed on disk, the local text is kept at the Note's path and the external version is saved
    ///   as a Conflict copy next to it (`.conflictCopyCreated`); Notes without unsaved edits are just
    ///   re-read (`.noteModified`, the editor reloads silently).
    @discardableResult
    public func reconcile(_ scope: ReconcileScope, unsavedEdits: [NoteID: String] = [:]) throws -> [VaultChange] {
        try mutation.withLock {
            try ensureVaultIsPresent() // a missing Vault isn't "every Note deleted": keep the index
            var indexed = try index.modificationTimes()
            let placeholders = try index.placeholderPaths()
            var changes: [VaultChange] = []
            for root in roots(of: scope) {
                let indexedHere = indexed.keys.filter { $0 == root || $0.hasPrefix(root + "/") }
                var known: [String: Double] = [:]
                for path in indexedHere { known[path] = indexed.removeValue(forKey: path) }

                for path in noteFiles(at: root) {
                    let id = NoteID(path: path)
                    let url = layout.url(path)
                    let before = known.removeValue(forKey: path)
                    let state = try fileState(at: path)
                    if state.isStale {
                        // Indexing asks iCloud for every Note; reading one now would block until it arrives.
                        try? FileManager.default.startDownloadingUbiquitousItem(at: url)
                    }
                    if state.needsDownload {
                        // Listed without text until it lands; a Note indexed earlier keeps its old text till then.
                        if before == nil {
                            try indexPlaceholder(at: path, modified: state.modified)
                            changes.append(.noteAdded(id))
                        }
                        continue
                    }
                    if state.hasICloudConflicts {
                        changes += try resolveICloudConflicts(at: path)
                    }
                    let modified = state.modified
                    guard before != modified else { continue }
                    let onDisk = try readText(id)
                    // Edits to a Note that was a placeholder started from the downloaded text (the editor takes
                    // no input until the download lands), so they don't collide with it.
                    if before != nil, !placeholders.contains(path), let local = unsavedEdits[id], local != onDisk.body {
                        // Keep the local text at the Note's path; the external version becomes a Conflict copy.
                        let copy = try saveConflictCopy(onDisk.text, of: path)
                        let kept = NoteText(frontMatter: onDisk.frontMatter, body: local)
                        try files.write(Data(kept.text.utf8), to: layout.url(path))
                        try indexFile(at: path, text: kept)
                        changes.append(.conflictCopyCreated(copy, of: id))
                        continue
                    }
                    try indexFile(at: path, text: onDisk)
                    changes.append(before == nil ? .noteAdded(id) : .noteModified(id))
                }
                var removed: [String] = []
                for path in known.keys.sorted() {
                    let id = NoteID(path: path)
                    if let local = unsavedEdits[id] {
                        // Deleted or renamed elsewhere while being edited: the local text goes back where it was.
                        let kept = NoteText(frontMatter: "", body: local)
                        try files.write(Data(kept.text.utf8), to: layout.url(path))
                        try indexFile(at: path, text: kept)
                        changes.append(.unsavedEditsKept(id))
                    } else {
                        removed.append(path)
                    }
                }
                try index.remove(paths: removed)
                changes += removed.map { .noteRemoved(NoteID(path: $0)) }
            }
            if Self.scopeTouchesBooks(scope) { try reconcileBooks() } // Vault+Books.swift
            return changes
        }
    }

    /// The Vault-relative subtrees to compare for `scope`: paths outside `Notebooks/`, hidden paths
    /// (atomic-write temp files such as `.dat.nosync…`, `.folio/`, `.Trash/`) are ignored; nested
    /// paths collapse into their ancestor; the Vault root or `Notebooks` itself means everything.
    private func roots(of scope: ReconcileScope) -> [String] {
        guard case .paths(let paths) = scope else { return [VaultLayout.notebooks] }
        var roots: [String] = []
        for raw in paths {
            let components = raw.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
            if components.isEmpty { return [VaultLayout.notebooks] }
            guard components[0] == VaultLayout.notebooks, !components.contains(where: { $0.hasPrefix(".") }) else {
                continue
            }
            roots.append(components.joined(separator: "/"))
        }
        if roots.contains(VaultLayout.notebooks) { return [VaultLayout.notebooks] }
        roots.sort()
        var result: [String] = []
        for root in roots where !result.contains(where: { root == $0 || root.hasPrefix($0 + "/") }) {
            result.append(root)
        }
        return result
    }

    /// Called by `save` just before it overwrites the Note's file with `body`. If the file changed on disk since
    /// the index last saw it (an external edit the watcher hasn't reconciled yet), that version is a conflict
    /// with the unsaved edits being saved, so it's kept as a Conflict copy instead of being overwritten.
    /// Call inside `mutation`.
    func keepUnreconciledExternalEdit(_ onDisk: NoteText, of id: NoteID, about body: String) throws {
        guard onDisk.body != body, let indexed = try index.note(at: id.path),
              try !index.isPlaceholder(at: id.path) // the edits started from the downloaded text
        else { return }
        let modified = try files.modificationDate(layout.url(id.path)).timeIntervalSince1970
        guard modified != indexed.modified.timeIntervalSince1970 else { return }
        _ = try saveConflictCopy(onDisk.text, of: id.path)
    }

    /// Writes `text` (verbatim, front matter included) as a new Note next to the Note at `path`, titled
    /// `<Title> (冲突 yyyy-MM-dd HH.mm)` with the clock's current time, plus a number suffix on a clash.
    /// Call inside `mutation`.
    func saveConflictCopy(_ text: String, of path: String) throws -> NoteID {
        guard let original = NotePath(path) else { throw VaultError.noteNotFound(NoteID(path: path)) }
        let base = "\(original.title) (\(Self.conflictPrefix) \(Self.conflictTime(clock.now(), clock.timeZone)))"
        let title = Titles.unique(base, taken: try titles(inNotebookOf: original.directory))
        let copy = layout.notePath(directory: original.directory, title: title)
        try files.write(Data(text.utf8), to: layout.url(copy))
        try indexFile(at: copy, text: NoteText(text))
        return NoteID(path: copy)
    }

    static let conflictPrefix = "冲突"

    private static func conflictTime(_ date: Date, _ timeZone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd HH.mm"
        return formatter.string(from: date)
    }

    /// The Note files on disk at `path`: everything below it if it's a folder, itself if it's a Note file.
    private func noteFiles(at path: String) -> [String] {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: layout.url(path).path, isDirectory: &isDirectory) else { return [] }
        if isDirectory.boolValue { return noteFiles(under: path) }
        return NotePath(path) != nil ? [path] : []
    }
}
