import Foundation

/// The Trash: deleting a Note, Notebook or Book moves it into `.Trash/` and records its original path and the
/// deletion time in `.Trash/manifest.json`. Restoring puts it back where it was (re-creating its Notebook,
/// adding a number suffix on a name clash). Items older than 30 days are purged at launch.
/// Books: `deleteBook` and the `.book` restore helpers are in `Vault+Books.swift`.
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
            try ensureVaultIsPresent()
            guard let item = try readTrashManifest().items.first(where: { $0.id == id }),
                  FileManager.default.fileExists(atPath: layout.url(item.trashPath).path)
            else { throw VaultError.trashItemNotFound(id) }

            // Where the item goes back to (a number suffix on a clash), and how it rejoins the index.
            let reindex: (String) throws -> Void
            switch item.kind {
            case .note: reindex = { try self.indexMovedNote(at: $0) }
            case .notebook: reindex = indexNotes(under:)
            case .book: reindex = indexRestoredBook(at:)
            }
            let destination = try placingUniquely {
                let destination: String
                switch item.kind {
                case .note:
                    let original = NotePath(item.originalPath)
                    let directory = original?.directory ?? VaultLayout.notebooks
                    let title = Titles.unique(original?.title ?? item.name, taken: try titles(inNotebookOf: directory))
                    destination = layout.notePath(directory: directory, title: title)
                case .notebook:
                    destination = layout.notebookPath(Titles.unique(item.name, taken: try notebookNames()))
                case .book:
                    destination = try restoredBookPath(for: item)
                }
                try files.move(layout.url(item.trashPath), to: layout.url(destination))
                return destination
            }
            try? files.remove(layout.url("\(VaultLayout.trash)/\(item.id)"))
            try updateTrashManifest { $0.items.removeAll { $0.id == id } }
            try reindex(destination)
            return destination
        }
    }

    // MARK: - Purging

    /// Permanently deletes every item in the Trash (frees iCloud space).
    public func emptyTrash() throws {
        try mutation.withLock {
            let trash = layout.url(VaultLayout.trash)
            var removed = Set<String>()
            for name in (try? FileManager.default.contentsOfDirectory(atPath: trash.path)) ?? []
            where name != (Self.trashManifestPath as NSString).lastPathComponent {
                try files.remove(trash.appending(path: name))
                removed.insert(name)
            }
            // Drops what was removed here (and entries whose files are long gone); an item another process put in
            // the Trash meanwhile stays listed.
            try updateTrashManifest { manifest in
                manifest.items.removeAll {
                    removed.contains($0.id) || !FileManager.default.fileExists(atPath: layout.url($0.trashPath).path)
                }
            }
        }
    }

    /// Permanently deletes items deleted more than 30 days ago (by the Vault's clock). Call at launch.
    /// Returns the purged items.
    @discardableResult
    public func purgeExpiredTrash() throws -> [TrashItem] {
        try mutation.withLock {
            let cutoff = clock.now().addingTimeInterval(-Self.trashRetention)
            let expired = try readTrashManifest().items.filter { $0.deletedAt < cutoff }
            guard !expired.isEmpty else { return [] }
            for item in expired {
                try files.remove(layout.url("\(VaultLayout.trash)/\(item.id)"))
            }
            let ids = Set(expired.map(\.id))
            try updateTrashManifest { $0.items.removeAll { ids.contains($0.id) } }
            return expired
        }
    }

    // MARK: - Helpers

    /// Moves a file or folder into a new item folder under `.Trash/` and records it in the manifest.
    /// Call inside `mutation`; the caller updates the index and pins.
    func moveToTrash(_ relativePath: String, kind: TrashItem.Kind) throws -> TrashItem {
        let now = clock.now()
        let base = "\(clock.timestamp(.second, of: now)) \(TrashItem.name(of: relativePath, kind: kind))"
        let item = try placingUniquely {
            let existing = Set((try? FileManager.default.contentsOfDirectory(atPath: layout.url(VaultLayout.trash).path)) ?? [])
            let item = TrashItem(
                id: Titles.unique(base, taken: existing.union(try readTrashManifest().items.map(\.id))),
                kind: kind, originalPath: relativePath, deletedAt: now)
            try files.move(layout.url(relativePath), to: layout.url(item.trashPath))
            return item
        }
        try updateTrashManifest { $0.items.append(item) }
        return item
    }

    private func readTrashManifest() throws -> TrashManifest {
        let url = layout.url(Self.trashManifestPath)
        guard FileManager.default.fileExists(atPath: url.path) else { return TrashManifest() }
        return try Self.decodeTrashManifest(files.read(url))
    }

    /// Changes the manifest in one coordinated read-modify-write, so items another process (Folio.app, the CLI)
    /// adds or removes at the same time aren't lost.
    private func updateTrashManifest(_ change: (inout TrashManifest) -> Void) throws {
        try files.update(layout.url(Self.trashManifestPath)) { data in
            var manifest = try data.map(Self.decodeTrashManifest) ?? TrashManifest()
            change(&manifest)
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            data = try encoder.encode(manifest)
        }
    }

    private static func decodeTrashManifest(_ data: Data) throws -> TrashManifest {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(TrashManifest.self, from: data)
    }
}
