extension JSONParser {
    // MARK: - Number

    mutating func parseNumber() throws -> JSONValue {
        let start = index
        // Optional minus.
        if index < bytes.count, bytes[index] == UInt8(ascii: "-") {
            index += 1
        }
        // Integer part: '0' or [1-9][0-9]*.
        guard index < bytes.count else {
            throw JSONParseError(message: "invalid number", position: start)
        }
        if bytes[index] == UInt8(ascii: "0") {
            index += 1
        } else if bytes[index] >= UInt8(ascii: "1"), bytes[index] <= UInt8(ascii: "9") {
            index += 1
            while index < bytes.count, bytes[index] >= UInt8(ascii: "0"), bytes[index] <= UInt8(ascii: "9") {
                index += 1
            }
        } else {
            throw JSONParseError(message: "invalid number", position: start)
        }
        // Fractional part.
        var hasFraction = false
        if index < bytes.count, bytes[index] == UInt8(ascii: ".") {
            hasFraction = true
            index += 1
            guard index < bytes.count, bytes[index] >= UInt8(ascii: "0"), bytes[index] <= UInt8(ascii: "9") else {
                throw JSONParseError(message: "invalid number fraction", position: index)
            }
            while index < bytes.count, bytes[index] >= UInt8(ascii: "0"), bytes[index] <= UInt8(ascii: "9") {
                index += 1
            }
        }
        // Exponent part.
        var hasExponent = false
        if index < bytes.count, bytes[index] == UInt8(ascii: "e") || bytes[index] == UInt8(ascii: "E") {
            hasExponent = true
            index += 1
            if index < bytes.count, bytes[index] == UInt8(ascii: "+") || bytes[index] == UInt8(ascii: "-") {
                index += 1
            }
            guard index < bytes.count, bytes[index] >= UInt8(ascii: "0"), bytes[index] <= UInt8(ascii: "9") else {
                throw JSONParseError(message: "invalid number exponent", position: index)
            }
            while index < bytes.count, bytes[index] >= UInt8(ascii: "0"), bytes[index] <= UInt8(ascii: "9") {
                index += 1
            }
        }
        let token = String(decoding: bytes[start..<index], as: UTF8.self)
        // Keep integers and decimals apart (docs/decisions/0002): a token
        // with no fractional or exponent part that fits in Int64 is an
        // exact integer; everything else is a Double, with its text when
        // the Double would lose digits.
        if !hasFraction && !hasExponent {
            if let i = Int64(token) {
                return .number(JSONNumber(int: i))
            }
        }
        guard let value = Double(token) else {
            throw JSONParseError(message: "invalid number", position: start)
        }
        // A number that overflows Double (for example 1e999) has no
        // finite value and cannot be written back as JSON.
        guard value.isFinite else {
            throw JSONParseError(message: "number out of range", position: start)
        }
        return .number(JSONNumber(validText: token, nearest: value))
    }
}
