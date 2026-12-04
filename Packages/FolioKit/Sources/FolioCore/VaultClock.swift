import Foundation

/// Where the Vault gets "now" from: Untitled note names, conflict times and Trash expiry.
/// Inject a fixed or controllable clock in tests; use `.system` in the app.
public struct VaultClock: Sendable {
    public let timeZone: TimeZone
    private let nowProvider: @Sendable () -> Date

    public init(timeZone: TimeZone = .current, now: @escaping @Sendable () -> Date) {
        self.timeZone = timeZone
        self.nowProvider = now
    }

    public func now() -> Date { nowProvider() }

    public static var system: VaultClock { VaultClock { Date() } }

    /// The time `date` (default: now) written in `format`, in the clock's time zone, for use in file names.
    func timestamp(_ format: Timestamp, of date: Date? = nil) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = format.rawValue
        return formatter.string(from: date ?? now())
    }
}

/// The timestamp formats the Vault puts into file names (no `:`, which file names can't hold).
enum Timestamp: String {
    /// `2026-12-04 15.30`: Untitled note and Conflict copy Titles.
    case minute = "yyyy-MM-dd HH.mm"
    /// `20261204-153000`: Trash item folders and Attachment files.
    case second = "yyyyMMdd-HHmmss"
}
