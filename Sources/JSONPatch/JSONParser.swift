import Foundation

/// Errors thrown while parsing JSON text.
public struct JSONParseError: Error, CustomStringConvertible, Equatable, Sendable {
    public let message: String
    public let position: Int
    public init(message: String, position: Int) {
        self.message = message
        self.position = position
    }
    public var description: String { "\(message) at byte \(position)" }
}

/// A strict JSON parser producing `JSONValue`.
///
/// The parser reads UTF-8 bytes directly so it can reject invalid UTF-8
/// (a requirement of the JSONTestSuite `n_` cases) and enforce the exact
/// RFC 8259 grammar.
public struct JSONParser: Sendable {
    let bytes: [UInt8]
    var index: Int = 0
    private var depth: Int = 0
    private let allowDuplicateKeys: Bool
    private let maxDepth: Int

    /// The default maximum nesting depth. The deepest valid case in the
    /// JSONTestSuite is 500; 100,000 (an `n_` case) must be rejected.
    /// A limit of 1000 sits comfortably between the two and keeps the
    /// recursive parser from overflowing the stack on pathological input.
    /// Callers can pass a different `maxDepth` to `parse`. Everything
    /// else in the module that recurses (equality, hashing, the
    /// serializer, diff) works on values this parser produced, values
    /// `JSONPatch.apply` produced (it enforces the same limit), or values
    /// the caller built.
    public static let defaultMaxDepth = 1000

    private init(_ bytes: [UInt8], allowDuplicateKeys: Bool = false, maxDepth: Int = JSONParser.defaultMaxDepth) {
        self.bytes = bytes
        self.allowDuplicateKeys = allowDuplicateKeys
        self.maxDepth = maxDepth
    }

    /// Parse a single top-level JSON value from `text`.
    ///
    /// Containers nested deeper than `maxDepth` throw a `JSONParseError`
    /// instead of exhausting the stack.
    public static func parse(_ text: String, maxDepth: Int = JSONParser.defaultMaxDepth) throws -> JSONValue {
        var parser = JSONParser(Array(text.utf8), maxDepth: maxDepth)
        let value = try parser.parseValue()
        parser.skipWhitespace()
        guard parser.index == parser.bytes.count else {
            throw JSONParseError(message: "trailing data", position: parser.index)
        }
        return value
    }

    /// Parse a single top-level JSON value from `data`.
    public static func parse(_ data: Data, maxDepth: Int = JSONParser.defaultMaxDepth) throws -> JSONValue {
        var parser = JSONParser(Array(data), maxDepth: maxDepth)
        let value = try parser.parseValue()
        parser.skipWhitespace()
        guard parser.index == parser.bytes.count else {
            throw JSONParseError(message: "trailing data", position: parser.index)
        }
        return value
    }

    /// Parse a single top-level JSON value from `data`, tolerating
    /// duplicate object keys (a later key wins). Used only to load the
    /// vendored conformance fixtures, some of which are intentionally
    /// malformed (duplicate `op` members) so that the *patch* — not the
    /// parser — is what rejects them. The public `parse` stays strict.
    static func parseLenient(_ data: Data) throws -> JSONValue {
        var parser = JSONParser(Array(data), allowDuplicateKeys: true)
        let value = try parser.parseValue()
        parser.skipWhitespace()
        guard parser.index == parser.bytes.count else {
            throw JSONParseError(message: "trailing data", position: parser.index)
        }
        return value
    }

    // MARK: - Value dispatch

    /// Enter a container (object or array), enforcing the depth limit.
    private mutating func enterContainer() throws {
        depth += 1
        if depth > maxDepth {
            throw JSONParseError(message: "nesting too deep", position: index)
        }
    }

    private mutating func parseValue() throws -> JSONValue {
        skipWhitespace()
        guard index < bytes.count else {
            throw JSONParseError(message: "unexpected end of input", position: index)
        }
        switch bytes[index] {
        case UInt8(ascii: "{"): return try parseObject()
        case UInt8(ascii: "["): return try parseArray()
        case UInt8(ascii: "\""): return .string(try parseString())
        case UInt8(ascii: "t"): return try parseLiteral("true", value: .bool(true))
        case UInt8(ascii: "f"): return try parseLiteral("false", value: .bool(false))
        case UInt8(ascii: "n"): return try parseLiteral("null", value: .null)
        default: return try parseNumber()
        }
    }

    private mutating func parseLiteral(_ literal: String, value: JSONValue) throws -> JSONValue {
        let litBytes = Array(literal.utf8)
        let start = index
        let end = start + litBytes.count
        guard end <= bytes.count else {
            throw JSONParseError(message: "unexpected end of input", position: index)
        }
        for (offset, expected) in litBytes.enumerated() where bytes[start + offset] != expected {
            throw JSONParseError(message: "invalid literal", position: index)
        }
        index = end
        return value
    }

    // MARK: - Object

    private mutating func parseObject() throws -> JSONValue {
        try enterContainer()
        defer { depth -= 1 }
        index += 1 // consume '{'
        var entries: [JSONMember] = []
        var seenKeys = Set<ScalarKey>()
        skipWhitespace()
        if index < bytes.count, bytes[index] == UInt8(ascii: "}") {
            index += 1
            return .object(entries)
        }
        while true {
            skipWhitespace()
            guard index < bytes.count, bytes[index] == UInt8(ascii: "\"") else {
                throw JSONParseError(message: "expected string key", position: index)
            }
            let key = try parseString()
            if !allowDuplicateKeys, !seenKeys.insert(ScalarKey(key)).inserted {
                throw JSONParseError(message: "duplicate key", position: index)
            }
            skipWhitespace()
            guard index < bytes.count, bytes[index] == UInt8(ascii: ":") else {
                throw JSONParseError(message: "expected ':'", position: index)
            }
            index += 1
            let value = try parseValue()
            entries.append(JSONMember(key: key, value: value))
            skipWhitespace()
            guard index < bytes.count else {
                throw JSONParseError(message: "unexpected end of input", position: index)
            }
            if bytes[index] == UInt8(ascii: ",") {
                index += 1
                continue
            } else if bytes[index] == UInt8(ascii: "}") {
                index += 1
                return .object(entries)
            } else {
                throw JSONParseError(message: "expected ',' or '}'", position: index)
            }
        }
    }

    // MARK: - Array

    private mutating func parseArray() throws -> JSONValue {
        try enterContainer()
        defer { depth -= 1 }
        index += 1 // consume '['
        var elements: [JSONValue] = []
        skipWhitespace()
        if index < bytes.count, bytes[index] == UInt8(ascii: "]") {
            index += 1
            return .array(elements)
        }
        while true {
            let value = try parseValue()
            elements.append(value)
            skipWhitespace()
            guard index < bytes.count else {
                throw JSONParseError(message: "unexpected end of input", position: index)
            }
            if bytes[index] == UInt8(ascii: ",") {
                index += 1
                continue
            } else if bytes[index] == UInt8(ascii: "]") {
                index += 1
                return .array(elements)
            } else {
                throw JSONParseError(message: "expected ',' or ']'", position: index)
            }
        }
    }

    // MARK: - String

    private mutating func parseString() throws -> String {
        index += 1 // consume opening '"'
        var result = ""
        while true {
            guard index < bytes.count else {
                throw JSONParseError(message: "unterminated string", position: index)
            }
            let b = bytes[index]
            if b == UInt8(ascii: "\"") {
                index += 1
                return result
            } else if b == UInt8(ascii: "\\") {
                index += 1
                result.append(try parseEscape())
            } else if b < 0x20 {
                throw JSONParseError(message: "unescaped control character", position: index)
            } else {
                // Consume a valid UTF-8 sequence.
                let (char, length) = try decodeUTF8(at: index)
                result.unicodeScalars.append(char)
                index += length
            }
        }
    }

    private mutating func parseEscape() throws -> Character {
        guard index < bytes.count else {
            throw JSONParseError(message: "unterminated escape", position: index)
        }
        let b = bytes[index]
        index += 1
        switch b {
        case UInt8(ascii: "\""): return "\""
        case UInt8(ascii: "\\"): return "\\"
        case UInt8(ascii: "/"): return "/"
        case UInt8(ascii: "b"): return "\u{0008}"
        case UInt8(ascii: "f"): return "\u{000C}"
        case UInt8(ascii: "n"): return "\n"
        case UInt8(ascii: "r"): return "\r"
        case UInt8(ascii: "t"): return "\t"
        case UInt8(ascii: "u"):
            let hi = try parseHex4()
            // A high surrogate must be followed by a low surrogate.
            if (0xD800...0xDBFF).contains(hi) {
                guard index + 1 < bytes.count,
                      bytes[index] == UInt8(ascii: "\\"),
                      bytes[index + 1] == UInt8(ascii: "u") else {
                    throw JSONParseError(message: "lone high surrogate", position: index)
                }
                index += 2
                let lo = try parseHex4()
                guard (0xDC00...0xDFFF).contains(lo) else {
                    throw JSONParseError(message: "invalid low surrogate", position: index)
                }
                let combined = 0x10000 + (UInt32(hi - 0xD800) << 10) + UInt32(lo - 0xDC00)
                guard let scalar = Unicode.Scalar(combined) else {
                    throw JSONParseError(message: "invalid surrogate pair", position: index)
                }
                return Character(scalar)
            } else if (0xDC00...0xDFFF).contains(hi) {
                throw JSONParseError(message: "lone low surrogate", position: index)
            }
            guard let scalar = Unicode.Scalar(hi) else {
                throw JSONParseError(message: "invalid unicode escape", position: index)
            }
            return Character(scalar)
        default:
            throw JSONParseError(message: "invalid escape", position: index - 1)
        }
    }

    private mutating func parseHex4() throws -> Int {
        var value = 0
        for _ in 0..<4 {
            guard index < bytes.count else {
                throw JSONParseError(message: "incomplete unicode escape", position: index)
            }
            let b = bytes[index]
            index += 1
            let digit: Int
            if b >= UInt8(ascii: "0"), b <= UInt8(ascii: "9") {
                digit = Int(b - UInt8(ascii: "0"))
            } else if b >= UInt8(ascii: "a"), b <= UInt8(ascii: "f") {
                digit = Int(b - UInt8(ascii: "a")) + 10
            } else if b >= UInt8(ascii: "A"), b <= UInt8(ascii: "F") {
                digit = Int(b - UInt8(ascii: "A")) + 10
            } else {
                throw JSONParseError(message: "invalid hex digit", position: index - 1)
            }
            value = value * 16 + digit
        }
        return value
    }

    // MARK: - Whitespace and UTF-8

    private mutating func skipWhitespace() {
        while index < bytes.count {
            let b = bytes[index]
            if b == UInt8(ascii: " ") || b == UInt8(ascii: "\t")
                || b == UInt8(ascii: "\n") || b == UInt8(ascii: "\r") {
                index += 1
            } else {
                break
            }
        }
    }

    /// Decode one UTF-8 code unit at `index`, returning the scalar and the
    /// number of bytes consumed. Throws on invalid sequences.
    private func decodeUTF8(at index: Int) throws -> (Unicode.Scalar, Int) {
        let b0 = bytes[index]
        if b0 < 0x80 {
            return (Unicode.Scalar(b0), 1)
        }
        let length: Int
        if b0 & 0xE0 == 0xC0 { length = 2 }
        else if b0 & 0xF0 == 0xE0 { length = 3 }
        else if b0 & 0xF8 == 0xF0 { length = 4 }
        else {
            throw JSONParseError(message: "invalid UTF-8", position: index)
        }
        guard index + length <= bytes.count else {
            throw JSONParseError(message: "truncated UTF-8", position: index)
        }
        var code = UInt32(b0) & (0x7F >> UInt32(length))
        for i in 1..<length {
            let b = bytes[index + i]
            guard b & 0xC0 == 0x80 else {
                throw JSONParseError(message: "invalid UTF-8 continuation", position: index + i)
            }
            code = (code << 6) | UInt32(b & 0x3F)
        }
        // The shortest form is the only valid one (RFC 3629 section 3).
        let smallest: UInt32 = length == 2 ? 0x80 : length == 3 ? 0x800 : 0x10000
        guard code >= smallest, let scalar = Unicode.Scalar(code) else {
            throw JSONParseError(message: "invalid UTF-8 code point", position: index)
        }
        return (scalar, length)
    }
}
