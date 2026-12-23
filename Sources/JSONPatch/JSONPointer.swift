import Foundation

/// Errors thrown while parsing or resolving a JSON Pointer (RFC 6901).
///
/// Every error names the reference token that failed, so callers can
/// report a precise cause. `token` is `nil` only for a whole-pointer
/// syntax error that is not tied to a single token.
public struct JSONPointerError: Error, CustomStringConvertible, Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// The pointer text is not valid JSON Pointer syntax.
        case invalidSyntax
        /// An object has no member with the given key.
        case missingKey
        /// A token applied to an array is not a valid array index
        /// (not an unsigned integer, or has a leading zero).
        case invalidArrayIndex
        /// A valid array index is out of range.
        case indexOutOfRange
        /// The token is `-` (past the end) but a concrete value is
        /// required. RFC 6901 says `-` always refers to a nonexistent
        /// element; RFC 6902 `add` is the one place it is meaningful.
        case pastEnd
        /// A token was applied to a value that is not an object or array.
        case wrongType
    }

    public let kind: Kind
    public let token: String?
    public let pointer: String

    public init(kind: Kind, token: String?, pointer: String) {
        self.kind = kind
        self.token = token
        self.pointer = pointer
    }

    public var description: String {
        let t = token.map { "token \($0.debugDescription)" } ?? "pointer"
        switch kind {
        case .invalidSyntax:
            return "invalid JSON Pointer syntax in \(pointer.debugDescription)"
        case .missingKey:
            return "no member for \(t) in \(pointer.debugDescription)"
        case .invalidArrayIndex:
            return "\(t) is not a valid array index in \(pointer.debugDescription)"
        case .indexOutOfRange:
            return "\(t) is out of range in \(pointer.debugDescription)"
        case .pastEnd:
            return "\(t) refers to a nonexistent element in \(pointer.debugDescription)"
        case .wrongType:
            return "\(t) cannot be applied to a non-container in \(pointer.debugDescription)"
        }
    }
}

/// A JSON Pointer (RFC 6901): an ordered list of reference tokens that
/// address a location within a JSON document.
///
/// As a `Codable` value it is its string representation.
public struct JSONPointer: Equatable, Hashable, Sendable, Codable, CustomStringConvertible {
    /// The reference tokens, in order, with `~1`/`~0` unescaping already
    /// applied. An empty list is the whole document.
    public let tokens: [String]

    /// The original pointer text, kept for error messages.
    private let pointer: String

    /// Pointers are equal when their tokens have the same code points.
    public static func == (lhs: JSONPointer, rhs: JSONPointer) -> Bool {
        lhs.tokens.count == rhs.tokens.count
            && zip(lhs.tokens, rhs.tokens).allSatisfy { jsonStringsEqual($0, $1) }
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(tokens.count)
        for t in tokens { hasher.combine(ScalarKey(t)) }
    }

    /// Create a pointer from already-unescaped reference tokens.
    /// The `string` and `uriFragment` forms are derived from these.
    public init(tokens: [String]) {
        self.tokens = tokens
        self.pointer = tokens.isEmpty ? "" : "/" + tokens.map(Self.escapeToken).joined(separator: "/")
    }

    /// Parse the JSON string representation (RFC 6901 section 5):
    /// the empty string, or a `/`-separated list of reference tokens.
    ///
    /// Reference tokens are unescaped: `~1` becomes `/` and `~0` becomes
    /// `~` (in that order, so `~01` becomes `~1`).
    public init(string: String) throws {
        self.pointer = string
        if string.isEmpty {
            self.tokens = []
            return
        }
        // Work on UTF-8 bytes: "/" and "~" are ASCII, and a Character
        // (grapheme cluster) test would treat "/" plus a combining mark
        // as a different character.
        let bytes = Array(string.utf8)
        guard bytes.first == UInt8(ascii: "/") else {
            throw JSONPointerError(kind: .invalidSyntax, token: nil, pointer: string)
        }
        var tokens: [String] = []
        var current: [UInt8] = []
        var i = 1
        while i < bytes.count {
            let b = bytes[i]
            if b == UInt8(ascii: "/") {
                tokens.append(String(decoding: current, as: UTF8.self))
                current.removeAll(keepingCapacity: true)
            } else if b == UInt8(ascii: "~") {
                // RFC 6901 section 3: "~" must be followed by "0" or "1".
                guard i + 1 < bytes.count else {
                    throw JSONPointerError(kind: .invalidSyntax, token: String(decoding: current + [b], as: UTF8.self),
                                           pointer: string)
                }
                switch bytes[i + 1] {
                case UInt8(ascii: "0"): current.append(UInt8(ascii: "~"))
                case UInt8(ascii: "1"): current.append(UInt8(ascii: "/"))
                default:
                    throw JSONPointerError(kind: .invalidSyntax,
                                           token: String(decoding: current + [b, bytes[i + 1]], as: UTF8.self),
                                           pointer: string)
                }
                i += 1
            } else {
                current.append(b)
            }
            i += 1
        }
        tokens.append(String(decoding: current, as: UTF8.self))
        self.tokens = tokens
    }

    /// Parse the URI fragment identifier representation (RFC 6901
    /// section 6): a `#` followed by the pointer, with percent-encoding
    /// applied to characters not allowed by the fragment rule.
    ///
    /// The percent-encoding is decoded before the pointer is parsed.
    public init(uriFragment: String) throws {
        guard uriFragment.utf8.first == UInt8(ascii: "#") else {
            throw JSONPointerError(kind: .invalidSyntax, token: nil, pointer: uriFragment)
        }
        let rest = String(decoding: Array(uriFragment.utf8.dropFirst()), as: UTF8.self)
        guard let decoded = Self.percentDecode(rest) else {
            // A "%" without two hex digits, or bytes that are not valid UTF-8.
            throw JSONPointerError(kind: .invalidSyntax, token: nil, pointer: uriFragment)
        }
        try self.init(string: decoded)
    }

    /// The JSON string representation (RFC 6901 section 5): the empty
    /// string for the whole document, otherwise `/` followed by each
    /// token escaped (`~` becomes `~0`, `/` becomes `~1`).
    public var string: String {
        guard !tokens.isEmpty else { return "" }
        return "/" + tokens.map(Self.escapeToken).joined(separator: "/")
    }

    /// The URI fragment identifier representation (RFC 6901 section 6):
    /// `#` followed by the pointer, with percent-encoding applied to
    /// characters not allowed by the fragment rule in RFC 3986.
    public var uriFragment: String {
        return "#" + Self.percentEncode(string)
    }

    public var description: String { string }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let string = try container.decode(String.self)
        do {
            try self.init(string: string)
        } catch {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "\(error)")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(string)
    }

    // MARK: - Resolution

    /// Resolve the pointer against `value`, returning the referenced
    /// value.
    ///
    /// This is the strict RFC 6901 resolution: the `-` token always
    /// fails, because it refers to a nonexistent element. RFC 6902
    /// applications that need `-` (the `add` operation) use
    /// `resolveParentAndLast(in:)`.
    public func resolve(in value: JSONValue) throws -> JSONValue {
        var current = value
        for token in tokens {
            current = try step(current, token: token)
        }
        return current
    }

    /// Resolve everything except the last token, returning the parent
    /// value and the final token. Used by RFC 6902 `add`, where the last
    /// token may be `-` (append) or a new key.
    ///
    /// For the whole-document pointer (no tokens) this returns the
    /// document itself and a `nil` last token.
    public func resolveParentAndLast(in value: JSONValue) throws -> (parent: JSONValue, last: String?) {
        guard let last = tokens.last else {
            return (value, nil)
        }
        let parentTokens = Array(tokens.dropLast())
        var parent = value
        for token in parentTokens {
            parent = try step(parent, token: token)
        }
        return (parent, last)
    }

    /// Apply one reference token to a container value.
    private func step(_ current: JSONValue, token: String) throws -> JSONValue {
        switch current {
        case .object(let members):
            if let m = members.first(where: { jsonStringsEqual($0.key, token) }) {
                return m.value
            }
            throw error(.missingKey, token)
        case .array(let elements):
            return elements[try position(token, count: elements.count)]
        default:
            throw error(.wrongType, token)
        }
    }

    /// The position that `token` names in an array of `count` elements.
    func position(_ token: String, count: Int) throws -> Int {
        if token == "-" { throw error(.pastEnd, token) }
        guard let index = Self.parseArrayIndex(token) else { throw error(.invalidArrayIndex, token) }
        guard index < count else { throw error(.indexOutOfRange, token) }
        return index
    }

    func error(_ kind: JSONPointerError.Kind, _ token: String) -> JSONPointerError {
        JSONPointerError(kind: kind, token: token, pointer: pointer)
    }

    /// Parse an array index per the RFC 6901 ABNF:
    /// `array-index = "0" / ( %x31-39 *(%x30-39) )`.
    /// Leading zeros are not allowed. Returns `nil` if the token is not
    /// a valid array index.
    public static func parseArrayIndex(_ token: String) -> Int? {
        guard !token.isEmpty else { return nil }
        if token == "0" { return 0 }
        guard let first = token.first, first >= "1", first <= "9" else { return nil }
        for c in token where !(c >= "0" && c <= "9") {
            return nil
        }
        return Int(token)
    }

    // MARK: - Escaping

    /// Escape a reference token for the JSON string representation:
    /// `~` becomes `~0`, then `/` becomes `~1`. The order matters so
    /// that a literal `~1` in the key becomes `~01`, not `~1` (which
    /// would unescape to `/`).
    private static func escapeToken(_ token: String) -> String {
        var s = token.replacingOccurrences(of: "~", with: "~0")
        s = s.replacingOccurrences(of: "/", with: "~1")
        return s
    }

    // MARK: - Percent-encoding (RFC 3986)

    /// Percent-decode a string (used by the URI fragment form). Each
    /// `%XX` becomes a byte; literal characters contribute their UTF-8
    /// bytes. Returns `nil` for a `%` without two hex digits, or if the
    /// bytes are not valid UTF-8.
    private static func percentDecode(_ s: String) -> String? {
        let input = Array(s.utf8)
        var bytes = [UInt8]()
        bytes.reserveCapacity(input.count)
        var i = 0
        while i < input.count {
            if input[i] == UInt8(ascii: "%") {
                guard i + 2 < input.count, let hi = hexValue(input[i + 1]), let lo = hexValue(input[i + 2]) else { return nil }
                bytes.append(UInt8(hi << 4 | lo))
                i += 3
                continue
            }
            bytes.append(input[i])
            i += 1
        }
        // Decode without Foundation: `String(bytes:encoding:)` drops a
        // leading U+FEFF as if it were a byte order mark. Invalid UTF-8
        // decodes to U+FFFD, which changes the bytes.
        let decoded = String(decoding: bytes, as: UTF8.self)
        return decoded.utf8.elementsEqual(bytes) ? decoded : nil
    }

    private static func hexValue(_ b: UInt8) -> Int? {
        switch b {
        case UInt8(ascii: "0")...UInt8(ascii: "9"): return Int(b - UInt8(ascii: "0"))
        case UInt8(ascii: "a")...UInt8(ascii: "f"): return Int(b - UInt8(ascii: "a")) + 10
        case UInt8(ascii: "A")...UInt8(ascii: "F"): return Int(b - UInt8(ascii: "A")) + 10
        default: return nil
        }
    }

    /// Percent-encode a string for the URI fragment form. Characters
    /// allowed by the RFC 3986 fragment rule are left as-is; everything
    /// else is percent-encoded in UTF-8.
    private static func percentEncode(_ s: String) -> String {
        var out = ""
        for byte in s.utf8 {
            if isFragmentAllowedByte(byte) {
                out.unicodeScalars.append(UnicodeScalar(byte))
            } else {
                out.append(String(format: "%%%02X", byte))
            }
        }
        return out
    }

    /// The characters allowed unencoded in an RFC 3986 fragment:
    /// `fragment = *( pchar / "/" / "?" )`, `pchar = unreserved /
    /// pct-encoded / sub-delims / ":" / "@"`.
    private static func isFragmentAllowedByte(_ b: UInt8) -> Bool {
        if b >= 0x41 && b <= 0x5A { return true } // A-Z
        if b >= 0x61 && b <= 0x7A { return true } // a-z
        if b >= 0x30 && b <= 0x39 { return true } // 0-9
        // unreserved: - . _ ~
        if b == 0x2D || b == 0x2E || b == 0x5F || b == 0x7E { return true }
        // sub-delims: ! $ & ' ( ) * + , ; =
        if b == 0x21 || b == 0x24 || b == 0x26 || b == 0x27 ||
           b == 0x28 || b == 0x29 || b == 0x2A || b == 0x2B ||
           b == 0x2C || b == 0x3B || b == 0x3D { return true }
        // pchar extras: : @
        if b == 0x3A || b == 0x40 { return true }
        // fragment extras: / ?
        if b == 0x2F || b == 0x3F { return true }
        return false
    }
}
