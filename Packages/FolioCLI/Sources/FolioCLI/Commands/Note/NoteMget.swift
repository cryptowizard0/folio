import ArgumentParser
import FolioCore

/// `folio note mget`: reads several Notes by NoteID in one run (a point command: no sync). Always prints
/// `{notes, errors}`: each Note exactly as `note get --json` prints it, in the order given.
struct NoteMget: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "mget",
        abstract: "Read several Notes at once, by NoteID.")

    @OptionGroup var global: GlobalOptions

    @Argument(help: ArgumentHelp("The NoteIDs: the Notes' paths in the Vault (Notebooks/<Notebook>/<Title>.md).", valueName: "id"))
    var ids: [String]

    func run() throws {
        let session = try global.openVault()
        var result = Result()
        for id in ids {
            do {
                result.notes.append(try read(id, in: session))
            } catch {
                let failure = CLIError(error) ?? CLIError(.internalError, String(describing: error))
                result.errors.append((id, failure))
            }
        }
        try global.output.emit(result) { result.notes.compactMap(\.content).joined(separator: "\n") }
        if let first = result.errors.first?.error {
            throw ExitCode(result.notes.isEmpty ? first.code.exitCode : ErrorCode.partial.exitCode)
        }
    }

    private func read(_ id: String, in session: VaultSession) throws -> NoteGet.Result {
        let located = try session.vault.locate(.id(NoteID(path: id)))
        let contents = try session.vault.contents(of: located)
        var note = NoteGet.Result(note: NotePayload(contents.note), revision: contents.revision, raw: false)
        note.content = contents.body
        return note
    }

    struct Result: Encodable {
        var notes: [NoteGet.Result] = []
        /// Each Note that couldn't be read, with the id as given.
        var errors: [(id: String, error: CLIError)] = []

        private enum CodingKeys: String, CodingKey { case notes, errors }

        /// Each error as `{id, code, message, hint, …details}`: `note get`'s error object plus `id`.
        func encode(to encoder: any Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(notes, forKey: .notes)
            try c.encode(errors.map { id, error in
                var fields = error.jsonFields
                fields["id"] = .string(id)
                return JSONValue.object(fields)
            }, forKey: .errors)
        }
    }
}
