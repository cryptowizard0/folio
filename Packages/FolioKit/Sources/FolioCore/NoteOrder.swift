import Foundation

/// How a Note list is sorted. Pinned Notes always come first; this orders each group.
/// The app keeps the choice in local preferences (one setting for every list).
public enum NoteOrder: String, CaseIterable, Sendable, Codable {
    /// Most recently modified first.
    case modified
    /// By Title: Chinese by pinyin, digits numerically (the same ordering as Notebooks).
    case title

    /// Sorts Notes that arrive newest-first from the index.
    func sort(_ notes: [Note]) -> [Note] {
        switch self {
        case .modified:
            return notes
        case .title:
            return notes.sorted { a, b in
                if a.title != b.title { return NameOrdering.areInIncreasingOrder(a.title, b.title) }
                return a.id < b.id
            }
        }
    }
}
