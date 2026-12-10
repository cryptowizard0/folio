import ArgumentParser
import FolioCore

/// `folio note edit`: changes one Note's body — the whole of it, an addition at the end, or an exact replacement —
/// in one coordinated write that can be guarded by `--if-match`. A point command: no sync unless addressed by Title
/// alone. Never makes a Conflict copy; whether someone else changed the Note is decided by `--if-match` only.
///
/// Named `…Command` because FolioCore's `NoteEdit` is the change it applies (like `BookImportCommand`).
struct NoteEditCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "edit",
        abstract: "Change a Note's body: replace it, append to it, or replace one exact passage.",
        discussion: """
            Give exactly one of --body / --body-stdin (the whole body), --append / --append-stdin (added at the end \
            on a line of its own: a newline is added before the text if the body doesn't end with one, and after it \
            if the text doesn't), or --replace <old> --with <new> (<old> must occur exactly once in the body, or use \
            --replace-all). Front matter on disk is kept byte for byte; the new body must not start with front matter.

            Pass the revision from 'folio note get' as --if-match: if the file changed since, nothing is written and \
            the command fails with revision_mismatch (exit 4). --dry-run does every check and prints the resulting \
            body and revision without writing.
            """)

    @OptionGroup var global: GlobalOptions
    @OptionGroup var address: NoteAddressOptions
    @OptionGroup var body: NoteBodyOptions

    @Option(parsing: .unconditional, help: ArgumentHelp("Add this text at the end of the body, on a line of its own (newlines are added around it as needed).", valueName: "text"))
    var append: String?

    @Flag(name: .customLong("append-stdin"), help: "Like --append, reading the text from standard input.")
    var appendStdin = false

    @Option(parsing: .unconditional, help: ArgumentHelp("Replace this exact text in the body (with --with).", valueName: "old"))
    var replace: String?

    @Option(name: .customLong("with"), parsing: .unconditional, help: ArgumentHelp("The replacement for --replace.", valueName: "new"))
    var replacement: String?

    @Flag(name: .customLong("replace-all"), help: "With --replace: replace every occurrence instead of requiring one.")
    var replaceAll = false

    @Option(name: .customLong("if-match"), help: ArgumentHelp(
        "Only write if the Note's revision is still this one (from 'folio note get').", valueName: "revision"))
    var ifMatch: String?

    @Flag(name: .customLong("dry-run"), help: "Check and show the result without writing anything.")
    var dryRun = false

    func validate() throws {
        let modes = [body.isGiven, append != nil, appendStdin, replace != nil].filter { $0 }.count
        guard modes == 1 else {
            throw ValidationError(
                "Give exactly one of --body, --body-stdin, --append, --append-stdin or --replace <old> --with <new>.")
        }
        if body.bodyStdin && appendStdin { throw ValidationError("Only one option can read standard input.") }
        if (replace != nil) != (replacement != nil) { throw ValidationError("--replace and --with go together.") }
        if replaceAll && replace == nil { throw ValidationError("--replace-all needs --replace <old> --with <new>.") }
    }

    func run() throws {
        let session = try global.openVault()
        let id = try address.locate(in: session)
        let result = try session.vault.edit(id, change(), expectedRevision: ifMatch, dryRun: dryRun)
        var payload = Result(note: NoteRevisionPayload(result), dryRun: dryRun)
        if dryRun { payload.content = result.body }
        try global.output.emit(payload) {
            dryRun
                ? "Dry run: \(id.path) would become (revision \(result.revision)):\n\(result.body)"
                : "Edited \(id.path)\nrevision \(result.revision)"
        }
    }

    private func change() -> NoteEdit {
        if let text = body.text() { return .write(text) }
        if let append { return .appendLine(append) }
        if appendStdin { return .appendLine(StandardInput.readAll()) }
        return .replace(replace ?? "", with: replacement ?? "", all: replaceAll)
    }

    /// The edited Note and its new `revision`, plus `dryRun`; a dry run adds the resulting body as `content`.
    struct Result: Encodable {
        let note: NoteRevisionPayload
        let dryRun: Bool
        var content: String?

        private enum CodingKeys: String, CodingKey { case dryRun, content }

        func encode(to encoder: any Encoder) throws {
            try note.encode(to: encoder)
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(dryRun, forKey: .dryRun)
            try c.encodeIfPresent(content, forKey: .content)
        }
    }
}
