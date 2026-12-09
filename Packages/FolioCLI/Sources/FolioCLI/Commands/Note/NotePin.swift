import ArgumentParser
import FolioCore

/// `folio note pin` / `folio note unpin`: marks a Note Pinned or not. Only `.folio/pins.json` changes: the Note's
/// file and its modification time are left alone. Pinning a Pinned Note (or unpinning one that isn't) is fine.
struct NotePin: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "pin",
        abstract: "Pin a Note to the top of its lists (the Note itself isn't modified).")

    @OptionGroup var global: GlobalOptions
    @OptionGroup var address: NoteAddressOptions

    func run() throws {
        try setPinned(true, address: address, global: global)
    }
}

struct NoteUnpin: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "unpin",
        abstract: "Unpin a Note (the Note itself isn't modified).")

    @OptionGroup var global: GlobalOptions
    @OptionGroup var address: NoteAddressOptions

    func run() throws {
        try setPinned(false, address: address, global: global)
    }
}

private func setPinned(_ pinned: Bool, address: NoteAddressOptions, global: GlobalOptions) throws {
    let session = try global.openVault()
    let id = try address.locate(in: session)
    try session.vault.setPinned(pinned, for: id)
    try global.output.emit(PinPayload(note: NotePayload.Reference(id), pinned: pinned)) {
        "\(pinned ? "Pinned" : "Unpinned") \(id.path)"
    }
}

/// `{id, title, notebook, pinned}`.
private struct PinPayload: Encodable {
    let note: NotePayload.Reference
    let pinned: Bool

    private enum CodingKeys: String, CodingKey { case pinned }

    func encode(to encoder: any Encoder) throws {
        try note.encode(to: encoder)
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(pinned, forKey: .pinned)
    }
}
