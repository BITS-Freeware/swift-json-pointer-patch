import Foundation

/// A JSON serializer producing compact or pretty-printed text.
public struct JSONSerializer: Sendable {
    /// Serialize `value` to a compact JSON string.
    public static func serialize(_ value: JSONValue) -> String {
        var out = ""
        write(value, into: &out, indent: 0, pretty: false)
        return out
    }

    /// Serialize `value` to a pretty-printed JSON string (2-space indent).
    public static func serializePretty(_ value: JSONValue) -> String {
        var out = ""
        write(value, into: &out, indent: 0, pretty: true)
        return out
    }

    /// Serialize `value` to compact JSON `Data` (UTF-8).
    public static func serializeData(_ value: JSONValue) -> Data {
        Data(serialize(value).utf8)
    }

    // MARK: - Core

    private static func write(_ value: JSONValue, into out: inout String, indent: Int, pretty: Bool) {
        switch value {
        case .null:
            out += "null"
        case .bool(let b):
            out += b ? "true" : "false"
        case .number(let n):
            out += formatNumber(n)
        case .string(let s):
            out += "\""
            appendString(s, into: &out)
            out += "\""
        case .array(let elements):
            if elements.isEmpty {
                out += "[]"
                return
            }
            out += "["
            for (i, element) in elements.enumerated() {
                if i > 0 { out += "," }
                if pretty {
                    out += "\n"
                    out += String(repeating: " ", count: (indent + 1) * 2)
                }
                write(element, into: &out, indent: indent + 1, pretty: pretty)
            }
            if pretty {
                out += "\n"
                out += String(repeating: " ", count: indent * 2)
            }
            out += "]"
        case .object(let entries):
            if entries.isEmpty {
                out += "{}"
                return
            }
            out += "{"
            for (i, entry) in entries.enumerated() {
                if i > 0 { out += "," }
                if pretty {
                    out += "\n"
                    out += String(repeating: " ", count: (indent + 1) * 2)
                }
                out += "\""
                appendString(entry.key, into: &out)
                out += "\""
                out += pretty ? ": " : ":"
                write(entry.value, into: &out, indent: indent + 1, pretty: pretty)
            }
            if pretty {
                out += "\n"
                out += String(repeating: " ", count: indent * 2)
            }
            out += "}"
        }
    }

    // MARK: - Number formatting

    /// Format a `JSONNumber` as a JSON number. Integers are written
    /// exactly; non-finite decimals (which the parser rejects, so they can
    /// only come from a `JSONNumber` built in code) are written as `null`.
    private static func formatNumber(_ n: JSONNumber) -> String {
        switch n.kind {
        case .int(let i):
            return String(i)
        case .double(let d):
            if d.isNaN || d.isInfinite {
                return "null"
            }
            if d == d.rounded() && abs(d) < 9.007199254740992e15 {
                return String(Int64(d))
            }
            return String(d)
        }
    }

    // MARK: - String escaping

    private static func appendString(_ s: String, into out: inout String) {
        for scalar in s.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            case "\u{0008}": out += "\\b"
            case "\u{000C}": out += "\\f"
            default:
                if scalar.value < 0x20 {
                    out += String(format: "\\u%04x", scalar.value)
                } else {
                    out.unicodeScalars.append(scalar)
                }
            }
        }
    }
}
