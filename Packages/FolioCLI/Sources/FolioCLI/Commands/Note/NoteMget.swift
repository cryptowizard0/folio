import ArgumentParser
import FolioCore

/// `folio note mget`: reads several Notes by NoteID in one run (a point command: no sync). Always prints
/// `{notes, errors}`: each Note exactly as `note get --json` prints it, in the order given.
struct NoteMget: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "mget",
        abstract: "Read several Notes at once, by NoteID.",
        discussion: """
            Prints {"notes": [...], "errors": [...]}: each Note as 'folio note get --json' prints it, in the order \
            given; each Note that couldn't be read as {id, code, message, hint, …}. A failed Note doesn't stop the others. \
            Exit code: 0 if every Note was read, 10 (partial) if some were, otherwise the first error's code. \
            --max-chars and --outline line numbers are of the body, front matter excluded.
            """)

    @OptionGroup var global: GlobalOptions

    @Argument(help: ArgumentHelp("The NoteIDs: the Notes' paths in the Vault (Notebooks/<Notebook>/<Title>.md).", valueName: "id"))
    var ids: [String]

    @Flag(help: "Only each Note's outline: its Markdown headings with their level and line number.")
    var outline = false

    @Option(help: ArgumentHelp(
        "Cut each body to its first n characters; a cut Note gets \"truncated\": true and its full length as totalChars.",
        valueName: "n"))
    var maxChars: Int?

    func validate() throws {
        if let maxChars, maxChars < 1 { throw ValidationError("--max-chars must be a positive number of characters.") }
        if outline && maxChars != nil { throw ValidationError("Use either --outline or --max-chars, not both.") }
    }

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
        try global.output.emit(result) { result.notes.map(\.human).joined(separator: "\n") }
        if !global.output.json {
            for (id, error) in result.errors {
                global.output.report(CLIError(error.code, "\(id): \(error.message)", hint: error.hint, details: error.details))
            }
        }
        if let first = result.errors.first?.error {
            throw ExitCode(result.notes.isEmpty ? first.code.exitCode : ErrorCode.partial.exitCode)
        }
    }

    private func read(_ id: String, in session: VaultSession) throws -> Entry {
        let located = try session.vault.locate(.id(NoteID(path: id)))
        let contents = try session.vault.contents(of: located)
        var result = NoteGet.Result(note: NotePayload(contents.note), revision: contents.revision, raw: false)
        if outline {
            result.outline = NoteLines(contents.body).outline
            return Entry(result)
        }
        guard let maxChars, contents.body.count > maxChars else {
            result.content = contents.body
            return Entry(result)
        }
        result.content = String(contents.body.prefix(maxChars))
        return Entry(result, totalChars: contents.body.count)
    }

    /// One Note as `note get --json` prints it; one cut by `--max-chars` also has `truncated: true` and the
    /// body's full length in characters, `totalChars`.
    struct Entry: Encodable {
        /// What `note get` would print for the Note.
        let result: NoteGet.Result
        /// Set only when the body was cut.
        var totalChars: Int?

        init(_ result: NoteGet.Result, totalChars: Int? = nil) {
            self.result = result
            self.totalChars = totalChars
        }

        private enum CodingKeys: String, CodingKey { case truncated, totalChars }

        /// `==> id <==`, then the body (or outline), then a `[truncated: …]` line if it was cut.
        var human: String {
            var text = "==> \(result.note.id) <==\n"
            if let outline = result.outline {
                text += outline.map { $0.humanLine + "\n" }.joined()
            } else if let content = result.content, !content.isEmpty {
                text += content.hasSuffix("\n") ? content : content + "\n"
            }
            if let totalChars, let content = result.content {
                text += "[truncated: \(content.count) of \(totalChars) characters]\n"
            }
            return text
        }

        func encode(to encoder: any Encoder) throws {
            try result.encode(to: encoder)
            guard let totalChars else { return }
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(true, forKey: .truncated)
            try c.encode(totalChars, forKey: .totalChars)
        }
    }

    struct Result: Encodable {
        var notes: [Entry] = []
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
