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
}
