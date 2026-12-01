import XCTest
@testable import JSONPatch

/// Unit tests for `JSONValue` semantics: RFC 6902 section 4.6 equality,
/// number representation, and duplicate-key rejection.
final class JSONValueTests: XCTestCase {
    // MARK: - Equality (RFC 6902 section 4.6)

    func testNumbersEqualByValue() {
        let a = try! JSONParser.parse("123")
        let b = try! JSONParser.parse("123.0")
        XCTAssertEqual(a, b, "123 (int) must equal 123.0 (decimal)")
    }

    func testNumbersNotEqualByValue() {
        let a = try! JSONParser.parse("123")
        let b = try! JSONParser.parse("124")
        XCTAssertNotEqual(a, b)
    }

    func testObjectMemberOrderIgnored() {
        let a = try! JSONParser.parse(#"{"a":1,"b":2}"#)
        let b = try! JSONParser.parse(#"{"b":2,"a":1}"#)
        XCTAssertEqual(a, b, "object member order must be ignored")
    }

    func testObjectValueDifferenceDetected() {
        let a = try! JSONParser.parse(#"{"a":1,"b":2}"#)
        let b = try! JSONParser.parse(#"{"a":1,"b":3}"#)
        XCTAssertNotEqual(a, b)
    }

    func testDifferentTypesNotEqual() {
        XCTAssertNotEqual(try! JSONParser.parse("1"), try! JSONParser.parse("true"))
        XCTAssertNotEqual(try! JSONParser.parse("1"), try! JSONParser.parse(#""1""#))
        XCTAssertNotEqual(try! JSONParser.parse("null"), try! JSONParser.parse("false"))
    }

    func testArrayOrderMatters() {
        let a = try! JSONParser.parse("[1,2]")
        let b = try! JSONParser.parse("[2,1]")
        XCTAssertNotEqual(a, b, "array order is significant")
    }

    func testNestedEquality() {
        let a = try! JSONParser.parse(#"{"x":[1,{"y":true}],"z":null}"#)
        let b = try! JSONParser.parse(#"{"z":null,"x":[1,{"y":true}]}"#)
        XCTAssertEqual(a, b)
    }

    // MARK: - Hashable consistent with Equatable

    func testEqualValuesHaveEqualHashes() {
        let a = try! JSONParser.parse(#"{"a":1,"b":2}"#)
        let b = try! JSONParser.parse(#"{"b":2,"a":1}"#)
        XCTAssertEqual(a, b)
        XCTAssertEqual(a.hashValue, b.hashValue, "equal objects must hash equal")
    }

    func testNumberIntAndDecimalHashEqual() {
        let a = try! JSONParser.parse("123")
        let b = try! JSONParser.parse("123.0")
        XCTAssertEqual(a, b)
        XCTAssertEqual(a.hashValue, b.hashValue)
    }

    // MARK: - Number representation

    func testIntegerKeptExact() {
        let v = try! JSONParser.parse("123")
        XCTAssertEqual(v.numberValue?.intValue, 123)
    }

    func testDecimalKeptAsDouble() {
        let v = try! JSONParser.parse("123.456")
        XCTAssertNil(v.numberValue?.intValue)
        XCTAssertEqual(v.numberValue?.doubleValue, 123.456)
    }

    func testLargeIntegerBecomesDouble() {
        // 1e20 does not fit in Int64, so it is stored as a Double.
        let v = try! JSONParser.parse("100000000000000000000")
        XCTAssertNil(v.numberValue?.intValue)
        XCTAssertEqual(v.numberValue?.doubleValue, 1e20)
    }

    // MARK: - Duplicate keys rejected

    func testDuplicateKeyRejected() {
        XCTAssertThrowsError(try JSONParser.parse(#"{"a":1,"a":2}"#))
    }

    func testDuplicateKeyRejectedSameValue() {
        XCTAssertThrowsError(try JSONParser.parse(#"{"a":1,"a":1}"#))
    }

    func testDistinctKeysAccepted() {
        XCTAssertNoThrow(try JSONParser.parse(#"{"a":1,"b":2}"#))
    }

    // MARK: - Object insertion order preserved

    func testInsertionOrderPreserved() {
        let v = try! JSONParser.parse(#"{"z":1,"a":2,"m":3}"#)
        let keys = v.objectValue?.map { $0.key }
        XCTAssertEqual(keys, ["z", "a", "m"], "insertion order must be preserved")
    }
}
