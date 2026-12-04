import Foundation

/// The Trash: deleting a Note or Notebook moves it into `.Trash/` and records its original path and the
/// deletion time in `.Trash/manifest.json`. Restoring puts it back where it was (re-creating its Notebook,
/// adding a number suffix on a name clash). Items older than 30 days are purged at launch.
///
/// Extending for Books (#6): `deleteBook` = `moveToTrash(bookPath, kind: .book)` plus dropping the Book from
/// the index; then add `.book` branches to the two `switch item.kind` in `restore(_:)`.
extension Vault {
    static let trashManifestPath = "\(VaultLayout.trash)/manifest.json"
    static let trashRetention: TimeInterval = 30 * 24 * 60 * 60

    // MARK: - Deleting

    /// Moves a Note to the Trash. Its pin is dropped; its Attachments stay where they are.
    @discardableResult
    public func delete(_ id: NoteID) throws -> TrashItem {
        try mutation.withLock {
            guard NotePath(id.path) != nil, FileManager.default.fileExists(atPath: layout.url(id.path).path) else {
                throw VaultError.noteNotFound(id)
            }
            let item = try moveToTrash(id.path, kind: .note)
            try index.remove(paths: [id.path])
            try removePins(at: id.path)
            return item
        }
    }

    /// Moves a Notebook and every Note in it to the Trash as one item. Inbox can't be deleted.
    @discardableResult
    public func deleteNotebook(_ name: String) throws -> TrashItem {
        try mutation.withLock {
            guard name != VaultLayout.inboxName else { throw VaultError.inboxIsProtected }
            let directory = layout.notebookPath(name)
            guard isDirectory(directory) else { throw VaultError.notebookNotFound(name) }
            let item = try moveToTrash(directory, kind: .notebook)
            try index.remove(paths: try index.notes(in: .notebook(name)).map(\.id.path))
            try removePins(at: directory)
            return item
        }
    }

    // MARK: - Listing and restoring

    /// Everything in the Trash, most recently deleted first.
    public func trashItems() throws -> [TrashItem] {
        try readTrashManifest().items
            .filter { FileManager.default.fileExists(atPath: layout.url($0.trashPath).path) }
            .sorted { ($0.deletedAt, $1.id) > ($1.deletedAt, $0.id) }
    }

    /// Puts an item back at its original path and returns the Vault-relative path it was restored to.
    /// A missing Notebook is re-created; if the name is taken, the restored Note or Notebook gets a number suffix.
    @discardableResult
    public func restore(_ id: TrashItem.ID) throws -> String {
        try mutation.withLock {
            var manifest = try readTrashManifest()
            guard let item = manifest.items.first(where: { $0.id == id }),
                  FileManager.default.fileExists(atPath: layout.url(item.trashPath).path)
            else { throw VaultError.trashItemNotFound(id) }

            let destination: String
            switch item.kind {
            case .note:
                let original = NotePath(item.originalPath)
                let directory = original?.directory ?? VaultLayout.notebooks
                let title = Titles.unique(original?.title ?? item.name, taken: try titles(inNotebookOf: directory))
                destination = layout.notePath(directory: directory, title: title)
            case .notebook:
                destination = layout.notebookPath(Titles.unique(item.name, taken: try notebookNames()))
            }

            try files.move(layout.url(item.trashPath), to: layout.url(destination))
            try? files.remove(layout.url("\(VaultLayout.trash)/\(item.id)"))
            manifest.items.removeAll { $0.id == id }
            try writeTrashManifest(manifest)

            switch item.kind {
            case .note: try indexFile(at: destination, text: readText(NoteID(path: destination)))
            case .notebook: try indexNotes(under: destination)
            }
            return destination
        }
    }

    // MARK: - Purging

    /// Permanently deletes every item in the Trash (frees iCloud space).
    public func emptyTrash() throws {
        try mutation.withLock {
            let trash = layout.url(VaultLayout.trash)
            for name in (try? FileManager.default.contentsOfDirectory(atPath: trash.path)) ?? []
            where name != (Self.trashManifestPath as NSString).lastPathComponent {
                try files.remove(trash.appending(path: name))
            }
            try writeTrashManifest(TrashManifest())
        }
    }

    /// Permanently deletes items deleted more than 30 days ago (by the Vault's clock). Call at launch.
    /// Returns the purged items.
    @discardableResult
    public func purgeExpiredTrash() throws -> [TrashItem] {
        try mutation.withLock {
            var manifest = try readTrashManifest()
            let cutoff = clock.now().addingTimeInterval(-Self.trashRetention)
            let expired = manifest.items.filter { $0.deletedAt < cutoff }
            guard !expired.isEmpty else { return [] }
            for item in expired {
                try files.remove(layout.url("\(VaultLayout.trash)/\(item.id)"))
            }
            manifest.items.removeAll { $0.deletedAt < cutoff }
            try writeTrashManifest(manifest)
            return expired
        }
    }

    // MARK: - Helpers

    /// Moves a file or folder into a new item folder under `.Trash/` and records it in the manifest.
    /// Call inside `mutation`; the caller updates the index and pins.
    func moveToTrash(_ relativePath: String, kind: TrashItem.Kind) throws -> TrashItem {
        var manifest = try readTrashManifest()
        let now = clock.now()
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = clock.timeZone
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let last = (relativePath as NSString).lastPathComponent
        let base = "\(formatter.string(from: now)) \(kind == .notebook ? last : (last as NSString).deletingPathExtension)"
        let existing = Set((try? FileManager.default.contentsOfDirectory(atPath: layout.url(VaultLayout.trash).path)) ?? [])
        let item = TrashItem(
            id: Titles.unique(base, taken: existing.union(manifest.items.map(\.id))),
            kind: kind, originalPath: relativePath, deletedAt: now)

        try files.move(layout.url(relativePath), to: layout.url(item.trashPath))
        manifest.items.append(item)
        try writeTrashManifest(manifest)
        return item
    }

    private func readTrashManifest() throws -> TrashManifest {
        let url = layout.url(Self.trashManifestPath)
        guard FileManager.default.fileExists(atPath: url.path) else { return TrashManifest() }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(TrashManifest.self, from: try files.read(url))
    }

    private func writeTrashManifest(_ manifest: TrashManifest) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try files.write(try encoder.encode(manifest), to: layout.url(Self.trashManifestPath))
    }
}

extension CoordinatedFiles {
    /// Permanently deletes a file or folder (coordinated). Missing items are ignored.
    func remove(_ url: URL) throws {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        var coordinationError: NSError?
        var removeError: Error?
        NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: url, options: [.forDeleting], error: &coordinationError) { url in
            do { try FileManager.default.removeItem(at: url) } catch { removeError = error }
        }
        if let error = coordinationError ?? removeError { throw error }
    }
}
