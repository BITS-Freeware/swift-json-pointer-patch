import XCTest
@testable import JSONPatch

final class JSONMergePatchTests: XCTestCase {

    // MARK: - Helpers

    private func doc(_ s: String) throws -> JSONValue {
        try JSONParser.parse(Data(s.utf8))
    }

    private func assertApply(_ patchJSON: String, to docJSON: String,
                             _ expectedJSON: String, file: StaticString = #filePath,
                             line: UInt = #line) throws {
        let patch = try JSONMergePatch(fromJSONString: patchJSON)
        let result = patch.apply(to: try doc(docJSON))
        let expected = try doc(expectedJSON)
        XCTAssertEqual(result, expected, file: file, line: line)
    }

    // MARK: - RFC 7396 Appendix A examples

    func testAppendixA() throws {
        // ORIGINAL        PATCH            RESULT
        try assertApply(#"{"a":"c"}"#, to: #"{"a":"b"}"#, #"{"a":"c"}"#)
        try assertApply(#"{"b":"c"}"#, to: #"{"a":"b"}"#, #"{"a":"b","b":"c"}"#)
        try assertApply(#"{"a":null}"#, to: #"{"a":"b"}"#, #"{}"#)
        try assertApply(#"{"a":null}"#, to: #"{"a":"b","b":"c"}"#, #"{"b":"c"}"#)
        try assertApply(#"{"a":"c"}"#, to: #"{"a":["b"]}"#, #"{"a":"c"}"#)
        try assertApply(#"{"a":["b"]}"#, to: #"{"a":"c"}"#, #"{"a":["b"]}"#)
        try assertApply(#"{"a":{"b":"d","c":null}}"#, to: #"{"a":{"b":"c"}}"#,
                        #"{"a":{"b":"d"}}"#)
        try assertApply(#"{"a":[1]}"#, to: #"{"a":[{"b":"c"}]}"#, #"{"a":[1]}"#)
        try assertApply(#"["c","d"]"#, to: #"["a","b"]"#, #"["c","d"]"#)
        try assertApply(#"["c"]"#, to: #"{"a":"b"}"#, #"["c"]"#)
        try assertApply(#"null"#, to: #"{"a":"foo"}"#, #"null"#)
        try assertApply(#""bar""#, to: #"{"a":"foo"}"#, #""bar""#)
        try assertApply(#"{"a":1}"#, to: #"{"e":null}"#, #"{"e":null,"a":1}"#)
        try assertApply(#"{"a":"b","c":null}"#, to: #"[1,2]"#, #"{"a":"b"}"#)
        try assertApply(#"{"a":{"bb":{"ccc":null}}}"#, to: #"{}"#,
                        #"{"a":{"bb":{}}}"#)
    }

    // MARK: - create(from:to:) round-trip

    /// A value contains no explicit null anywhere (in objects or arrays).
    private func hasNoNulls(_ v: JSONValue) -> Bool {
        switch v {
        case .null:
            return false
        case .bool, .number, .string:
            return true
        case .array(let a):
            return a.allSatisfy(hasNoNulls)
        case .object(let m):
            return m.allSatisfy { hasNoNulls($0.value) }
        }
    }

    func testCreateRoundTrip500SeededPairs() throws {
        var rng = SplitMix64(seed: 0x5eed)
        var checked = 0
        for i in 0..<500 {
            let from = randomValue(&rng, depth: 0)
            let to = randomValue(&rng, depth: 0)
            // The round-trip holds only when `to` has no explicit nulls.
            guard hasNoNulls(to) else { continue }
            checked += 1
            let patch = JSONMergePatch.create(from: from, to: to)
            let result = JSONMergePatch(patch).apply(to: from)
            XCTAssertEqual(result, to, "pair \(i): from=\(from) to=\(to) patch=\(patch)")
        }
        XCTAssertGreaterThan(checked, 0, "no pairs were checked")
    }

    func testCreateRemovesAbsentMembers() throws {
        let from = try doc(#"{"a":"b","c":"d"}"#)
        let to = try doc(#"{"a":"b"}"#)
        let patch = JSONMergePatch.create(from: from, to: to)
        XCTAssertEqual(JSONMergePatch(patch).apply(to: from), to)
    }

    func testCreateWholeReplace() throws {
        let from = try doc(#"{"a":"b"}"#)
        let to = try doc(#"[1,2,3]"#)
        let patch = JSONMergePatch.create(from: from, to: to)
        XCTAssertEqual(JSONMergePatch(patch).apply(to: from), to)
    }

    // MARK: - Random value generation

    private func randomValue(_ rng: inout SplitMix64, depth: Int) -> JSONValue {
        if depth >= 3 {
            // Stop recursing; return a scalar.
            return randomScalar(&rng)
        }
        switch Int(rng.next() % 6) {
        case 0:
            return .null
        case 1:
            return .bool(rng.next() % 2 == 0)
        case 2:
            return .number(JSONNumber(int: Int64(rng.next() % 1000) - 500))
        case 3:
            return .string("s\(rng.next() % 100)")
        case 4:
            let n = Int(rng.next() % 4)
            return .array((0..<n).map { _ in randomValue(&rng, depth: depth + 1) })
        default:
            let n = Int(rng.next() % 4)
            var members: [JSONMember] = []
            for k in 0..<n {
                members.append(JSONMember(key: "k\(k)", value: randomValue(&rng, depth: depth + 1)))
            }
            return .object(members)
        }
    }

    private func randomScalar(_ rng: inout SplitMix64) -> JSONValue {
        switch Int(rng.next() % 4) {
        case 0: return .null
        case 1: return .bool(rng.next() % 2 == 0)
        case 2: return .number(JSONNumber(int: Int64(rng.next() % 1000) - 500))
        default: return .string("s\(rng.next() % 100)")
        }
    }
}

/// A small, fast, deterministic PRNG (SplitMix64) so the 500-pair test is
/// reproducible across platforms.
struct SplitMix64 {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}
