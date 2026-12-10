import Foundation
import FolioCore

/// Shared bits of the human-readable output (JSON output never uses these).
enum HumanFormat {
    /// `2026-11-04 17:00`, in the local time zone.
    static func date(_ date: Date) -> String {
        date.formatted(Date.VerbatimFormatStyle(
            format: "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)",
            timeZone: .current, calendar: Calendar(identifier: .gregorian)))
    }

    /// One Note per line: `* Title  Notebook  2026-11-04 17:00  Notebooks/…/Title.md` (`*` = Pinned).
    static func noteLine(_ note: NotePayload) -> String {
        "\(note.pinned ? "*" : " ") \(note.title)  \(note.notebook ?? "-")  \(date(note.modified))  \(note.id)"
    }

    /// One Book per line: `* Title — Author  Books/x.pdf  id` (`*` = Finished).
    static func bookLine(_ book: BookPayload) -> String {
        "\(book.finished ? "*" : " ") \(titleAndAuthor(book))  \(book.path)  \(book.id)"
    }

    /// `Title — Author`, or just `Title` when the Book has no author.
    static func titleAndAuthor(_ book: BookPayload) -> String {
        book.title + (book.author.map { " — \($0)" } ?? "")
    }

    /// One Trash item per line: `2026-11-04 17:00  note  Notebooks/工作/周报.md  <id>`.
    static func trashLine(_ item: TrashItemPayload) -> String {
        "\(date(item.deletedAt))  \(item.kind)  \(item.originalPath)  \(item.id)"
    }
}
