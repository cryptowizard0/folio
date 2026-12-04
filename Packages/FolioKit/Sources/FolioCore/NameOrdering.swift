import Foundation

/// Name ordering used for Notebooks (and title sorting): CLDR Chinese collation, so Han sorts by
/// pinyin regardless of the system locale; digits compare numerically; Han before Latin.
enum NameOrdering {
    private static let locale = Locale(identifier: "zh_Hans_CN")

    static func areInIncreasingOrder(_ a: String, _ b: String) -> Bool {
        a.compare(b, options: [.caseInsensitive, .numeric, .widthInsensitive], range: nil, locale: locale)
            == .orderedAscending
    }
}
