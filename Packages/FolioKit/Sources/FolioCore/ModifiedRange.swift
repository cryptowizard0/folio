import Foundation

/// Which modification times a Note list keeps: `since <= modified < before` (left-closed, right-open). Either end may
/// be open. `modified` is the Note file's modification time as indexed; pinning a Note doesn't change it.
public struct ModifiedRange: Hashable, Sendable {
    public var since: Date?
    public var before: Date?

    /// Every modification time.
    public static let any = ModifiedRange()

    public init(since: Date? = nil, before: Date? = nil) {
        self.since = since
        self.before = before
    }

    public func contains(_ date: Date) -> Bool {
        if let since, date < since { return false }
        if let before, date >= before { return false }
        return true
    }

    /// Whether no time lies in the range: both ends are given and `since` isn't earlier than `before`.
    public var isEmpty: Bool {
        guard let since, let before else { return false }
        return since >= before
    }

    /// One end of a range as written on the command line, or `nil` if `text` is neither form:
    ///
    /// - a relative duration, a whole number followed by `h` (hours), `d` (days) or `w` (weeks): that long before
    ///   `clock.now()` (`12h`, `7d`, `2w`);
    /// - a date `YYYY-MM-DD`: midnight at the start of that day in `clock.timeZone`.
    public static func bound(_ text: String, clock: VaultClock) -> Date? {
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
