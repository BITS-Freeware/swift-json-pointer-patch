import XCTest
@testable import JSONPatch

final class JSONPatchDiffTests: XCTestCase {

    // MARK: - Helpers

    private func doc(_ s: String) throws -> JSONValue {
        try JSONParser.parse(Data(s.utf8))
    }

    /// Apply `JSONPatch.diff(from:to:)` to `from` and return the result.
    private func diffApply(_ fromJSON: String, _ toJSON: String) throws -> JSONValue {
        let from = try doc(fromJSON)
        let to = try doc(toJSON)
        let patch = JSONPatch.diff(from: from, to: to)
        return try patch.apply(to: from)
    }

    /// Assert the diff applied to `from` equals `to`.
    private func assertRoundTrip(_ fromJSON: String, _ toJSON: String,
                                 file: StaticString = #filePath, line: UInt = #line) throws {
        let result = try diffApply(fromJSON, toJSON)
        let expected = try doc(toJSON)
        XCTAssertEqual(result, expected, file: file, line: line)
    }

    /// Assert the diff produces exactly the given operations.
    private func assertExactPatch(_ fromJSON: String, _ toJSON: String,
                                  _ expectedOps: [JSONPatchOperation],
                                  file: StaticString = #filePath, line: UInt = #line) throws {
        let patch = JSONPatch.diff(from: try doc(fromJSON), to: try doc(toJSON))
        XCTAssertEqual(patch.operations, expectedOps, file: file, line: line)
    }

    private func op(_ op: JSONPatchOperation.Op, _ path: String,
                    value: JSONValue? = nil) -> JSONPatchOperation {
        let tokens = path.isEmpty ? [] : path.split(separator: "/").map(String.init)
        return JSONPatchOperation(op: op, path: JSONPointer(tokens: tokens), value: value)
    }

    // MARK: - Exact patches (small cases)

    func testIdenticalValuesProduceEmptyPatch() throws {
        let patch = JSONPatch.diff(from: try doc(#"{"a":1}"#), to: try doc(#"{"a":1}"#))
        XCTAssertEqual(patch.operations, [])
    }

    func testReplaceRootScalar() throws {
        let v = try doc(#"2"#)
        try assertExactPatch(#"1"#, #"2"#,
                             [op(.replace, "", value: v)])
    }

    func testReplaceRootTypeChange() throws {
        let to = try doc(#"{"a":1}"#)
        try assertExactPatch(#"1"#, #"{"a":1}"#,
                             [op(.replace, "", value: to)])
    }

    func testAddObjectMember() throws {
        let v = try doc(#""qux""#)
        try assertExactPatch(#"{"foo":"bar"}"#, #"{"foo":"bar","baz":"qux"}"#,
                             [op(.add, "/baz", value: v)])
    }

    func testRemoveObjectMember() throws {
        try assertExactPatch(#"{"foo":"bar","baz":"qux"}"#, #"{"foo":"bar"}"#,
                             [op(.remove, "/baz")])
    }

    func testReplaceObjectMember() throws {
        let v = try doc(#"2"#)
        try assertExactPatch(#"{"a":1}"#, #"{"a":2}"#,
                             [op(.replace, "/a", value: v)])
    }

    func testNestedReplace() throws {
        let v = try doc(#"2"#)
        try assertExactPatch(#"{"a":{"b":1}}"#, #"{"a":{"b":2}}"#,
                             [op(.replace, "/a/b", value: v)])
    }

    func testArraySingleInsertionIsOneAdd() throws {
        // The ROADMAP requirement: a single insertion produces one `add`,
        // not a rewrite of the tail.
        let v = try doc(#""x""#)
        try assertExactPatch(#"[1,2,3]"#, #"[1,2,"x",3]"#,
                             [op(.add, "/2", value: v)])
    }

    func testArraySingleRemovalIsOneRemove() throws {
        try assertExactPatch(#"[1,2,3]"#, #"[1,3]"#,
                             [op(.remove, "/1")])
    }

    func testArrayAppend() throws {
        let v = try doc(#"4"#)
        try assertExactPatch(#"[1,2,3]"#, #"[1,2,3,4]"#,
                             [op(.add, "/3", value: v)])
    }

    func testArrayChangedElementIsRemoveThenAdd() throws {
        // A changed element is not part of the common subsequence, so it
        // is removed and the new value added at the same index.
        let v = try doc(#"9"#)
        try assertExactPatch(#"[1,2,3]"#, #"[1,9,3]"#,
                             [op(.remove, "/1"), op(.add, "/1", value: v)])
    }

    func testObjectAndArrayCombined() throws {
        // {"a":[1,2]} -> {"a":[1,2,3],"b":4}
        let a = try doc(#"3"#)
        let b = try doc(#"4"#)
        try assertExactPatch(#"{"a":[1,2]}"#, #"{"a":[1,2,3],"b":4}"#,
                             [op(.add, "/a/2", value: a), op(.add, "/b", value: b)])
    }

    // MARK: - Round-trip on more shapes

    func testRoundTripShapes() throws {
        try assertRoundTrip(#"null"#, #"1"#)
        try assertRoundTrip(#"1"#, #"null"#)
        try assertRoundTrip(#"true"#, #"false"#)
        try assertRoundTrip(#"{}"#, #"{"a":1}"#)
        try assertRoundTrip(#"{"a":1}"#, #"{}"#)
        try assertRoundTrip(#"[]"#, #"[1]"#)
        try assertRoundTrip(#"[1]"#, #"[]"#)
        try assertRoundTrip(#"{"a":{"b":[1,2]}}"#, #"{"a":{"b":[2,3]}}"#)
        try assertRoundTrip(#"{"a":1,"b":2}"#, #"{"b":2,"c":3}"#)
        try assertRoundTrip(#"[1,2,3,4,5]"#, #"[1,3,5,6]"#)
    }

    // MARK: - 1,000 seeded random value pairs

    /// A deterministic PRNG so the 1,000-pair check is reproducible.
    private struct SplitMix64 {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }
        mutating func int(_ upper: Int) -> Int {
            Int(next() % UInt64(upper))
        }
    }

    private func randomValue(_ rng: inout SplitMix64, depth: Int) -> JSONValue {
        if depth == 0 {
            switch rng.int(4) {
            case 0: return .null
            case 1: return .bool(rng.int(2) == 0)
            case 2: return .number(JSONNumber(int: Int64(rng.int(1000) - 500)))
            default: return .string("s\(rng.int(50))")
            }
        }
        switch rng.int(6) {
        case 0: return .null
        case 1: return .bool(rng.int(2) == 0)
        case 2: return .number(JSONNumber(int: Int64(rng.int(1000) - 500)))
        case 3: return .string("s\(rng.int(50))")
        case 4:
            let n = rng.int(4)
            return .array((0..<n).map { _ in randomValue(&rng, depth: depth - 1) })
        default:
            let n = rng.int(4)
            var members: [JSONMember] = []
            for k in 0..<n {
                members.append(JSONMember(key: "k\(k)", value: randomValue(&rng, depth: depth - 1)))
            }
            return .object(members)
        }
    }

    func testThousandSeededRandomPairsRoundTrip() throws {
        var rng = SplitMix64(state: 0x1234_5678_9ABC_DEF0)
        for _ in 0..<1000 {
            let from = randomValue(&rng, depth: 3)
            let to = randomValue(&rng, depth: 3)
            let patch = JSONPatch.diff(from: from, to: to)
            let result = try patch.apply(to: from)
            XCTAssertEqual(result, to, "diff did not round-trip a random pair")
        }
    }
}
