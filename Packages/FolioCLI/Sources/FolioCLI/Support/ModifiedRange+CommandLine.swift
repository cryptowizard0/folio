import Foundation
import FolioCore

/// How the command line writes an end of a `ModifiedRange` (`--modified-since`, `--modified-before`).
extension ModifiedRange {
    /// One end of a range as written on the command line, or `nil` if `text` is neither form:
    ///
    /// - a relative duration, a whole number followed by `h` (hours), `d` (days) or `w` (weeks): that long before
    ///   `clock.now()` (`12h`, `7d`, `2w`);
    /// - a date `YYYY-MM-DD`: midnight at the start of that day in `clock.timeZone`.
    static func bound(_ text: String, clock: VaultClock) -> Date? {
        relativeBound(text, now: clock.now()) ?? dateBound(text, timeZone: clock.timeZone)
    }

    private static func relativeBound(_ text: String, now: Date) -> Date? {
        guard let unit = text.last, let count = Int(text.dropLast()), count >= 0,
              text.dropLast().allSatisfy(\.isASCIIDigit) else { return nil }
        let hour: TimeInterval = 60 * 60
        let seconds: TimeInterval
        switch unit {
        case "h": seconds = hour
        case "d": seconds = 24 * hour
        case "w": seconds = 7 * 24 * hour
        default: return nil
        }
        return now.addingTimeInterval(-Double(count) * seconds)
    }

    private static func dateBound(_ text: String, timeZone: TimeZone) -> Date? {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, zip(parts, [4, 2, 2]).allSatisfy({ $0.count == $1 && $0.allSatisfy(\.isASCIIDigit) }),
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let components = DateComponents(year: year, month: month, day: day)
        // Rejects days that don't exist (2026-02-30) instead of rolling them over.
        guard components.isValidDate(in: calendar) else { return nil }
        return calendar.date(from: components).map { calendar.startOfDay(for: $0) }
    }
}

private extension Character {
    var isASCIIDigit: Bool { isASCII && isNumber }
}
