import XCTest
@testable import JSONPatch

/// Unit tests for `JSONPointer` (RFC 6901): the section 5.1 and section 6
/// examples, escaping, array-index rules, and error cases.
final class JSONPointerTests: XCTestCase {
    // The RFC 6901 section 5.1 example document.
    static let doc: JSONValue = try! JSONParser.parse(#"""
    {
       "foo": ["bar", "baz"],
       "": 0,
       "a/b": 1,
       "c%d": 2,
       "e^f": 3,
       "g|h": 4,
       "i\\j": 5,
       "k\"l": 6,
       " ": 7,
       "m~n": 8
    }
    """#)

    // MARK: - Section 5.1 examples (JSON string form)

    func testSection51Examples() throws {
        // pointer string -> expected value
        let cases: [(String, JSONValue)] = [
            ("", Self.doc),
            ("/foo", try! JSONParser.parse(#"["bar","baz"]"#)),
            ("/foo/0", .string("bar")),
            ("/", .number(JSONNumber(int:0))),
            ("/a~1b", .number(JSONNumber(int:1))),
            ("/c%d", .number(JSONNumber(int:2))),
            ("/e^f", .number(JSONNumber(int:3))),
            ("/g|h", .number(JSONNumber(int:4))),
            ("/i\\j", .number(JSONNumber(int:5))),
            ("/k\"l", .number(JSONNumber(int:6))),
            ("/ ", .number(JSONNumber(int:7))),
            ("/m~0n", .number(JSONNumber(int:8))),
        ]
        for (ptr, expected) in cases {
            let p = try JSONPointer(string: ptr)
            let value = try p.resolve(in: Self.doc)
            XCTAssertEqual(value, expected, "pointer \(ptr.debugDescription)")
        }
    }

    // MARK: - Section 6 examples (URI fragment form)

    func testSection6Examples() throws {
        let cases: [(String, JSONValue)] = [
            ("#", Self.doc),
            ("#/foo", try! JSONParser.parse(#"["bar","baz"]"#)),
            ("#/foo/0", .string("bar")),
            ("#/", .number(JSONNumber(int:0))),
            ("#/a~1b", .number(JSONNumber(int:1))),
            ("#/c%25d", .number(JSONNumber(int:2))),
            ("#/e%5Ef", .number(JSONNumber(int:3))),
            ("#/g%7Ch", .number(JSONNumber(int:4))),
            ("#/i%5Cj", .number(JSONNumber(int:5))),
            ("#/k%22l", .number(JSONNumber(int:6))),
            ("#/%20", .number(JSONNumber(int:7))),
            ("#/m~0n", .number(JSONNumber(int:8))),
        ]
        for (frag, expected) in cases {
            let p = try JSONPointer(uriFragment: frag)
            let value = try p.resolve(in: Self.doc)
            XCTAssertEqual(value, expected, "fragment \(frag.debugDescription)")
        }
    }

    // MARK: - Escaping round-trips

    func testEscapingRoundTrip() throws {
        // Keys that contain ~ and / must round-trip through the pointer.
        let keys = ["a/b", "m~n", "a~1b", "a~0b", "x/y~z", ""]
        let obj = JSONValue.object(keys.map { JSONMember(key: $0, value: .number(JSONNumber(int:1))) })
        for key in keys {
            let p = try JSONPointer(string: "/" + key.replacingOccurrences(of: "~", with: "~0").replacingOccurrences(of: "/", with: "~1"))
            let value = try p.resolve(in: obj)
            XCTAssertEqual(value, JSONValue.number(JSONNumber(int:1)), "key \(key.debugDescription)")
        }
    }

    func testStringFormEscapesTildeAndSlash() throws {
        let p = try JSONPointer(string: "/a~1b")
        XCTAssertEqual(p.tokens, ["a/b"])
        XCTAssertEqual(p.string, "/a~1b")
    }

    func testTilde01UnescapesToTilde1() throws {
        // "~01" must unescape to "~1" (not "/").
        let p = try JSONPointer(string: "/~01")
        XCTAssertEqual(p.tokens, ["~1"])
    }

    func testStringFormEscapesLiteralTilde1() throws {
        // A literal key "~1" must serialize to "~01".
        let p = JSONPointer(tokens: ["~1"])
        XCTAssertEqual(p.string, "/~01")
    }

    // MARK: - URI fragment round-trip

    func testUriFragmentRoundTrip() throws {
        let p = try JSONPointer(string: "/e^f")
        XCTAssertEqual(p.uriFragment, "#/e%5Ef")
        let p2 = try JSONPointer(uriFragment: p.uriFragment)
        XCTAssertEqual(p2, p)
    }

    func testUriFragmentWholeDocument() throws {
        let p = try JSONPointer(uriFragment: "#")
        XCTAssertEqual(p.tokens, [])
        XCTAssertEqual(p.string, "")
    }

    func testUriFragmentRejectsMissingHash() {
        XCTAssertThrowsError(try JSONPointer(uriFragment: "/foo"))
    }

    // MARK: - Array index rules

    func testArrayIndexNoLeadingZeros() {
        XCTAssertEqual(JSONPointer.parseArrayIndex("0"), 0)
        XCTAssertEqual(JSONPointer.parseArrayIndex("10"), 10)
        XCTAssertNil(JSONPointer.parseArrayIndex("01"), "leading zero rejected")
        XCTAssertNil(JSONPointer.parseArrayIndex("00"), "leading zero rejected")
        XCTAssertNil(JSONPointer.parseArrayIndex(""), "empty rejected")
        XCTAssertNil(JSONPointer.parseArrayIndex("-"), "- is not an index")
        XCTAssertNil(JSONPointer.parseArrayIndex("1a"), "non-digit rejected")
        XCTAssertNil(JSONPointer.parseArrayIndex("-1"), "negative rejected")
    }

    func testArrayIndexOutOfRange() throws {
        let arr = try JSONParser.parse("[1,2,3]")
        XCTAssertThrowsError(try JSONPointer(string: "/3").resolve(in: arr)) { error in
            XCTAssertEqual((error as? JSONPointerError)?.kind, .indexOutOfRange)
        }
    }

    func testArrayIndexLeadingZeroRejected() throws {
        let arr = try JSONParser.parse("[1,2,3]")
        XCTAssertThrowsError(try JSONPointer(string: "/01").resolve(in: arr)) { error in
            XCTAssertEqual((error as? JSONPointerError)?.kind, .invalidArrayIndex)
        }
    }

    func testArrayNonNumericTokenRejected() throws {
        let arr = try JSONParser.parse("[1,2,3]")
        XCTAssertThrowsError(try JSONPointer(string: "/foo").resolve(in: arr)) { error in
            XCTAssertEqual((error as? JSONPointerError)?.kind, .invalidArrayIndex)
        }
    }

    // MARK: - "-" past the end

    func testPastEndFailsOnResolve() throws {
        let arr = try JSONParser.parse("[1,2,3]")
        XCTAssertThrowsError(try JSONPointer(string: "/-").resolve(in: arr)) { error in
            XCTAssertEqual((error as? JSONPointerError)?.kind, .pastEnd)
        }
    }

    func testPastEndParentAndLast() throws {
        let arr = try JSONParser.parse("[1,2,3]")
        let (parent, last) = try JSONPointer(string: "/-").resolveParentAndLast(in: arr)
        XCTAssertEqual(parent, arr)
        XCTAssertEqual(last, "-")
    }

    // MARK: - Error cases name the token

    func testMissingKeyNamesToken() throws {
        let obj = try JSONParser.parse(#"{"a":{"b":{"d":1}}}"#)
        XCTAssertThrowsError(try JSONPointer(string: "/a/b/c").resolve(in: obj)) { error in
            guard let e = error as? JSONPointerError else { return XCTFail("wrong error type") }
            XCTAssertEqual(e.kind, .missingKey)
            XCTAssertEqual(e.token, "c")
        }
    }

    func testWrongTypeNamesToken() throws {
        let v = JSONValue.string("hello")
        XCTAssertThrowsError(try JSONPointer(string: "/x").resolve(in: v)) { error in
            guard let e = error as? JSONPointerError else { return XCTFail("wrong error type") }
            XCTAssertEqual(e.kind, .wrongType)
            XCTAssertEqual(e.token, "x")
        }
    }

    func testInvalidSyntaxWholePointer() {
        XCTAssertThrowsError(try JSONPointer(string: "foo")) { error in
            XCTAssertEqual((error as? JSONPointerError)?.kind, .invalidSyntax)
        }
        XCTAssertThrowsError(try JSONPointer(string: "foo/bar"))
    }

    func testWholeDocumentPointer() throws {
        let p = try JSONPointer(string: "")
        XCTAssertEqual(p.tokens, [])
        let v = try p.resolve(in: Self.doc)
        XCTAssertEqual(v, Self.doc)
    }

    // MARK: - Nested resolution

    func testNestedResolution() throws {
        let v = try JSONParser.parse(#"{"a":{"b":[10,{"c":true}]}}"#)
        let p = try JSONPointer(string: "/a/b/1/c")
        XCTAssertEqual(try p.resolve(in: v), JSONValue.bool(true))
    }
}
