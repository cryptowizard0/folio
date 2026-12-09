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
}
