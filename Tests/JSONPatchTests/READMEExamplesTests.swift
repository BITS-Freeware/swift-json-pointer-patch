import XCTest
import Foundation
@testable import JSONPatch

/// Runs the examples from README.md against the real API so the
/// documented snippets stay honest.
final class READMEExamplesTests: XCTestCase {

    func testParseAndSerialize() throws {
        let value = try JSONParser.parse(#"{"name": "alice", "age": 30}"#)
        let compact = JSONSerializer.serialize(value)
        XCTAssertEqual(compact, #"{"name":"alice","age":30}"#)
        _ = JSONSerializer.serializePretty(value)
    }

    func testJSONPointer() throws {
        let value = try JSONParser.parse(#"{"name": "alice", "age": 30}"#)
        let pointer = try JSONPointer(string: "/name")
        let byTokens = JSONPointer(tokens: ["name"])
        let byFragment = try JSONPointer(uriFragment: "#/name")
        XCTAssertEqual(try pointer.resolve(in: value), .string("alice"))
        XCTAssertEqual(byTokens, pointer)
        XCTAssertEqual(byFragment, pointer)
    }

    func testJSONPatch() throws {
        let value = try JSONParser.parse(#"{"name": "alice", "age": 30}"#)
        let patch = JSONPatch(operations: [
            JSONPatchOperation(op: .replace, path: JSONPointer(tokens: ["age"]),
                               value: .number(JSONNumber(int: 31))),
            JSONPatchOperation(op: .add, path: JSONPointer(tokens: ["city"]),
                               value: .string("Paris")),
        ])
        let decoded = try JSONPatch(fromJSONString: #"[{"op": "replace", "path": "/age", "value": 31}]"#)
        XCTAssertEqual(decoded.operations.count, 1)
        let updated = try patch.apply(to: value)
        XCTAssertEqual(updated.member("city"), .string("Paris"))
        XCTAssertEqual(updated.member("age"), .number(JSONNumber(int: 31)))
    }

    func testJSONMergePatch() throws {
        let value = try JSONParser.parse(#"{"name": "alice", "age": 30}"#)
        let merge = try JSONMergePatch(fromJSONString: #"{"age": null, "city": "Paris"}"#)
        let merged = merge.apply(to: value)
        XCTAssertNil(merged.member("age"))
        XCTAssertEqual(merged.member("city"), .string("Paris"))
        XCTAssertEqual(merged.member("name"), .string("alice"))

        let updated = try JSONParser.parse(#"{"name": "alice", "age": 31, "city": "Paris"}"#)
        let diffValue = JSONMergePatch.create(from: value, to: updated)
        let diff = JSONMergePatch(diffValue)
        XCTAssertEqual(diff.apply(to: value), updated)
    }

    func testDiff() throws {
        let value = try JSONParser.parse(#"{"name": "alice", "age": 30}"#)
        let updated = try JSONParser.parse(#"{"name": "alice", "age": 31, "city": "Paris"}"#)
        let patch = JSONPatch.diff(from: value, to: updated)
        let result = try patch.apply(to: value)
        XCTAssertEqual(result, updated)
    }

    func testCodableBridging() throws {
        struct User: Codable, Equatable {
            var name: String
            var age: Int
        }
        let user = User(name: "alice", age: 30)
        let value = try user.asJSONValue()
        let back = try User.fromJSONValue(value)
        XCTAssertEqual(back, user)

        let before = try user.asJSONValue()
        let after = try User(name: "bob", age: 31).asJSONValue()
        let patch = JSONPatch.diff(from: before, to: after)
        let patched = try patch.apply(to: before)
        let updatedUser = try User.fromJSONValue(patched)
        XCTAssertEqual(updatedUser, User(name: "bob", age: 31))
    }

    /// The README says integers in the `Int64` range are exact and larger
    /// ones, including those that fit an unsigned 64-bit integer, are `Double`.
    func testIntegerRangeKeptExact() throws {
        let kinds = try ["9223372036854775807", "-9223372036854775808", "9223372036854775808",
                         "18446744073709551615"].map { text -> JSONNumber.Kind in
            guard case .number(let n) = try JSONParser.parse(text) else { throw CocoaError(.coderInvalidValue) }
            return n.kind
        }
        XCTAssertEqual(kinds[0], .int(.max))
        XCTAssertEqual(kinds[1], .int(.min))
        XCTAssertEqual(kinds[2], .double(9223372036854775808))
        XCTAssertEqual(kinds[3], .double(18446744073709551615))
    }
}
