import XCTest
@testable import JSONPatch

/// Regression tests for the findings of the library audit: exact large
/// integers, out-of-range numbers, strict pointer escapes, code point
/// key comparison, and bounded-time diff and patch application.
final class HostileInputTests: XCTestCase {
    // MARK: - Large integers compare exactly

    func testLargeIntegersAboveTwoToThe53AreNotEqual() {
        let a = JSONNumber(int: 9_007_199_254_740_992)
        let b = JSONNumber(int: 9_007_199_254_740_993)
        XCTAssertNotEqual(a, b)
        XCTAssertNotEqual(JSONValue.number(a), JSONValue.number(b))
    }

    func testTestOperationDoesNotPassForDifferentLargeIntegers() throws {
        let patch = try JSONPatch(fromJSONString:
            #"[{"op":"test","path":"","value":9007199254740993}]"#)
        let doc = try JSONParser.parse("9007199254740992")
        XCTAssertThrowsError(try patch.apply(to: doc))
    }

    func testDiffOfDifferentLargeIntegersIsNotEmpty() throws {
        let from = try JSONParser.parse("9007199254740992")
        let to = try JSONParser.parse("9007199254740993")
        let patch = JSONPatch.diff(from: from, to: to)
        XCTAssertEqual(patch.operations.count, 1)
        XCTAssertEqual(try patch.apply(to: from), to)
    }

    func testIntegerAndEqualDecimalStillCompareEqualAndHashEqual() {
        let i = JSONValue.number(JSONNumber(int: 123))
        let d = JSONValue.number(JSONNumber(double: 123.0))
        XCTAssertEqual(i, d)
        XCTAssertEqual(i.hashValue, d.hashValue)
        let z = JSONValue.number(JSONNumber(double: -0.0))
        XCTAssertEqual(z, JSONValue.number(JSONNumber(int: 0)))
        XCTAssertEqual(z.hashValue, JSONValue.number(JSONNumber(int: 0)).hashValue)
    }

    func testIntegerNeverEqualsNonIntegralOrHugeDecimal() {
        XCTAssertNotEqual(JSONNumber(int: Int64.max), JSONNumber(double: 9.223372036854775807e18))
        XCTAssertNotEqual(JSONNumber(int: 1), JSONNumber(double: 1.5))
    }

    // MARK: - Out-of-range numbers are errors

    func testOutOfRangeExponentIsRejected() {
        XCTAssertThrowsError(try JSONParser.parse("1e999"))
        XCTAssertThrowsError(try JSONParser.parse("[-1e400]"))
    }

    func testNumbersBeyondInt64KeepTheirMagnitude() throws {
        let v = try JSONParser.parse("18446744073709551616")
        XCTAssertEqual(JSONSerializer.serialize(v), "1.8446744073709552e+19")
    }

    // MARK: - JSON Pointer escapes

    func testInvalidEscapesInPointerAreRejected() {
        for bad in ["/a~2", "/a~", "/~", "/~x/b", "/a/b~"] {
            XCTAssertThrowsError(try JSONPointer(string: bad), bad) { error in
                XCTAssertEqual((error as? JSONPointerError)?.kind, .invalidSyntax)
            }
        }
        XCTAssertEqual(try JSONPointer(string: "/a~0~1").tokens, ["a~/"])
    }

    func testPointerStartingWithSlashAndCombiningMark() throws {
        // "/" followed by a combining accent is one Character, but the
        // pointer still starts with the byte "/".
        let p = try JSONPointer(string: "/\u{301}")
        XCTAssertEqual(p.tokens, ["\u{301}"])
    }

    func testInvalidUTF8InFragmentIsRejected() {
        XCTAssertThrowsError(try JSONPointer(uriFragment: "#/%FF"))
    }

    // MARK: - Keys compare by code point

    func testCanonicallyEquivalentKeysAreDistinct() throws {
        let composed = "\u{00E9}"
        let decomposed = "e\u{0301}"
        let json = "{\"\(composed)\":1,\"\(decomposed)\":2}"
        let v = try JSONParser.parse(json)
        XCTAssertEqual(v.objectValue?.count, 2)
        XCTAssertEqual(v.member(composed), .number(JSONNumber(int: 1)))
        XCTAssertEqual(v.member(decomposed), .number(JSONNumber(int: 2)))
        XCTAssertNotEqual(JSONValue.string(composed), JSONValue.string(decomposed))
    }

    func testPatchOperationsAddressTheExactKey() throws {
        let composed = "\u{00E9}"
        let decomposed = "e\u{0301}"
        let doc = try JSONParser.parse("{\"\(composed)\":1}")
        let patch = JSONPatch(operations: [
            JSONPatchOperation(op: .add, path: JSONPointer(tokens: [decomposed]),
                               value: .number(JSONNumber(int: 2))),
        ])
        let result = try patch.apply(to: doc)
        XCTAssertEqual(result.objectValue?.count, 2)
        XCTAssertThrowsError(try JSONPatch(operations: [
            JSONPatchOperation(op: .remove, path: JSONPointer(tokens: [decomposed])),
        ]).apply(to: doc))
    }

    func testObjectEqualityAndHashIgnoreMemberOrder() {
        let one = JSONValue.number(JSONNumber(int: 1))
        let two = JSONValue.number(JSONNumber(int: 2))
        let a = JSONValue.object([JSONMember(key: "x", value: one), JSONMember(key: "y", value: two)])
        let b = JSONValue.object([JSONMember(key: "y", value: two), JSONMember(key: "x", value: one)])
        XCTAssertEqual(a, b)
        XCTAssertEqual(a.hashValue, b.hashValue)
    }

    // MARK: - Merge patch null

    func testCreateExactThrowsWhenTargetHasExplicitNull() throws {
        let from = try JSONParser.parse(#"{"a":1}"#)
        let to = try JSONParser.parse(#"{"a":null}"#)
        XCTAssertThrowsError(try JSONMergePatch.createExact(from: from, to: to)) { error in
            XCTAssertEqual((error as? JSONMergePatchError)?.pointer.string, "/a")
        }
        // Nulls inside arrays are values, not members, and are fine.
        let arr = try JSONParser.parse(#"{"a":[null]}"#)
        let patch = try JSONMergePatch.createExact(from: from, to: arr)
        XCTAssertEqual(JSONMergePatch(patch).apply(to: from), arr)
    }

    // MARK: - Bounded time and memory

    func testDiffOfLargeDisjointArraysIsBounded() throws {
        let n = 3_000
        let a = JSONValue.array((0..<n).map { .number(JSONNumber(int: Int64($0))) })
        let b = JSONValue.array((0..<n).map { .number(JSONNumber(int: Int64($0 + n))) })
        let start = Date()
        let patch = JSONPatch.diff(from: a, to: b, maxArrayCells: 1_000_000)
        XCTAssertLessThan(Date().timeIntervalSince(start), 10)
        XCTAssertEqual(try patch.apply(to: a), b)
    }

    func testDiffWithSingleChangeInLargeArrayIsFast() throws {
        let n = 20_000
        var elements = (0..<n).map { JSONValue.number(JSONNumber(int: Int64($0))) }
        let a = JSONValue.array(elements)
        elements[n / 2] = .string("changed")
        let b = JSONValue.array(elements)
        let start = Date()
        let patch = JSONPatch.diff(from: a, to: b)
        XCTAssertLessThan(Date().timeIntervalSince(start), 10)
        XCTAssertEqual(patch.operations.count, 2)
        XCTAssertEqual(try patch.apply(to: a), b)
    }

    func testManyAppendsApplyInLinearTime() throws {
        let ops = (0..<20_000).map { i in
            JSONPatchOperation(op: .add, path: JSONPointer(tokens: ["list", "-"]),
                               value: .number(JSONNumber(int: Int64(i))))
        }
        let doc = JSONValue.object([JSONMember(key: "list", value: .array([]))])
        let start = Date()
        let result = try JSONPatch(operations: ops).apply(to: doc)
        XCTAssertLessThan(Date().timeIntervalSince(start), 5)
        XCTAssertEqual(result.member("list")?.arrayValue?.count, 20_000)
    }

    func testMergeOfLargeObjectsIsBounded() {
        let members = (0..<5_000).map { JSONMember(key: "k\($0)", value: .number(JSONNumber(int: Int64($0)))) }
        let target = JSONValue.object(members)
        let patchMembers = (0..<5_000).map { JSONMember(key: "k\($0)", value: .number(JSONNumber(int: -1))) }
        let start = Date()
        let result = JSONMergePatch(.object(patchMembers)).apply(to: target)
        XCTAssertLessThan(Date().timeIntervalSince(start), 5)
        XCTAssertEqual(result.objectValue?.count, 5_000)
        let created = JSONMergePatch.create(from: target, to: result)
        XCTAssertEqual(created.objectValue?.count, 5_000)
    }

    // MARK: - Nesting depth

    func testParserDepthLimitIsConfigurable() throws {
        let deep = String(repeating: "[", count: 11) + String(repeating: "]", count: 11)
        XCTAssertThrowsError(try JSONParser.parse(deep, maxDepth: 10))
        XCTAssertNoThrow(try JSONParser.parse(deep, maxDepth: 11))
        XCTAssertNoThrow(try JSONParser.parse(deep))
    }

    func testDefaultDepthLimitRejectsHugeNesting() {
        let n = 100_000
        let deep = String(repeating: "[", count: n) + String(repeating: "]", count: n)
        XCTAssertThrowsError(try JSONParser.parse(deep))
        let deepObj = String(repeating: "{\"a\":", count: 2_000) + "1" + String(repeating: "}", count: 2_000)
        XCTAssertThrowsError(try JSONParser.parse(deepObj))
    }

    func testPatchDocumentDepthIsLimited() {
        let deep = "[{\"op\":\"add\",\"path\":\"/a\",\"value\":" + String(repeating: "[", count: 2_000)
            + String(repeating: "]", count: 2_000) + "}]"
        XCTAssertThrowsError(try JSONPatch(fromJSONString: deep))
    }

    // MARK: - Hostile pointers and indices

    func testHugeArrayIndexIsAnErrorNotACrash() {
        let doc = JSONValue.array([.null])
        let huge = String(repeating: "9", count: 40)
        XCTAssertThrowsError(try JSONPointer(tokens: [huge]).resolve(in: doc))
        XCTAssertNil(JSONPointer.parseArrayIndex(huge))
        let patch = JSONPatch(operations: [
            JSONPatchOperation(op: .add, path: JSONPointer(tokens: [huge]), value: .null),
        ])
        XCTAssertThrowsError(try patch.apply(to: doc))
    }

    func testSendableConformances() {
        func requireSendable<T: Sendable>(_: T.Type) {}
        requireSendable(JSONSerializer.self)
        requireSendable(JSONParser.self)
        requireSendable(JSONParseError.self)
        requireSendable(JSONPointerError.self)
        requireSendable(JSONPointerError.Kind.self)
        requireSendable(JSONPatchError.self)
        requireSendable(JSONPatchError.Kind.self)
        requireSendable(JSONMergePatchError.self)
    }
}
