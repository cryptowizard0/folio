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
}
