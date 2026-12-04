import XCTest
@testable import JSONPatch

/// Regression tests from the verification pass over the audit fixes:
/// pointer fragments with a byte order mark, copy amplification, nesting
/// created by patches, and diff and merge-patch cost on deep documents.
final class VerificationTests: XCTestCase {
    private func int(_ i: Int) -> JSONValue { .number(JSONNumber(int: Int64(i))) }

    /// `depth` nested arrays: depth 1 is `[]`.
    private func chain(_ depth: Int) -> JSONValue {
        var v = JSONValue.array([])
        for _ in 1..<depth { v = .array([v]) }
        return v
    }

    // MARK: - URI fragments

    func testFragmentWithLeadingByteOrderMarkIsNotAPointer() throws {
        // U+FEFF before the "/" means the decoded pointer does not start
        // with "/"; it must not be dropped as if it were a file BOM.
        XCTAssertThrowsError(try JSONPointer(uriFragment: "#%EF%BB%BF/a"))
        let p = try JSONPointer(uriFragment: "#/%EF%BB%BFa")
        XCTAssertEqual(p.tokens.first.map { Array($0.unicodeScalars.map(\.value)) }, [0xFEFF, 0x61])
    }

    // MARK: - Copy amplification

    func testRepeatedRootCopyCannotBuildAnExponentialDocument() throws {
        // Each copy doubles the document; 64 of them would be 2^64 values.
        let ops = Array(repeating: #"{"op":"copy","from":"","path":"/-"}"#, count: 64)
        let patch = try JSONPatch(fromJSONString: "[" + ops.joined(separator: ",") + "]")
        XCTAssertThrowsError(try patch.apply(to: .array([]))) { error in
            XCTAssertEqual((error as? JSONPatchError)?.kind, .limitExceeded)
        }
    }

    func testCopyBudgetIsConfigurable() throws {
        let doc = JSONValue.object([JSONMember(key: "a", value: .array((0..<10).map(int)))])
        let patch = try JSONPatch(fromJSONString: #"[{"op":"copy","from":"/a","path":"/b"}]"#)
        // The copied array is 11 values (the array and its 10 elements).
        XCTAssertThrowsError(try patch.apply(to: doc, maxCopiedNodes: 10))
        let result = try patch.apply(to: doc, maxCopiedNodes: 11)
        XCTAssertEqual(result.member("b"), doc.member("a"))
        XCTAssertEqual(try patch.apply(to: doc), result)
    }

    // MARK: - Nesting depth created by a patch

    func testAddCannotNestDeeperThanMaxDepth() throws {
        let doc = chain(5)
        let path = JSONPointer(tokens: Array(repeating: "0", count: 4) + ["-"])
        // Five arrays deep plus a value one level deep is depth 6.
        let ok = JSONPatch(operations: [JSONPatchOperation(op: .add, path: path, value: .array([]))])
        XCTAssertNoThrow(try ok.apply(to: doc, maxDepth: 6))
        XCTAssertThrowsError(try ok.apply(to: doc, maxDepth: 5)) { error in
            XCTAssertEqual((error as? JSONPatchError)?.kind, .limitExceeded)
        }
        let replace = JSONPatch(operations: [
            JSONPatchOperation(op: .replace, path: JSONPointer(tokens: ["0"]), value: chain(5)),
        ])
        XCTAssertThrowsError(try replace.apply(to: doc, maxDepth: 5))
        XCTAssertNoThrow(try replace.apply(to: doc, maxDepth: 6))
    }

    func testDefaultMaxDepthAppliesToPatches() throws {
        // Two values the parser accepts, stacked, would be too deep to
        // parse back.
        let doc = chain(JSONParser.defaultMaxDepth)
        let path = JSONPointer(tokens: Array(repeating: "0", count: JSONParser.defaultMaxDepth - 1) + ["-"])
        let patch = JSONPatch(operations: [JSONPatchOperation(op: .add, path: path, value: chain(10))])
        XCTAssertThrowsError(try patch.apply(to: doc))
    }

    func testMoveAndCopyCannotNestDeeperThanMaxDepth() throws {
        let doc = JSONValue.object([
            JSONMember(key: "a", value: chain(4)),
            JSONMember(key: "b", value: chain(4)),
        ])
        // /b/0/0/0 is the innermost array of b, at depth 4 under the root
        // object (depth 5 in total); putting a's 4 arrays inside it is 9.
        let move = try JSONPatch(fromJSONString: #"[{"op":"move","from":"/a","path":"/b/0/0/0/-"}]"#)
        XCTAssertThrowsError(try move.apply(to: doc, maxDepth: 8))
        XCTAssertNoThrow(try move.apply(to: doc, maxDepth: 9))
        let copy = try JSONPatch(fromJSONString: #"[{"op":"copy","from":"/a","path":"/b/0/0/0/-"}]"#)
        XCTAssertThrowsError(try copy.apply(to: doc, maxDepth: 8))
        XCTAssertNoThrow(try copy.apply(to: doc, maxDepth: 9))
        // Moving a value up never needs the check.
        let up = try JSONPatch(fromJSONString: #"[{"op":"move","from":"/b/0/0","path":"/c"}]"#)
        XCTAssertNoThrow(try up.apply(to: doc, maxDepth: 5))
    }

    func testFailedLimitLeavesDocumentUnchanged() throws {
        let doc = try JSONParser.parse(#"{"a":[1,2],"b":{}}"#)
        let before = doc
        let patch = try JSONPatch(fromJSONString:
            #"[{"op":"add","path":"/x","value":1},{"op":"copy","from":"","path":"/b/c"}]"#)
        XCTAssertThrowsError(try patch.apply(to: doc, maxCopiedNodes: 3))
        XCTAssertEqual(doc, before)
        XCTAssertEqual(JSONSerializer.serialize(doc), #"{"a":[1,2],"b":{}}"#)
    }

    // MARK: - Cost on deep or wide documents

    /// An object chain `depth` deep with `width` scalar siblings per level.
    private func comb(depth: Int, width: Int, leaf: Int) -> JSONValue {
        var v = int(leaf)
        for _ in 0..<depth {
            var members = (0..<width).map { JSONMember(key: "s\($0)", value: int($0)) }
            members.append(JSONMember(key: "c", value: v))
            v = .object(members)
        }
        return v
    }

    func testDiffOfDeepDocumentIsLinear() throws {
        // Comparing every subtree at every level was quadratic in depth.
        let a = comb(depth: 600, width: 40, leaf: 1)
        let b = comb(depth: 600, width: 40, leaf: 2)
        let start = Date()
        let patch = JSONPatch.diff(from: a, to: b)
        XCTAssertLessThan(Date().timeIntervalSince(start), 5)
        XCTAssertEqual(patch.operations.count, 1)
        XCTAssertEqual(try patch.apply(to: a), b)
    }

    func testMergePatchCreateOfDeepDocumentIsLinear() throws {
        let a = comb(depth: 600, width: 40, leaf: 1)
        let b = comb(depth: 600, width: 40, leaf: 2)
        let start = Date()
        let patch = try JSONMergePatch.createExact(from: a, to: b)
        XCTAssertLessThan(Date().timeIntervalSince(start), 5)
        XCTAssertEqual(JSONMergePatch(patch).apply(to: a), b)
    }

    func testArrayDiffCostDoesNotScaleWithElementSize() throws {
        // Every element differs from every other only at its end, so each
        // LCS cell used to cost a full element comparison.
        func element(_ tag: Int) -> JSONValue { .array(Array(repeating: int(7), count: 600) + [int(tag)]) }
        let a = JSONValue.array((0..<500).map { element($0 * 2) })
        let b = JSONValue.array((0..<500).map { element($0 * 2 + 1) })
        let start = Date()
        let patch = JSONPatch.diff(from: a, to: b)
        XCTAssertLessThan(Date().timeIntervalSince(start), 5)
        XCTAssertEqual(try patch.apply(to: a), b)
    }

    func testLongPatchesEditInPlace() throws {
        // Every edit used to copy the container it changed, so these were
        // quadratic: this test took over 10 s in a debug build.
        let n = 30_000
        let appends = (0..<n).map {
            JSONPatchOperation(op: .add, path: JSONPointer(tokens: ["l", "-"]), value: int($0))
        }
        let replaces = (0..<n).map {
            JSONPatchOperation(op: .replace, path: JSONPointer(tokens: ["l", String($0 % 100), "0"]), value: int($0))
        }
        let removes = (0..<n).map {
            JSONPatchOperation(op: .remove, path: JSONPointer(tokens: ["l", String(n + 99 - $0)]))
        }
        let doc = JSONValue.object([JSONMember(key: "l", value: .array((0..<100).map { _ in .array([.null]) }))])
        let start = Date()
        let grown = try JSONPatch(operations: appends + replaces).apply(to: doc)
        let shrunk = try JSONPatch(operations: removes).apply(to: grown)
        XCTAssertLessThan(Date().timeIntervalSince(start), 5)
        XCTAssertEqual(grown.member("l")?.arrayValue?.count, n + 100)
        XCTAssertEqual(shrunk.member("l")?.arrayValue?.count, 100)
        XCTAssertEqual(try JSONPointer(string: "/l/99/0").resolve(in: shrunk), int(n - 1))
    }
}
