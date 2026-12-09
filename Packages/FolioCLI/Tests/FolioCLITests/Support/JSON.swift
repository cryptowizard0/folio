import Foundation

/// A parsed JSON value, for asserting on `folio --json` output without declaring a type per command.
/// Subscripts never trap: a missing key or index gives `.missing`, which compares unequal to everything else.
///
///     let j = try r.json()
///     #expect(j["notes"].count == 2)
///     #expect(j["notes"][0]["title"] == "周报")
///     #expect(j["notes"].array.map(\.["title"].string) == ["周报", "日记"])
enum JSON: Equatable, CustomStringConvertible {
    case object([String: JSON])
    case array([JSON])
    case string(String)
    case number(Double)
    case bool(Bool)
    case null
    /// What a subscript returns for a key or index that isn't there.
    case missing

    init(parsing text: String) throws {
        let object = try JSONSerialization.jsonObject(with: Data(text.utf8), options: [.fragmentsAllowed])
        self.init(any: object)
    }

    init(any value: Any) {
        switch value {
        case let dictionary as [String: Any]: self = .object(dictionary.mapValues(JSON.init(any:)))
        case let array as [Any]: self = .array(array.map(JSON.init(any:)))
        case let string as String: self = .string(string)
        case let number as NSNumber:
            self = CFGetTypeID(number) == CFBooleanGetTypeID() ? .bool(number.boolValue) : .number(number.doubleValue)
        default: self = .null
        }
    }

    subscript(key: String) -> JSON {
        if case .object(let dictionary) = self { return dictionary[key] ?? .missing }
        return .missing
    }

    subscript(index: Int) -> JSON {
        if case .array(let array) = self, array.indices.contains(index) { return array[index] }
        return .missing
    }

    var string: String? { if case .string(let s) = self { s } else { nil } }
    var int: Int? { if case .number(let n) = self { Int(exactly: n) } else { nil } }
    var double: Double? { if case .number(let n) = self { n } else { nil } }
    var bool: Bool? { if case .bool(let b) = self { b } else { nil } }
    var array: [JSON] { if case .array(let a) = self { a } else { [] } }
    var keys: Set<String> { if case .object(let o) = self { Set(o.keys) } else { [] } }
    /// The number of elements of an array (or keys of an object); 0 otherwise.
    var count: Int {
        switch self {
        case .array(let a): a.count
        case .object(let o): o.count
        default: 0
        }
    }
    var isNull: Bool { self == .null }

    var description: String {
        switch self {
        case .object(let o): "{" + o.sorted { $0.key < $1.key }.map { "\"\($0.key)\": \($0.value)" }.joined(separator: ", ") + "}"
        case .array(let a): "[" + a.map(\.description).joined(separator: ", ") + "]"
        case .string(let s): "\"\(s)\""
        case .number(let n): n.rounded() == n ? String(Int(n)) : String(n)
        case .bool(let b): String(b)
        case .null: "null"
        case .missing: "<missing>"
        }
    }
}

extension JSON: ExpressibleByStringLiteral, ExpressibleByIntegerLiteral, ExpressibleByBooleanLiteral {
    init(stringLiteral value: String) { self = .string(value) }
    init(integerLiteral value: Int) { self = .number(Double(value)) }
    init(booleanLiteral value: Bool) { self = .bool(value) }
}
