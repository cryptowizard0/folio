import Foundation

/// The text the sidebar sends. The note goes in the system prompt, so the user messages are exactly what the user
/// asked for and the system prompt stays the same for the whole conversation (prompt caching).
enum Prompt {
    static let selectionStart = "<<<SELECTION>>>"
    static let selectionEnd = "<<<END SELECTION>>>"

    static let languageRules = """
        Reply language:
        - When the user writes their own question, reply in the language of that question.
        - For the app's fixed requests (summarize the note, explain the selected text), reply in the main language \
        of the note body.
        """

    static let summarize = "Summarize this note. Reply in the main language of the note body."

    static func explain(_ selected: String) -> String {
        """
        Explain the selected text in the context of the note. Reply in the main language of the note body.

        \(selectionStart)\(selected)\(selectionEnd)
        """
    }

    /// The whole note, with the selection marked when there is one.
    static func system(for note: NoteContext, marking selection: NSRange?) -> String {
        var body = note.body
        var markers = ""
        if let selection, let range = Range(selection, in: body) {
            body = body[..<range.lowerBound] + selectionStart + body[range] + selectionEnd + body[range.upperBound...]
            markers = "\nIn the note body, the text the user selected is wrapped in \(selectionStart) and "
                + "\(selectionEnd).\n"
        }
        if body.allSatisfy(\.isWhitespace) { body = "(The note body is empty.)" }
        return """
            You are the assistant in Folio, a notes app. The user is looking at one of their notes, shown below. \
            Answer using the note as context. You can't change the note.

            \(languageRules)
            \(markers)
            <note>
            \(header(note.title, note.notebook))

            \(body)
            </note>
            """
    }

    /// The fallback when the whole note doesn't fit: only the title and the selected text.
    static func system(forSelection selected: String, of title: String, in notebook: String?) -> String {
        """
        You are the assistant in Folio, a notes app. The user selected some text in one of their notes. The note is \
        too long to include, so only its title and the selected text are shown below. You can't change the note.

        \(languageRules)

        <note>
        \(header(title, notebook))

        \(selectionStart)\(selected)\(selectionEnd)
        </note>
        """
    }

    private static func header(_ title: String, _ notebook: String?) -> String {
        "Title: \(title)" + (notebook.map { "\nNotebook: \($0)" } ?? "")
    }
}
