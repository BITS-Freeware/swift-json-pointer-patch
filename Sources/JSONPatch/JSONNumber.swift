/// A JSON number, keeping integers and decimals apart.
///
/// Integers in the `Int64` range are stored exactly as `Int64`; every
/// other number (fractional part, exponent, or an integer outside the
/// `Int64` range) is stored as a `Double`. See `docs/decisions/0002`.
public struct JSONNumber: Equatable, Hashable, Sendable, CustomStringConvertible {
    public enum Kind: Equatable, Hashable, Sendable {
        case int(Int64)
        case double(Double)
    }

    public let kind: Kind

    public init(_ kind: Kind) {
        self.kind = kind
    }

    public init(int: Int64) {
        self.kind = .int(int)
    }

    public init(double: Double) {
        self.kind = .double(double)
    }

    /// The exact integer value, if this number is an integer.
    public var intValue: Int64? {
        if case .int(let v) = kind { return v }
        return nil
    }

    /// The `Double` value, if this number is a decimal.
    public var doubleValue: Double? {
        if case .double(let v) = kind { return v }
        return nil
    }

    /// The numeric value as a `Double`. Integers are converted exactly
    /// when they fit, otherwise rounded.
    public var numericValue: Double {
        switch kind {
        case .int(let v): return Double(v)
        case .double(let v): return v
        }
    }

    public var description: String {
        switch kind {
        case .int(let v): return String(v)
        case .double(let v): return String(v)
        }
    }

    // MARK: - Value-based equality (RFC 6902 section 4.6)

    /// Two numbers are equal iff they have the same mathematical value,
    /// so `123` (an integer) equals `123.0` (a decimal). Integers are
    /// compared exactly as `Int64`; an integer and a decimal are equal
    /// only if the decimal is integral and converts to that exact
    /// integer, so `9007199254740992` and `9007199254740993` differ.
    public static func == (lhs: JSONNumber, rhs: JSONNumber) -> Bool {
        switch (lhs.kind, rhs.kind) {
        case (.int(let a), .int(let b)):
            return a == b
        case (.double(let a), .double(let b)):
            return a == b
        case (.int(let i), .double(let d)), (.double(let d), .int(let i)):
            if let exact = exactInt64(d) { return exact == i }
            return false
        }
    }

    /// The `Int64` a decimal equals exactly, or `nil` if it is not an
    /// integral value in range.
    private static func exactInt64(_ d: Double) -> Int64? {
        // 2^63 is exactly representable; Int64.max + 1 == 2^63.
        guard d >= -9.223372036854775808e18, d < 9.223372036854775808e18,
              d == d.rounded(.towardZero) else { return nil }
        return Int64(d)
    }

    /// Hash consistent with `==`: integral values hash as `Int64`.
    public func hash(into hasher: inout Hasher) {
        switch kind {
        case .int(let i):
            hasher.combine(i)
        case .double(let d):
            if let exact = Self.exactInt64(d) {
                hasher.combine(exact)
            } else {
                hasher.combine(d)
            }
        }
    }
}
