import Foundation

/// Errors thrown while parsing or resolving a JSON Pointer (RFC 6901).
///
/// Every error names the reference token that failed, so callers can
/// report a precise cause. `token` is `nil` only for a whole-pointer
/// syntax error that is not tied to a single token.
public struct JSONPointerError: Error, CustomStringConvertible {
    public enum Kind: Equatable {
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
public struct JSONPointer: Equatable, Hashable, Sendable {
    /// The reference tokens, in order, with `~1`/`~0` unescaping already
    /// applied. An empty list is the whole document.
    public let tokens: [String]

    /// The original pointer text, kept for error messages.
    private let pointer: String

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
        guard string.hasPrefix("/") else {
            throw JSONPointerError(kind: .invalidSyntax, token: nil, pointer: string)
        }
        let parts = string.components(separatedBy: "/")
        // parts[0] is the empty string before the leading "/".
        self.tokens = parts.dropFirst().map { Self.unescapeToken($0) }
    }

    /// Parse the URI fragment identifier representation (RFC 6901
    /// section 6): a `#` followed by the pointer, with percent-encoding
    /// applied to characters not allowed by the fragment rule.
    ///
    /// The percent-encoding is decoded before the pointer is parsed.
    public init(uriFragment: String) throws {
        guard uriFragment.hasPrefix("#") else {
            throw JSONPointerError(kind: .invalidSyntax, token: nil, pointer: uriFragment)
        }
        let rest = String(uriFragment.dropFirst())
        let decoded = Self.percentDecode(rest)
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
            if let m = members.first(where: { $0.key == token }) {
                return m.value
            }
            throw JSONPointerError(kind: .missingKey, token: token, pointer: pointer)
        case .array(let elements):
            if token == "-" {
                throw JSONPointerError(kind: .pastEnd, token: token, pointer: pointer)
            }
            guard let index = Self.parseArrayIndex(token) else {
                throw JSONPointerError(kind: .invalidArrayIndex, token: token, pointer: pointer)
            }
            guard index < elements.count else {
                throw JSONPointerError(kind: .indexOutOfRange, token: token, pointer: pointer)
            }
            return elements[index]
        default:
            throw JSONPointerError(kind: .wrongType, token: token, pointer: pointer)
        }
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

    /// Unescape a reference token: `~1` becomes `/`, then `~0` becomes
    /// `~`. The order matters so that `~01` becomes `~1`, not `/`.
    private static func unescapeToken(_ token: String) -> String {
        var s = token.replacingOccurrences(of: "~1", with: "/")
        s = s.replacingOccurrences(of: "~0", with: "~")
        return s
    }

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
    /// bytes. The accumulated bytes are interpreted as UTF-8.
    private static func percentDecode(_ s: String) -> String {
        var bytes = [UInt8]()
        let chars = Array(s)
        var i = 0
        while i < chars.count {
            let ch = chars[i]
            if ch == "%", i + 2 < chars.count {
                let hex = String(chars[i + 1...i + 2])
                if let v = UInt8(hex, radix: 16) {
                    bytes.append(v)
                    i += 3
                    continue
                }
            }
            bytes.append(contentsOf: String(ch).utf8)
            i += 1
        }
        return String(decoding: bytes, as: UTF8.self)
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
