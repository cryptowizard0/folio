import ArgumentParser
import Foundation

/// `--body <text>` | `--body-stdin`: a whole Note body, given inline or read from standard input (which avoids the
/// shell's quoting of backticks, `$` and quotes). Shared by `note create` and `note edit`.
struct NoteBodyOptions: ParsableArguments {
    @Option(parsing: .unconditional, help: ArgumentHelp("The whole body, as Markdown (no front matter).", valueName: "text"))
    var body: String?

    @Flag(name: .customLong("body-stdin"), help: "Read the whole body from standard input.")
    var bodyStdin = false

    func validate() throws {
        if body != nil && bodyStdin { throw ValidationError("Use either --body or --body-stdin, not both.") }
    }

    var isGiven: Bool { body != nil || bodyStdin }

    /// The body given, reading standard input to its end for `--body-stdin`; `nil` if neither was given.
    func text() -> String? {
        if bodyStdin { return StandardInput.readAll() }
        return body
    }
}

enum StandardInput {
    /// Everything on standard input, as UTF-8.
    static func readAll() -> String {
        String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)
    }
}
