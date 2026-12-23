import Foundation

// MARK: - Codable bridging
//
// `JSONValue` is `Codable` (see JSONValue.swift). These helpers bridge
// between `JSONValue` and *any* `Encodable`/`Decodable` type, so a model
// can be turned into a value, patched, and turned back. The bridge goes
// through JSON text: an `Encodable` is encoded with a `JSONEncoder`, the
// text is parsed into a `JSONValue`, and a `JSONValue` is serialized and
// decoded with a `JSONDecoder`.
//
// The encoder and decoder are injectable so callers can configure a date
// strategy (or any other strategy) on both sides.

extension JSONValue {
    /// Create a `JSONValue` from any `Encodable` value.
    ///
    /// The value is encoded with `encoder` (a default `JSONEncoder` if
    /// none is given) and the resulting JSON text is parsed.
    public init<T: Encodable>(encodable value: T,
                              encoder: JSONEncoder = JSONEncoder()) throws {
        let data = try encoder.encode(value)
        self = try JSONParser.parse(data).withoutFoundationDigits()
    }

    /// Decode this `JSONValue` into any `Decodable` type.
    ///
    /// The value is serialized to JSON text and decoded with `decoder`
    /// (a default `JSONDecoder` if none is given).
    public func decode<T: Decodable>(decoder: JSONDecoder = JSONDecoder()) throws -> T {
        let data = JSONSerializer.serializeData(self)
        return try decoder.decode(T.self, from: data)
    }
}

// MARK: - Numbers written by Foundation

extension JSONNumber {
    /// The plain `Double`, when these are the 17 digits that Foundation on
    /// older Apple systems writes for it: `1.1` as `1.1000000000000001`.
    /// The parser keeps every digit, and would make that a number other than
    /// `1.1`. A `Decimal` with other digits keeps them.
    func withoutFoundationDigits() -> JSONNumber {
        guard let double = doubleValue else { return self }
        let plain = JSONNumber(double: double)
        guard self != plain, let written = JSONNumber(text: String(format: "%.17g", double)) else { return self }
        return self == written ? plain : self
    }
}

extension JSONValue {
    fileprivate func withoutFoundationDigits() -> JSONValue {
        switch self {
        case .number(let number): return .number(number.withoutFoundationDigits())
        case .array(let elements): return .array(elements.map { $0.withoutFoundationDigits() })
        case .object(let members): return .object(members.map { JSONMember(key: $0.key, value: $0.value.withoutFoundationDigits()) })
        case .null, .bool, .string: return self
        }
    }
}

// MARK: - Convenience on Encodable / Decodable

extension Encodable {
    /// Turn this `Encodable` value into a `JSONValue`.
    public func asJSONValue(encoder: JSONEncoder = JSONEncoder()) throws -> JSONValue {
        try JSONValue(encodable: self, encoder: encoder)
    }
}

extension Decodable {
    /// Decode a `JSONValue` into a value of this `Decodable` type.
    public static func fromJSONValue(_ value: JSONValue,
                                     decoder: JSONDecoder = JSONDecoder()) throws -> Self {
        try value.decode(decoder: decoder)
    }
}
