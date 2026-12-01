/// A JSON number, keeping integers and decimals apart.
///
/// Integers that fit in 64 bits are stored exactly as `Int64`; every
/// other number (fractional part, exponent, or an integer too large for
/// 64 bits) is stored as a `Double`. See `docs/decisions/0002`.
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

    /// Two numbers are equal iff they have the same numeric value, so
    /// `123` (an integer) equals `123.0` (a decimal).
    public static func == (lhs: JSONNumber, rhs: JSONNumber) -> Bool {
        lhs.numericValue == rhs.numericValue
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(numericValue)
    }
}
