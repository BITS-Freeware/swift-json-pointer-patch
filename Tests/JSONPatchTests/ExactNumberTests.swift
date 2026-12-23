import Foundation
import XCTest
@testable import JSONPatch

/// Numbers that neither an `Int64` nor a `Double` holds keep their digits.
final class ExactNumberTests: XCTestCase {
    private func number(_ text: String) throws -> JSONNumber {
        try XCTUnwrap(JSONParser.parse(text).numberValue)
    }

    func testDigitsSurviveParsingAndPatching() throws {
        for text in ["18446744073709551616", "-9223372036854775809", "12345678901234567890.12345", "0.1000000000000000055511151231257827",
                     "1.7976931348623157e308", "1e-400", "123456789012345678e-3"] {
            XCTAssertEqual(JSONSerializer.serialize(try JSONParser.parse(text)), JSONSerializer.serialize(.number(try number(text))))
            XCTAssertEqual(try number(JSONSerializer.serialize(try JSONParser.parse(text))), try number(text), text)
        }
        let document = try JSONParser.parse(#"{"id": 12345678901234567890, "price": 0.12345678901234567890123, "name": "a"}"#)
        let patched = try JSONPatch(fromJSONString: #"[{"op": "replace", "path": "/name", "value": "b"}]"#).apply(to: document)
        XCTAssertEqual(JSONSerializer.serialize(patched), #"{"id":12345678901234567890,"price":0.12345678901234567890123,"name":"b"}"#)
    }

    func testEqualityIsByValue() throws {
        let equal = [
            ["18446744073709551616", "18446744073709551616.0", "18446744073709551616e0", "1844674407370955161600e-2", "184467440737095516160e-1"],
            ["1", "1.0", "10e-1", "100000000000000000000e-20", "0.0000000000000000000001e22"],
            ["9007199254740993", "9007199254740993.0", "9007199254740993000e-3"],
            ["4611686018427387904", "4611686018427387904.0"],
            ["0", "-0", "0.0", "0e999", "-0.00000000000000000000000"],
            ["0.1", "0.10000000000000000000000000", "1e-1"],
            ["1e-400", "10e-401"],
        ]
        for (i, group) in equal.enumerated() {
            for a in group {
                for b in group {
                    XCTAssertEqual(try number(a), try number(b), "\(a) \(b)")
                    XCTAssertEqual(try number(a).hashValue, try number(b).hashValue, "\(a) \(b)")
                }
                for other in equal[(i + 1)...].joined() { XCTAssertNotEqual(try number(a), try number(other), "\(a) \(other)") }
            }
        }
        for (a, b) in [("18446744073709551616", "18446744073709551617"), ("9007199254740992.0", "9007199254740993.0"),
                       ("0.1", "0.1000000000000000000001"), ("1e-400", "0"), ("-18446744073709551616", "18446744073709551616")] {
            XCTAssertNotEqual(try number(a), try number(b))
        }
    }

    func testTestOperationTellsLargeIdentifiersApart() throws {
        let document = try JSONParser.parse(#"{"id": 18446744073709551616}"#)
        let patch = try JSONPatch(fromJSONString: #"[{"op": "test", "path": "/id", "value": 18446744073709551617}]"#)
        XCTAssertThrowsError(try patch.apply(to: document)) { XCTAssertEqual(($0 as? JSONPatchError)?.kind, .testFailed) }
    }

    func testAnOrdinaryDecimalEqualsTheSameDouble() throws {
        for (text, value) in [("0.1", 0.1), ("1e23", 1e23), ("5e-324", .leastNonzeroMagnitude), ("0.30000000000000004", 0.1 + 0.2), ("100000000000000000000", 1e20)] {
            XCTAssertEqual(try number(text), JSONNumber(double: value), text)
            XCTAssertEqual(try number(text).kind, .double(value))
        }
    }

    func testNumberFromText() {
        XCTAssertEqual(JSONNumber(text: "18446744073709551615")?.text, "18446744073709551615")
        XCTAssertEqual(JSONNumber(text: "5")?.kind, .int(5))
        for bad in ["", " 1", "1 ", "+1", "01", "0x1", "1.", "nan", "1e999", "true", "\"1\"", "1,2"] { XCTAssertNil(JSONNumber(text: bad), bad) }
        XCTAssertEqual(JSONNumber(double: .nan).text, "null")
    }

    func testCodersKeepUnsigned64BitIntegers() throws {
        let data = Data("[18446744073709551615]".utf8)
        let decoded = try JSONDecoder().decode(JSONValue.self, from: data)
        XCTAssertEqual(decoded, try JSONParser.parse(data))
        XCTAssertEqual(try JSONEncoder().encode(decoded), data)
    }
}
