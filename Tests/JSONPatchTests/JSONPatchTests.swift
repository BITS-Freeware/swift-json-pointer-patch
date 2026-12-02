import XCTest
@testable import JSONPatch

final class JSONPatchTests: XCTestCase {

    // MARK: - Helpers

    private func doc(_ s: String) throws -> JSONValue {
        try JSONParser.parse(Data(s.utf8))
    }

    private func patch(_ s: String) throws -> JSONPatch {
        try JSONPatch(fromJSONString: s)
    }

    private func apply(_ patchJSON: String, to docJSON: String) throws -> JSONValue {
        try patch(patchJSON).apply(to: doc(docJSON))
    }

    private func assertApply(_ patchJSON: String, to docJSON: String,
                             _ expectedJSON: String, file: StaticString = #filePath,
                             line: UInt = #line) throws {
        let result = try apply(patchJSON, to: docJSON)
        let expected = try doc(expectedJSON)
        XCTAssertEqual(result, expected, file: file, line: line)
    }

    // MARK: - RFC 6902 Appendix A examples

    /// A.1: add an object member.
    func testA1AddObjectMember() throws {
        try assertApply(
            #"[{"op":"add","path":"/baz","value":"qux"}]"#,
            to: #"{"foo":"bar"}"#,
            #"{"baz":"qux","foo":"bar"}"#
        )
    }

    /// A.2: add an array element.
    func testA2AddArrayElement() throws {
        try assertApply(
            #"[{"op":"add","path":"/foo/1","value":"qux"}]"#,
            to: #"{"foo":["bar","baz"]}"#,
            #"{"foo":["bar","qux","baz"]}"#
        )
    }

    /// A.3: remove an object member.
    func testA3RemoveObjectMember() throws {
        try assertApply(
            #"[{"op":"remove","path":"/baz"}]"#,
            to: #"{"baz":"qux","foo":"bar"}"#,
            #"{"foo":"bar"}"#
        )
    }

    /// A.4: remove an array element.
    func testA4RemoveArrayElement() throws {
        try assertApply(
            #"[{"op":"remove","path":"/foo/1"}]"#,
            to: #"{"foo":["bar","qux","baz"]}"#,
            #"{"foo":["bar","baz"]}"#
        )
    }

    /// A.5: replace a value.
    func testA5Replace() throws {
        try assertApply(
            #"[{"op":"replace","path":"/baz","value":"boo"}]"#,
            to: #"{"baz":"qux","foo":"bar"}"#,
            #"{"baz":"boo","foo":"bar"}"#
        )
    }

    /// A.6: move a value.
    func testA6MoveValue() throws {
        try assertApply(
            #"[{"op":"move","from":"/foo/waldo","path":"/qux/thud"}]"#,
            to: #"{"foo":{"bar":"baz","waldo":"fred"},"qux":{"corge":"grault"}}"#,
            #"{"foo":{"bar":"baz"},"qux":{"corge":"grault","thud":"fred"}}"#
        )
    }

    /// A.7: move an array element.
    func testA7MoveArrayElement() throws {
        try assertApply(
            #"[{"op":"move","from":"/foo/1","path":"/foo/3"}]"#,
            to: #"{"foo":["all","grass","cows","eat"]}"#,
            #"{"foo":["all","cows","eat","grass"]}"#
        )
    }

    /// A.8: test succeeds.
    func testA8TestSuccess() throws {
        let p = try patch(#"[{"op":"test","path":"/baz","value":"qux"},{"op":"test","path":"/foo/1","value":2}]"#)
        let d = try doc(#"{"baz":"qux","foo":["a",2,"c"]}"#)
        let result = try p.apply(to: d)
        XCTAssertEqual(result, d)
    }

    /// A.9: test fails.
    func testA9TestError() throws {
        let p = try patch(#"[{"op":"test","path":"/baz","value":"bar"}]"#)
        let d = try doc(#"{"baz":"qux"}"#)
        XCTAssertThrowsError(try p.apply(to: d)) { error in
            guard let e = error as? JSONPatchError else { return XCTFail("wrong error type") }
            XCTAssertEqual(e.kind, .testFailed)
            XCTAssertEqual(e.operationIndex, 0)
        }
    }

    /// A.10: add a nested member.
    func testA10AddNestedMember() throws {
        try assertApply(
            #"[{"op":"add","path":"/child","value":{"grandchild":{}}}]"#,
            to: #"{"foo":"bar"}"#,
            #"{"foo":"bar","child":{"grandchild":{}}}"#
        )
    }

    /// A.11: ignore unrecognized elements.
    func testA11IgnoreUnrecognized() throws {
        try assertApply(
            #"[{"op":"add","path":"/baz","value":"qux","xyz":123}]"#,
            to: #"{"foo":"bar"}"#,
            #"{"foo":"bar","baz":"qux"}"#
        )
    }

    /// A.12: add to a nonexistent target (parent missing).
    func testA12AddNonexistentTarget() throws {
        let p = try patch(#"[{"op":"add","path":"/baz/bat","value":"qux"}]"#)
        let d = try doc(#"{"foo":"bar"}"#)
        XCTAssertThrowsError(try p.apply(to: d)) { error in
            guard let e = error as? JSONPatchError else { return XCTFail("wrong error type") }
            XCTAssertEqual(e.kind, .targetDoesNotExist)
        }
    }

    /// A.13: a patch document with a duplicate `op` member is invalid.
    /// The JSON parser rejects duplicate keys, so this surfaces as a parse error.
    func testA13InvalidPatchDocument() throws {
        XCTAssertThrowsError(try patch(#"[{"op":"add","path":"/baz","value":"qux","op":"remove"}]"#)) { error in
            guard error is JSONParseError else { return XCTFail("expected JSONParseError, got \(error)") }
        }
    }

    /// A.14: `~` escape ordering — `/~01` unescapes to key `~1`.
    func testA14EscapeOrdering() throws {
        let p = try patch(#"[{"op":"test","path":"/~01","value":10}]"#)
        let d = try doc(#"{"\/":9,"~1":10}"#)
        let result = try p.apply(to: d)
        XCTAssertEqual(result, d)
    }

    /// A.15: compare a string against a number — must fail.
    func testA15StringVsNumber() throws {
        let p = try patch(#"[{"op":"test","path":"/~01","value":"10"}]"#)
        let d = try doc(#"{"\/":9,"~1":10}"#)
        XCTAssertThrowsError(try p.apply(to: d)) { error in
            guard let e = error as? JSONPatchError else { return XCTFail("wrong error type") }
            XCTAssertEqual(e.kind, .testFailed)
        }
    }

    /// A.16: add an array value.
    func testA16AddArrayValue() throws {
        try assertApply(
            #"[{"op":"add","path":"/foo/-","value":["abc","def"]}]"#,
            to: #"{"foo":["bar"]}"#,
            #"{"foo":["bar",["abc","def"]]}"#
        )
    }

    // MARK: - Root operations

    /// Add at the root replaces the whole document.
    func testAddAtRoot() throws {
        try assertApply(
            #"[{"op":"add","path":"","value":{"a":1}}]"#,
            to: #"{"foo":"bar"}"#,
            #"{"a":1}"#
        )
    }

    /// Replace at the root replaces the whole document.
    func testReplaceAtRoot() throws {
        try assertApply(
            #"[{"op":"replace","path":"","value":42}]"#,
            to: #"{"foo":"bar"}"#,
            #"42"#
        )
    }

    /// Test at the root compares the whole document.
    func testTestAtRoot() throws {
        let p = try patch(#"[{"op":"test","path":"","value":{"a":1}}]"#)
        let d = try doc(#"{"a":1}"#)
        let result = try p.apply(to: d)
        XCTAssertEqual(result, d)
    }

    /// Remove at the root is an error.
    func testRemoveAtRoot() throws {
        let p = try patch(#"[{"op":"remove","path":""}]"#)
        let d = try doc(#"{"foo":"bar"}"#)
        XCTAssertThrowsError(try p.apply(to: d)) { error in
            guard let e = error as? JSONPatchError else { return XCTFail("wrong error type") }
            XCTAssertEqual(e.kind, .cannotModifyRoot)
        }
    }

    // MARK: - Array edge cases

    /// Add at an index equal to the array length appends.
    func testAddAtIndexEqualToLength() throws {
        try assertApply(
            #"[{"op":"add","path":"/foo/2","value":"qux"}]"#,
            to: #"{"foo":["bar","baz"]}"#,
            #"{"foo":["bar","baz","qux"]}"#
        )
    }

    /// Add at an index beyond the array length is an error.
    func testAddIndexBeyondLength() throws {
        let p = try patch(#"[{"op":"add","path":"/foo/5","value":"qux"}]"#)
        let d = try doc(#"{"foo":["bar","baz"]}"#)
        XCTAssertThrowsError(try p.apply(to: d)) { error in
            guard let e = error as? JSONPatchError else { return XCTFail("wrong error type") }
            XCTAssertEqual(e.kind, .invalidArrayIndex)
        }
    }

    /// Add with a leading-zero index is an error.
    func testAddLeadingZeroIndex() throws {
        let p = try patch(#"[{"op":"add","path":"/foo/01","value":"qux"}]"#)
        let d = try doc(#"{"foo":["bar","baz"]}"#)
        XCTAssertThrowsError(try p.apply(to: d)) { error in
            guard let e = error as? JSONPatchError else { return XCTFail("wrong error type") }
            XCTAssertEqual(e.kind, .invalidArrayIndex)
        }
    }

    /// Remove from an empty array is an error.
    func testRemoveFromEmptyArray() throws {
        let p = try patch(#"[{"op":"remove","path":"/foo/0"}]"#)
        let d = try doc(#"{"foo":[]}"#)
        XCTAssertThrowsError(try p.apply(to: d)) { error in
            guard let e = error as? JSONPatchError else { return XCTFail("wrong error type") }
            XCTAssertEqual(e.kind, .invalidArrayIndex)
        }
    }

    // MARK: - Move edge cases

    /// Move a value into one of its own children is an error.
    func testMoveIntoOwnChild() throws {
        let p = try patch(#"[{"op":"move","from":"/foo","path":"/foo/bar"}]"#)
        let d = try doc(#"{"foo":{"a":1}}"#)
        XCTAssertThrowsError(try p.apply(to: d)) { error in
            guard let e = error as? JSONPatchError else { return XCTFail("wrong error type") }
            XCTAssertEqual(e.kind, .moveIntoChild)
        }
    }

    /// Move to the same location is a no-op.
    func testMoveToSameLocation() throws {
        let p = try patch(#"[{"op":"move","from":"/foo","path":"/foo"}]"#)
        let d = try doc(#"{"foo":"bar","baz":"qux"}"#)
        let result = try p.apply(to: d)
        XCTAssertEqual(result, d)
    }

    /// Move from a nonexistent location is an error.
    func testMoveFromNonexistent() throws {
        let p = try patch(#"[{"op":"move","from":"/nope","path":"/foo"}]"#)
        let d = try doc(#"{"foo":"bar"}"#)
        XCTAssertThrowsError(try p.apply(to: d)) { error in
            guard let e = error as? JSONPatchError else { return XCTFail("wrong error type") }
            XCTAssertEqual(e.kind, .targetDoesNotExist)
        }
    }

    // MARK: - Copy

    /// Copy a value.
    func testCopyValue() throws {
        try assertApply(
            #"[{"op":"copy","from":"/foo","path":"/bar"}]"#,
            to: #"{"foo":"bar"}"#,
            #"{"foo":"bar","bar":"bar"}"#
        )
    }

    /// Copy from a nonexistent location is an error.
    func testCopyFromNonexistent() throws {
        let p = try patch(#"[{"op":"copy","from":"/nope","path":"/foo"}]"#)
        let d = try doc(#"{"foo":"bar"}"#)
        XCTAssertThrowsError(try p.apply(to: d)) { error in
            guard let e = error as? JSONPatchError else { return XCTFail("wrong error type") }
            XCTAssertEqual(e.kind, .targetDoesNotExist)
        }
    }

    // MARK: - Atomicity (RFC 6902 section 5)

    /// A failing operation leaves the document unchanged.
    func testAtomicityNoPartialChanges() throws {
        let p = try patch(#"[{"op":"replace","path":"/a","value":1},{"op":"test","path":"/b","value":"nope"}]"#)
        let d = try doc(#"{"a":0,"b":"yes"}"#)
        XCTAssertThrowsError(try p.apply(to: d))
        // The document must be unchanged: the caller still holds `d`.
        XCTAssertEqual(d, try doc(#"{"a":0,"b":"yes"}"#))
    }

    /// A failing second operation means the first is not applied either.
    func testAtomicityFirstOpNotApplied() throws {
        let p = try patch(#"[{"op":"add","path":"/c","value":3},{"op":"remove","path":"/missing"}]"#)
        let d = try doc(#"{"a":1}"#)
        XCTAssertThrowsError(try p.apply(to: d))
        XCTAssertEqual(d, try doc(#"{"a":1}"#))
    }

    // MARK: - Parsing errors

    /// A patch document that is not an array is an error.
    func testInvalidPatchDocument() throws {
        XCTAssertThrowsError(try patch(#"{"op":"add","path":"/a","value":1}"#)) { error in
            guard let e = error as? JSONPatchError else { return XCTFail("wrong error type") }
            XCTAssertEqual(e.kind, .invalidPatchDocument)
        }
    }

    /// An unknown operation is an error.
    func testUnknownOperation() throws {
        XCTAssertThrowsError(try patch(#"[{"op":"frobnicate","path":"/a"}]"#)) { error in
            guard let e = error as? JSONPatchError else { return XCTFail("wrong error type") }
            XCTAssertEqual(e.kind, .unknownOperation)
        }
    }

    /// A missing `path` is an error.
    func testMissingPath() throws {
        XCTAssertThrowsError(try patch(#"[{"op":"add","value":1}]"#)) { error in
            guard let e = error as? JSONPatchError else { return XCTFail("wrong error type") }
            XCTAssertEqual(e.kind, .missingField)
        }
    }

    /// A missing `value` for `add` is an error.
    func testMissingValueForAdd() throws {
        XCTAssertThrowsError(try patch(#"[{"op":"add","path":"/a"}]"#)) { error in
            guard let e = error as? JSONPatchError else { return XCTFail("wrong error type") }
            XCTAssertEqual(e.kind, .missingField)
        }
    }

    /// A missing `from` for `move` is an error.
    func testMissingFromForMove() throws {
        XCTAssertThrowsError(try patch(#"[{"op":"move","path":"/a"}]"#)) { error in
            guard let e = error as? JSONPatchError else { return XCTFail("wrong error type") }
            XCTAssertEqual(e.kind, .missingField)
        }
    }

    /// An operation that is not an object is an error.
    func testOperationNotAnObject() throws {
        XCTAssertThrowsError(try patch(#"[1]"#)) { error in
            guard let e = error as? JSONPatchError else { return XCTFail("wrong error type") }
            XCTAssertEqual(e.kind, .invalidPatchDocument)
        }
    }

    // MARK: - Equality (RFC 6902 section 4.6)

    /// `test` compares numbers by value: `1` equals `1.0`.
    func testTestNumbersEqualByValue() throws {
        let p = try patch(#"[{"op":"test","path":"/a","value":1.0}]"#)
        let d = try doc(#"{"a":1}"#)
        let result = try p.apply(to: d)
        XCTAssertEqual(result, d)
    }

    /// `test` compares objects without regard to member order.
    func testTestObjectOrderIgnored() throws {
        let p = try patch(#"[{"op":"test","path":"","value":{"b":2,"a":1}}]"#)
        let d = try doc(#"{"a":1,"b":2}"#)
        let result = try p.apply(to: d)
        XCTAssertEqual(result, d)
    }
}
