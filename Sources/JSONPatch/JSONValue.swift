import Foundation

/// A single member of a JSON object, preserving key order.
public struct JSONMember: Equatable, Hashable, Sendable {
    public let key: String
    public let value: JSONValue

    /// Members are equal when their keys have the same code points and
    /// their values are equal (keys are not compared by canonical
    /// equivalence).
    public static func == (lhs: JSONMember, rhs: JSONMember) -> Bool {
        jsonStringsEqual(lhs.key, rhs.key) && lhs.value == rhs.value
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(ScalarKey(key))
        hasher.combine(value)
    }

    public init(key: String, value: JSONValue) {
        self.key = key
        self.value = value
    }
}

/// A JSON value, independent of any platform JSON type.
///
/// Numbers keep integers and decimals apart (see `docs/decisions/0002`).
/// Object key order is preserved in insertion order.
public enum JSONValue: Equatable, Hashable, Sendable {
    case null
    case bool(Bool)
    case number(JSONNumber)
    case string(String)
    case array([JSONValue])
    case object([JSONMember])

    /// A convenience initializer for building values.
    public init() {
        self = .null
    }

    // MARK: - Typed accessors

    public var isNull: Bool { if case .null = self { return true }; return false }
    public var isBool: Bool { if case .bool = self { return true }; return false }
    public var isNumber: Bool { if case .number = self { return true }; return false }
    public var isString: Bool { if case .string = self { return true }; return false }
    public var isArray: Bool { if case .array = self { return true }; return false }
    public var isObject: Bool { if case .object = self { return true }; return false }

    public var boolValue: Bool? { if case .bool(let v) = self { return v }; return nil }
    public var numberValue: JSONNumber? { if case .number(let v) = self { return v }; return nil }
    public var stringValue: String? { if case .string(let v) = self { return v }; return nil }
    public var arrayValue: [JSONValue]? { if case .array(let v) = self { return v }; return nil }

    /// The object's members in insertion order.
    public var objectValue: [JSONMember]? {
        if case .object(let v) = self { return v }; return nil
    }

    /// Look up an object member by key.
    public func member(_ key: String) -> JSONValue? {
        guard case .object(let entries) = self else { return nil }
        return entries.first(where: { jsonStringsEqual($0.key, key) })?.value
    }
}

// MARK: - Equality (RFC 6902 section 4.6)

extension JSONValue {
    /// Two JSON values are equal as defined by RFC 6902 section 4.6:
    /// numbers are compared by value (so `123` equals `123.0`), and
    /// object members are compared without regard to order.
    public static func == (lhs: JSONValue, rhs: JSONValue) -> Bool {
        switch (lhs, rhs) {
        case (.null, .null):
            return true
        case (.bool(let a), .bool(let b)):
            return a == b
        case (.number(let a), .number(let b)):
            return a == b
        case (.string(let a), .string(let b)):
            return jsonStringsEqual(a, b)
        case (.array(let a), .array(let b)):
            guard a.count == b.count else { return false }
            for i in a.indices where a[i] != b[i] { return false }
            return true
        case (.object(let a), .object(let b)):
            guard a.count == b.count else { return false }
            if a.count <= 8 {
                for m in a {
                    guard let other = b.first(where: { jsonStringsEqual($0.key, m.key) }) else { return false }
                    if m.value != other.value { return false }
                }
                return true
            }
            var index: [ScalarKey: Int] = [:]
            index.reserveCapacity(b.count)
            for (i, m) in b.enumerated() where index[ScalarKey(m.key)] == nil {
                index[ScalarKey(m.key)] = i
            }
            for m in a {
                guard let i = index[ScalarKey(m.key)] else { return false }
                if m.value != b[i].value { return false }
            }
            return true
        default:
            return false
        }
    }

    /// Hash consistent with `==`: the hashes of object members are
    /// combined order-independently, and numbers are hashed by value.
    public func hash(into hasher: inout Hasher) {
        switch self {
        case .null:
            hasher.combine(0)
        case .bool(let b):
            hasher.combine(1)
            hasher.combine(b)
        case .number(let n):
            hasher.combine(2)
            hasher.combine(n)
        case .string(let s):
            hasher.combine(3)
            hasher.combine(ScalarKey(s))
        case .array(let a):
            hasher.combine(4)
            for e in a { hasher.combine(e) }
        case .object(let entries):
            hasher.combine(5)
            // Order-independent: sum the hashes of the members.
            var sum = 0
            for e in entries {
                var h = Hasher()
                h.combine(ScalarKey(e.key))
                h.combine(e.value)
                sum = sum &+ h.finalize()
            }
            hasher.combine(sum)
            hasher.combine(entries.count)
        }
    }
}

// MARK: - Codable

extension JSONValue: Codable {
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let b = try? container.decode(Bool.self) {
            self = .bool(b)
        } else if let n = try? Self.decodeNumber(from: container) {
            self = .number(n)
        } else if let s = try? container.decode(String.self) {
            self = .string(s)
        } else if let a = try? container.decode([JSONValue].self) {
            self = .array(a)
        } else if let o = try? container.decode([String: JSONValue].self) {
            // Rebuild in a stable order (sorted by key) since the
            // dictionary loses insertion order.
            self = .object(o.sorted { $0.key < $1.key }.map { JSONMember(key: $0.key, value: $0.value) })
        } else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Value is not a valid JSON value."
            )
        }
    }

    /// Decode a number, keeping integers and decimals apart. An integer
    /// of 64 bits, signed or not, is exact; anything else is a `Double`,
    /// which is what decoders offer. (`JSONParser` keeps every digit.)
    private static func decodeNumber(from container: SingleValueDecodingContainer) throws -> JSONNumber {
        if let i = try? container.decode(Int64.self) {
            return JSONNumber(int: i)
        }
        if let u = try? container.decode(UInt64.self), let number = JSONNumber(text: String(u)) {
            return number
        }
        if let d = try? container.decode(Double.self) {
            return JSONNumber(double: d)
        }
        throw DecodingError.dataCorruptedError(
            in: container,
            debugDescription: "Value is not a valid JSON number."
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null:
            try container.encodeNil()
        case .bool(let b):
            try container.encode(b)
        case .number(let n):
            switch n.kind {
            case .int(let i):
                try container.encode(i)
            case .double(let d):
                if let u = UInt64(n.text) { try container.encode(u) } else { try container.encode(d) }
            }
        case .string(let s):
            try container.encode(s)
        case .array(let a):
            try container.encode(a)
        case .object(let entries):
            // A dictionary, not a keyed container: a key strategy of the
            // encoder is for the names of Swift properties, not for data.
            // The first of two equal keys counts, as in `member(_:)`.
            try container.encode(Dictionary(entries.map { ($0.key, $0.value) }, uniquingKeysWith: { first, _ in first }))
        }
    }

    /// A `KeyedContainer` key that carries an arbitrary string. The package
    /// itself no longer uses it.
    public struct KeyCoding: CodingKey {
        public let stringValue: String
        public var intValue: Int? { nil }
        public init(stringValue: String) { self.stringValue = stringValue }
        public init?(intValue: Int) { return nil }
    }
}
