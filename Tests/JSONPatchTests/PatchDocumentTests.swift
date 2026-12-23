import Foundation
import XCTest
@testable import JSONPatch

/// Patches as JSON documents, long patches, and moves.
final class PatchDocumentTests: XCTestCase {
    private func patched(_ document: String, _ patch: String) throws -> String {
        JSONSerializer.serialize(try JSONPatch(fromJSONString: patch).apply(to: JSONParser.parse(document)))
    }

    private func kind(_ document: String, _ patch: String) -> JSONPatchError.Kind? {
        do { _ = try patched(document, patch) } catch { return (error as? JSONPatchError)?.kind }
        return nil
    }

    // MARK: - JSON form

    func testPatchWritesItsJSONForm() throws {
        let text = #"[{"op":"add","path":"/a~1b","value":null},{"op":"remove","path":""},{"op":"move","from":"/x","path":"/y"},"#
            + #"{"op":"copy","from":"/x","path":"/y"},{"op":"replace","path":"/z","value":[1]},{"op":"test","path":"/z","value":{"k":1}}]"#
        let patch = try JSONPatch(fromJSONString: text)
        XCTAssertEqual(JSONSerializer.serialize(patch.jsonValue), text)
        XCTAssertEqual(try JSONPatch(patch.jsonValue), patch)
        XCTAssertEqual(try JSONDecoder().decode(JSONPatch.self, from: JSONEncoder().encode(patch)), patch)
        XCTAssertThrowsError(try JSONDecoder().decode(JSONPatch.self, from: Data(#"[{"op":"add"}]"#.utf8))) { XCTAssertTrue($0 is DecodingError) }
    }

    func testMergePatchAndPointerAreCodable() throws {
        struct Request: Codable, Equatable { var patch: JSONMergePatch; var at: JSONPointer }
        let request = Request(patch: try JSONMergePatch(fromJSONString: #"{"a":null}"#), at: JSONPointer(tokens: ["a/b"]))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(request)
        XCTAssertEqual(String(decoding: data, as: UTF8.self), #"{"at":"/a~1b","patch":{"a":null}}"#)
        XCTAssertEqual(try JSONDecoder().decode(Request.self, from: data), request)
        XCTAssertThrowsError(try JSONDecoder().decode([JSONPointer].self, from: Data(#"["a"]"#.utf8))) { XCTAssertTrue($0 is DecodingError) }
    }

    func testABadPointerInAPatchNamesItsOperation() {
        for patch in [#"[{"op":"remove","path":"/a"},{"op":"remove","path":"a"}]"#, #"[{"op":"remove","path":"/a"},{"op":"copy","from":"/~2","path":"/a"}]"#] {
            XCTAssertThrowsError(try JSONPatch(fromJSONString: patch)) {
                XCTAssertEqual(($0 as? JSONPatchError)?.kind, .invalidPatchDocument)
                XCTAssertEqual(($0 as? JSONPatchError)?.operationIndex, 1)
            }
        }
    }

    func testKeyStrategiesLeaveDataAlone() throws {
        struct Model: Codable { var someData: JSONValue }
        let encoder = JSONEncoder(), decoder = JSONDecoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let value = JSONValue.object([JSONMember(key: "camelCase", value: .object([JSONMember(key: "snake_case", value: .null)]))])
        let data = try encoder.encode(Model(someData: value))
        XCTAssertEqual(String(decoding: data, as: UTF8.self), #"{"some_data":{"camelCase":{"snake_case":null}}}"#)
        XCTAssertEqual(try decoder.decode(Model.self, from: data).someData, value)
    }

    // MARK: - Applying

    func testMovingAValueOntoItselfChangesNothing() throws {
        XCTAssertEqual(try patched(#"{"a":1,"b":2}"#, #"[{"op":"move","from":"/a","path":"/a"}]"#), #"{"a":1,"b":2}"#)
        XCTAssertEqual(try patched("[1]", #"[{"op":"move","from":"","path":""}]"#), "[1]")
        XCTAssertEqual(kind("[1]", #"[{"op":"move","from":"/1","path":"/1"}]"#), .targetDoesNotExist)
        XCTAssertEqual(kind(#"{"a":{}}"#, #"[{"op":"move","from":"/a","path":"/a/b"}]"#), .moveIntoChild)
        XCTAssertEqual(try patched(#"{"a":[1],"b":2}"#, #"[{"op":"move","from":"/a","path":""}]"#), "[1]")
    }

    func testEditsOfOpenedContainersAreVisibleEverywhere() throws {
        // Each operation reads what the ones before it wrote.
        XCTAssertEqual(try patched(#"{"a":{"x":1},"l":[[0]]}"#, #"""
            [{"op":"add","path":"/a/y","value":{"z":[]}}, {"op":"add","path":"/a/y/z/-","value":7},
             {"op":"copy","from":"/a","path":"/l/0/0"}, {"op":"remove","path":"/a/x"}, {"op":"add","path":"/a/x","value":2},
             {"op":"test","path":"/l","value":[[{"x":1,"y":{"z":[7]}},0]]}, {"op":"move","from":"/a/y","path":"/l/-"},
             {"op":"replace","path":"/l/1/z/0","value":8}, {"op":"test","path":"","value":{"a":{"x":2},"l":[[{"x":1,"y":{"z":[7]}},0],{"z":[8]}]}}]
            """#), #"{"a":{"x":2},"l":[[{"x":1,"y":{"z":[7]}},0],{"z":[8]}]}"#)
    }

    func testRepeatedKeysBuiltInCode() throws {
        // The parser refuses them. The first one counts, and removing it
        // uncovers the next, however many lookups came before.
        let document = JSONValue.object([1, 2, 3].map { JSONMember(key: "a", value: .number(JSONNumber(int: $0))) })
        let test = JSONPatchOperation(op: .test, path: JSONPointer(tokens: ["a"]), value: .number(JSONNumber(int: 1)))
        let remove = JSONPatchOperation(op: .remove, path: JSONPointer(tokens: ["a"]))
        let patch = JSONPatch(operations: Array(repeating: test, count: 10) + [remove])
        XCTAssertEqual(try patch.apply(to: document).objectValue?.map(\.value.numberValue?.intValue), [2, 3])
    }

    func testManyEditsOfALargeObjectTakeLinearTime() throws {
        // A search from the first member for each edit takes minutes here.
        let count = 60_000
        let pointers = (0..<count).map { JSONPointer(tokens: ["key number \($0)"]) }
        let edits = pointers.map { JSONPatchOperation(op: .add, path: $0, value: .null) }
            + pointers.map { JSONPatchOperation(op: .replace, path: $0, value: .bool(true)) }
            + pointers.dropLast().map { JSONPatchOperation(op: .remove, path: $0) }
        let start = Date()
        let result = try JSONPatch(operations: edits).apply(to: .object([]))
        XCTAssertLessThan(Date().timeIntervalSince(start), 30)
        XCTAssertEqual(result, .object([JSONMember(key: "key number \(count - 1)", value: .bool(true))]))
    }

    // MARK: - Diff

    func testAChangedElementIsDiffedInPlace() throws {
        let from = try JSONParser.parse(#"[{"id":1,"name":"a"},{"id":2,"name":"b"},3,4]"#)
        let to = try JSONParser.parse(#"[{"id":1,"name":"a"},{"id":2,"name":"c"},5]"#)
        XCTAssertEqual(JSONSerializer.serialize(JSONPatch.diff(from: from, to: to).jsonValue),
                       #"[{"op":"replace","path":"/1/name","value":"c"},{"op":"replace","path":"/2","value":5},{"op":"remove","path":"/3"}]"#)
    }

    func testDeeplyNestedArraysDiffInLinearTime() throws {
        func nested(_ leaf: String) throws -> JSONValue {
            try JSONParser.parse(String(repeating: "[", count: 900) + leaf + String(repeating: "]", count: 900))
        }
        let wide = (0..<20_000).map(String.init).joined(separator: ",")
        let from = try nested(wide), to = try nested(wide + ",1")
        let start = Date()
        let patch = JSONPatch.diff(from: from, to: to)
        XCTAssertLessThan(Date().timeIntervalSince(start), 30)
        XCTAssertEqual(try patch.apply(to: from), to)
    }

    // MARK: - Strictness

    func testInvalidPercentEncodingInFragments() throws {
        for bad in ["#/%", "#/%4", "#/%zz", "#/a%2", "#%"] { XCTAssertThrowsError(try JSONPointer(uriFragment: bad), bad) }
        XCTAssertEqual(try JSONPointer(uriFragment: "#/%25%41").tokens, ["%A"])
    }

    func testOverlongUTF8IsRefused() {
        for bytes: [UInt8] in [[0xC0, 0xAF], [0xC1, 0xBF], [0xE0, 0x80, 0xAF], [0xE0, 0x9F, 0xBF], [0xF0, 0x80, 0x80, 0xAF], [0xF0, 0x8F, 0xBF, 0xBF],
                               [0xED, 0xA0, 0x80], [0xF4, 0x90, 0x80, 0x80]] {
            XCTAssertThrowsError(try JSONParser.parse(Data([0x22] + bytes + [0x22])), "\(bytes)")
        }
        for scalar: Unicode.Scalar in ["\u{80}", "\u{7FF}", "\u{800}", "\u{D7FF}", "\u{E000}", "\u{FFFF}", "\u{10000}", "\u{10FFFF}"] {
            XCTAssertEqual(try JSONParser.parse(Data("\"\(scalar)\"".utf8)), .string(String(scalar)))
        }
    }
}
