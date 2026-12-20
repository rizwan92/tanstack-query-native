import Foundation

/// One part of a query key: a string, number, boolean, null, list or map.
/// Map parts compare by content; their key order does not matter.
public enum QueryKeyPart: Hashable, Sendable {
    /// A string part, e.g. `"activity"`.
    case string(String)
    /// An integer part, e.g. `42`.
    case int(Int)
    /// A floating-point part.
    case double(Double)
    /// A boolean part.
    case bool(Bool)
    /// A null part.
    case null
    /// A nested list of parts.
    case list([QueryKeyPart])
    /// A map of string to parts, e.g. `["page": 2, "sort": "new"]`.
    case map([String: QueryKeyPart])

    /// Creates a part from any convertible value (`String`, `Int`, `Double`, `Bool`, `UUID`, optionals of these).
    public init(_ value: some QueryKeyPartConvertible) {
        self = value.queryKeyPart
    }
}

extension QueryKeyPart: ExpressibleByStringLiteral {
    /// Creates a `.string` part from a string literal.
    public init(stringLiteral value: String) { self = .string(value) }
}

extension QueryKeyPart: ExpressibleByIntegerLiteral {
    /// Creates an `.int` part from an integer literal.
    public init(integerLiteral value: Int) { self = .int(value) }
}

extension QueryKeyPart: ExpressibleByFloatLiteral {
    /// Creates a `.double` part from a float literal.
    public init(floatLiteral value: Double) { self = .double(value) }
}

extension QueryKeyPart: ExpressibleByBooleanLiteral {
    /// Creates a `.bool` part from a boolean literal.
    public init(booleanLiteral value: Bool) { self = .bool(value) }
}

extension QueryKeyPart: ExpressibleByNilLiteral {
    /// Creates a `.null` part from `nil`.
    public init(nilLiteral: ()) { self = .null }
}

extension QueryKeyPart: ExpressibleByArrayLiteral {
    /// Creates a `.list` part from an array literal.
    public init(arrayLiteral elements: QueryKeyPart...) { self = .list(elements) }
}

extension QueryKeyPart: ExpressibleByDictionaryLiteral {
    /// Creates a `.map` part from a dictionary literal.
    public init(dictionaryLiteral elements: (String, QueryKeyPart)...) {
        self = .map(Dictionary(elements, uniquingKeysWith: { _, last in last }))
    }
}

extension QueryKeyPart {
    /// True when `filter` is a deep partial match of this part (D18): equal parts match; a filter list
    /// matches a list that starts with parts matching it; a filter map matches a map holding a matching
    /// value for every filter entry. Anything else (`null` against a value, a list against a map) does not match.
    public func partiallyMatches(_ filter: QueryKeyPart) -> Bool {
        if self == filter { return true }
        switch (self, filter) {
        case let (.list(own), .list(wanted)):
            guard wanted.count <= own.count else { return false }
            return zip(own, wanted).allSatisfy { $0.partiallyMatches($1) }
        case let (.map(own), .map(wanted)):
            return wanted.allSatisfy { key, value in own[key]?.partiallyMatches(value) ?? false }
        default:
            return false
        }
    }
}

extension QueryKeyPart {
    /// A stable, compact JSON-like string of the part; map keys are sorted (W2-14).
    public var hash: String {
        switch self {
        case .string(let s): QueryKeyPart.quote(s)
        case .int(let i): "\(i)"
        case .double(let d): d == 0 ? "0.0" : "\(d)"
        case .bool(let b): "\(b)"
        case .null: "null"
        case .list(let parts): "[" + parts.map(\.hash).joined(separator: ",") + "]"
        case .map(let map):
            "{" + map.keys.sorted().map { QueryKeyPart.quote($0) + ":" + map[$0]!.hash }.joined(separator: ",") + "}"
        }
    }

    private static func quote(_ s: String) -> String {
        var out = "\""
        for scalar in s.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default:
                if scalar.value < 0x20 {
                    out += String(format: "\\u%04x", scalar.value)
                } else {
                    out.unicodeScalars.append(scalar)
                }
            }
        }
        return out + "\""
    }
}

extension QueryKeyPart: CustomStringConvertible {
    /// A JSON-like rendering of the part.
    public var description: String {
        switch self {
        case .string(let s): "\"\(s)\""
        case .int(let i): "\(i)"
        case .double(let d): "\(d)"
        case .bool(let b): "\(b)"
        case .null: "null"
        case .list(let parts): "[" + parts.map(\.description).joined(separator: ", ") + "]"
        case .map(let map):
            "{" + map.keys.sorted().map { "\"\($0)\": \(map[$0]!.description)" }.joined(separator: ", ") + "}"
        }
    }
}

/// A value that can be used as a part of a query key.
public protocol QueryKeyPartConvertible: Sendable {
    /// The key part for this value.
    var queryKeyPart: QueryKeyPart { get }
}

extension QueryKeyPart: QueryKeyPartConvertible {
    /// Returns itself.
    public var queryKeyPart: QueryKeyPart { self }
}

extension String: QueryKeyPartConvertible {
    /// A `.string` part.
    public var queryKeyPart: QueryKeyPart { .string(self) }
}

extension Int: QueryKeyPartConvertible {
    /// An `.int` part.
    public var queryKeyPart: QueryKeyPart { .int(self) }
}

extension Double: QueryKeyPartConvertible {
    /// A `.double` part.
    public var queryKeyPart: QueryKeyPart { .double(self) }
}

extension Bool: QueryKeyPartConvertible {
    /// A `.bool` part.
    public var queryKeyPart: QueryKeyPart { .bool(self) }
}

extension UUID: QueryKeyPartConvertible {
    /// A `.string` part with the UUID string.
    public var queryKeyPart: QueryKeyPart { .string(uuidString) }
}

extension Optional: QueryKeyPartConvertible where Wrapped: QueryKeyPartConvertible {
    /// The wrapped part, or `.null`.
    public var queryKeyPart: QueryKeyPart { self?.queryKeyPart ?? .null }
}

/// The name of one cache entry: an ordered list of parts, e.g. `["activity", 42]`.
public struct QueryKey: Hashable, Sendable, ExpressibleByArrayLiteral, CustomStringConvertible {
    /// The parts, in order.
    public var parts: [QueryKeyPart]

    /// Creates a key from parts.
    public init(_ parts: [QueryKeyPart]) {
        self.parts = parts
    }

    /// Creates a key from convertible values: `QueryKey("activity", id)`.
    public init(_ parts: any QueryKeyPartConvertible...) {
        self.parts = parts.map(\.queryKeyPart)
    }

    /// Creates a key from an array literal: `["activity", 42]`.
    public init(arrayLiteral elements: QueryKeyPart...) {
        self.parts = elements
    }

    /// True when the filter key `prefix` matches this key (D18, a deep partial match): each filter part
    /// matches the part at the same position, so `["a"]` matches `["a", 1]`; a map part matches when every
    /// entry of the filter map matches (`[["b": 1]]` matches `[["a": 0, "b": 1]]`); lists match element by element.
    public func starts(with prefix: QueryKey) -> Bool {
        QueryKeyPart.list(parts).partiallyMatches(.list(prefix.parts))
    }

    /// Returns a new key with `part` appended.
    public func appending(_ part: some QueryKeyPartConvertible) -> QueryKey {
        QueryKey(parts + [part.queryKeyPart])
    }

    /// The default query hash (W2-14): a stable JSON-like string, e.g. `["todos",{"page":1}]`.
    /// Equal keys have equal hashes; map key order does not matter.
    public var hash: String {
        "[" + parts.map(\.hash).joined(separator: ",") + "]"
    }

    /// A JSON-like rendering of the key.
    public var description: String {
        "[" + parts.map(\.description).joined(separator: ", ") + "]"
    }
}
