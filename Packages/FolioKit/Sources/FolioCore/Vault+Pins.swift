import Foundation

/// Pinned: `.folio/pins.json` holds the Vault-relative paths of the Pinned Notes (synced with the Vault).
/// Pinning never touches the Note file, so its modification time stays put. Folio's own rename and move
/// carry the pin along; a rename made by another tool loses it (the old path no longer matches).
extension Vault {
    static let pinsPath = "\(VaultLayout.folio)/pins.json"

    /// Pins or unpins a Note. The Note's file is not touched.
    public func setPinned(_ pinned: Bool, for id: NoteID) throws {
        try mutation.withLock {
            guard NotePath(id.path) != nil, FileManager.default.fileExists(atPath: layout.url(id.path).path) else {
                throw VaultError.noteNotFound(id)
            }
            try updatePins { pins in
                pins.removeAll { $0 == id.path }
                if pinned { pins.append(id.path) }
            }
        }
    }

    /// Marks the Pinned Notes and moves them to the front, keeping the given order within each group.
    func applyingPins(to notes: [Note]) throws -> [Note] {
        let pins = Set(try readPins())
        guard !pins.isEmpty else { return notes }
        let marked = notes.map { note in
            var note = note
            note.isPinned = pins.contains(note.id.path)
            return note
        }
        return marked.filter(\.isPinned) + marked.filter { !$0.isPinned }
    }

    /// `note` with `isPinned` filled in, for Notes returned by single-Note operations.
    func withPin(_ note: Note) throws -> Note {
        var note = note
        note.isPinned = try readPins().contains(note.id.path)
        return note
    }

    /// Keeps pins pointing at Notes that Folio moved: a Note `from` → `to`, or a whole folder (Notebook rename).
    /// Call inside `mutation`.
    func movePins(from oldPath: String, to newPath: String) throws {
        try updatePins { pins in
            pins = pins.map { pin in
                if pin == oldPath { return newPath }
                if pin.hasPrefix(oldPath + "/") { return newPath + pin.dropFirst(oldPath.count) }
                return pin
            }
        }
    }

    /// Drops the pins of a deleted Note, or of every Note under a deleted folder. Call inside `mutation`.
    func removePins(at path: String) throws {
        try updatePins { pins in pins.removeAll { $0 == path || $0.hasPrefix(path + "/") } }
    }

    private func readPins() throws -> [String] {
        let url = layout.url(Self.pinsPath)
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        return Self.decodePins(try files.read(url))
    }

    /// Changes the pins in one coordinated read-modify-write of `pins.json`, so pins changed at the same time by
    /// another process (Folio.app, the CLI) aren't lost. The file is only written if the pins changed.
    private func updatePins(_ change: (inout [String]) -> Void) throws {
        try files.update(layout.url(Self.pinsPath)) { data in
            let before = data.map(Self.decodePins) ?? []
            var pins = before
            change(&pins)
            guard pins != before else { return }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
            data = try encoder.encode(pins)
        }
    }

    /// A damaged pins file (e.g. a half-synced edit) just means nothing is pinned.
    private static func decodePins(_ data: Data) -> [String] {
        (try? JSONDecoder().decode([String].self, from: data)) ?? []
    }
}
