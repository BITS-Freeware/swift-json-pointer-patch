/// A JSON number, keeping integers and decimals apart, and exact.
///
/// Integers in the `Int64` range are stored as `Int64`. Every other number
/// (with a fractional part, an exponent, or outside that range) is stored as
/// a `Double`, together with its own text when the `Double` alone would
/// change it. See `docs/decisions/0002`.
public struct JSONNumber: Equatable, Hashable, Sendable, CustomStringConvertible {
    public enum Kind: Equatable, Hashable, Sendable {
        case int(Int64)
        case double(Double)
    }

    private enum Storage: Sendable {
        case int(Int64)
        case double(Double)
        case exact(ExactNumber)
    }

    private let storage: Storage

    /// The number as an `Int64` or a `Double`. The `Double` is the nearest
    /// one when none is exact; `text` always has every digit.
    public var kind: Kind {
        switch storage {
        case .int(let v): return .int(v)
        case .double(let v): return .double(v)
        case .exact(let n): return .double(n.nearest)
        }
    }

    public init(_ kind: Kind) {
        switch kind {
        case .int(let v): storage = .int(v)
        case .double(let v): storage = .double(v)
        }
    }

    public init(int: Int64) {
        storage = .int(int)
    }

    public init(double: Double) {
        storage = .double(double)
    }

    /// The number that `text` is in JSON, with every digit kept. `nil` when
    /// it is not a JSON number, or is out of the range of `Double`.
    public init?(text: String) {
        guard let last = text.utf8.last, last > 0x20, let first = text.utf8.first, first > 0x20,
              case .number(let number)? = try? JSONParser.parse(text) else { return nil }
        self = number
    }

    /// For the parser: `text` is a valid number that is not an `Int64`, and
    /// `nearest` is finite.
    init(validText text: String, nearest: Double) {
        // A `Double` holds any 15 digits, and here at least one character
        // is a "." or an "e". Only longer and tiny numbers need a closer look.
        if text.utf8.count <= 16, nearest.magnitude >= 1e-290 {
            storage = .double(nearest)
        } else if let exact = ExactNumber(text: text, nearest: nearest) {
            storage = .exact(exact)
        } else {
            storage = .double(nearest)
        }
    }

    /// The exact integer value, if this number is an integer.
    public var intValue: Int64? {
        if case .int(let v) = storage { return v }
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

    /// The number as JSON text, with every digit. A non-finite `Double`,
    /// which JSON cannot express, is written as `null`.
    public var text: String {
        switch storage {
        case .int(let v): return String(v)
        case .exact(let n): return n.text
        case .double(let d):
            if !d.isFinite { return "null" }
            if d == d.rounded(), abs(d) < 9.007199254740992e15 { return String(Int64(d)) }
            return String(d)
        }
    }

    public var description: String {
        switch storage {
        case .int(let v): return String(v)
        case .double(let v): return String(v)
        case .exact(let n): return n.text
        }
    }

    // MARK: - Value-based equality (RFC 6902 section 4.6)

    /// Two numbers are equal iff they have the same mathematical value,
    /// so `123` (an integer) equals `123.0` (a decimal). Integers are
    /// compared exactly as `Int64`; an integer and a decimal are equal
    /// only if the decimal is integral and converts to that exact
    /// integer, so `9007199254740992` and `9007199254740993` differ.
    public static func == (lhs: JSONNumber, rhs: JSONNumber) -> Bool {
        switch (lhs.storage, rhs.storage) {
        case (.int(let a), .int(let b)):
            return a == b
        case (.double(let a), .double(let b)):
            return a == b
        case (.exact(let a), .exact(let b)):
            return a.digits == b.digits
        case (.int(let i), .double(let d)), (.double(let d), .int(let i)):
            return exactInt64(d) == i
        case (.int(let i), .exact(let n)), (.exact(let n), .int(let i)):
            return n.digits.int64 == i
        case (.double, .exact), (.exact, .double):
            // An exact number is by definition not what a `Double` holds.
            return false
        }
    }

    /// The `Int64` a decimal equals exactly, or `nil` if it is not an
    /// integral value in range.
    fileprivate static func exactInt64(_ d: Double) -> Int64? {
        // 2^63 is exactly representable; Int64.max + 1 == 2^63.
        guard d >= -9.223372036854775808e18, d < 9.223372036854775808e18,
              d == d.rounded(.towardZero) else { return nil }
        return Int64(d)
    }

    /// Hash consistent with `==`: integral values hash as `Int64`.
    public func hash(into hasher: inout Hasher) {
        switch storage {
        case .int(let i):
            hasher.combine(i)
        case .double(let d):
            if let exact = Self.exactInt64(d) {
                hasher.combine(exact)
            } else {
                hasher.combine(d)
            }
        case .exact(let n):
            if let exact = n.digits.int64 {
                hasher.combine(exact)
            } else {
                hasher.combine(n.digits)
            }
        }
    }
}

/// A number that neither an `Int64` nor a `Double` holds.
private final class ExactNumber: Sendable {
    let text: String
    let nearest: Double
    let digits: DecimalDigits

    /// Nil when `nearest` stands for the number: when it is written with
    /// the same digits, or is the same integer.
    init?(text: String, nearest: Double) {
        if text == String(nearest) { return nil }
        guard let digits = DecimalDigits(text), digits != DecimalDigits(String(nearest)) else { return nil }
        if let i = JSONNumber.exactInt64(nearest), i == digits.int64 { return nil }
        self.text = text
        self.nearest = nearest
        self.digits = digits
    }
}

/// A decimal number as `digits x 10^exponent`, with no zeros at either end
/// of `digits`, so that equal numbers have equal parts.
private struct DecimalDigits: Hashable, Sendable {
    let isNegative: Bool
    /// The digits, as ASCII. Empty for zero.
    let digits: [UInt8]
    let exponent: Int

    /// Nil when the exponent is too large to compute with.
    init?(_ text: String) {
        let parts = text.utf8.split(whereSeparator: { $0 == UInt8(ascii: "e") || $0 == UInt8(ascii: "E") })
        guard let number = parts.first else { return nil }
        var exponent = 0
        if parts.count > 1 {
            guard parts[1].count <= 12, let value = Int(Substring(parts[1])) else { return nil }
            exponent = value
        }
        var digits: [UInt8] = []
        var isFraction = false
        for byte in number {
            if byte == UInt8(ascii: ".") {
                isFraction = true
            } else if byte != UInt8(ascii: "-") {
                digits.append(byte)
                if isFraction { exponent -= 1 }
            }
        }
        while digits.last == UInt8(ascii: "0") {
            digits.removeLast()
            exponent += 1
        }
        self.digits = Array(digits.drop { $0 == UInt8(ascii: "0") })
        self.isNegative = number.first == UInt8(ascii: "-") && !digits.isEmpty
        self.exponent = digits.isEmpty ? 0 : exponent
    }

    /// The value, when it is an integer in range.
    var int64: Int64? {
        guard exponent >= 0, digits.count + exponent <= 19 else { return nil }
        return Int64((isNegative ? "-" : "") + String(decoding: digits, as: UTF8.self)
            + String(repeating: "0", count: digits.isEmpty ? 0 : exponent) + (digits.isEmpty ? "0" : ""))
    }
}
