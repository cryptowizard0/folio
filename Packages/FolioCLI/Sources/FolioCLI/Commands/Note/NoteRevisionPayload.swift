import FolioCore

/// A Note just written, with the `revision` to pass back as `--if-match`: the Note's fields (`NotePayload`) at the
/// top level, plus `revision`.
struct NoteRevisionPayload: Encodable {
    let note: NotePayload
    let revision: String

    init(_ contents: NoteContents) {
        note = NotePayload(contents.note)
        revision = contents.revision
    }

    private enum CodingKeys: String, CodingKey { case revision }

    func encode(to encoder: any Encoder) throws {
        try note.encode(to: encoder)
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(revision, forKey: .revision)
    }
}
