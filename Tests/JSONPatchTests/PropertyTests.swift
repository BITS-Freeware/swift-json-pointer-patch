import XCTest
import Foundation
@testable import JSONPatch

/// A small deterministic PRNG (SplitMix64), so property and fuzz runs are
/// reproducible from their seed without Foundation randomness.
struct SeededRNG {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// A value in `0 ..< bound` (`bound` > 0).
    mutating func below(_ bound: Int) -> Int {
        Int(next() % UInt64(bound))
    }

    mutating func chance(_ percent: Int) -> Bool {
        below(100) < percent
    }

    mutating func pick<T>(_ items: [T]) -> T {
        items[below(items.count)]
    }
}

/// Random JSON values for property tests.
struct ValueGenerator {
    var rng: SeededRNG

    /// Key and string pieces that stress escaping and code point
    /// comparison: pointer escapes, precomposed and decomposed accents,
    /// U+FEFF, an astral emoji, control characters and a non-ASCII digit.
    static let pieces = ["a", "b", "k", "~", "/", "~1", "~0", "-", "0", "01", "\u{E9}", "e\u{301}",
                         "\u{FEFF}", "\u{1F600}", "\"", "\\", "\n", "\u{01}", "\u{661}", " ", "%25"]

    mutating func string() -> String {
        (0..<rng.below(4)).map { _ in rng.pick(Self.pieces) }.joined()
    }

    mutating func number() -> JSONNumber {
        switch rng.below(6) {
        case 0: return JSONNumber(int: rng.pick([0, 1, -1, Int64.max, Int64.min, 9_007_199_254_740_993]))
        case 1: return JSONNumber(int: Int64(bitPattern: rng.next()))
        case 2: return JSONNumber(int: Int64(rng.below(20)))
        case 3: return JSONNumber(double: rng.pick([0.5, -2.25, 1e-300, 1.7976931348623157e308, 5e-324, 1e16, 3.0]))
        default:
            let d = Double(bitPattern: rng.next())
            return JSONNumber(double: d.isFinite ? d : 1.5)
        }
    }

    mutating func value(depth: Int) -> JSONValue {
        let kind = depth <= 0 || rng.chance(35) ? rng.below(4) : 4 + rng.below(3)
        switch kind {
        case 0: return .null
        case 1: return .bool(rng.chance(50))
        case 2: return .number(number())
        case 3: return .string(string())
        case 4, 5:
            return .array((0..<rng.below(7)).map { _ in value(depth: depth - 1) })
        default:
            var members: [JSONMember] = []
            var seen = Set<ScalarKey>()
            for _ in 0..<rng.below(7) {
                let key = string()
                guard seen.insert(ScalarKey(key)).inserted else { continue }
                members.append(JSONMember(key: key, value: value(depth: depth - 1)))
            }
            return .object(members)
        }
    }

    /// A variation of `value`: some members and elements changed, added,
    /// removed or reordered, so diffs between the two are non-trivial.
    mutating func mutate(_ value: JSONValue, depth: Int) -> JSONValue {
        if rng.chance(15) { return self.value(depth: depth) }
        switch value {
        case .array(var elements):
            for i in elements.indices where rng.chance(40) {
                elements[i] = mutate(elements[i], depth: depth - 1)
            }
            if rng.chance(30), !elements.isEmpty { elements.remove(at: rng.below(elements.count)) }
            if rng.chance(30) { elements.insert(self.value(depth: depth - 1), at: rng.below(elements.count + 1)) }
            if rng.chance(20) { elements.reverse() }
            return .array(elements)
        case .object(var members):
            for i in members.indices where rng.chance(40) {
                members[i] = JSONMember(key: members[i].key, value: mutate(members[i].value, depth: depth - 1))
            }
            if rng.chance(30), !members.isEmpty { members.remove(at: rng.below(members.count)) }
            if rng.chance(30) {
                let key = string()
                if !members.contains(where: { jsonStringsEqual($0.key, key) }) {
                    members.append(JSONMember(key: key, value: self.value(depth: depth - 1)))
                }
            }
            if rng.chance(20) { members.reverse() }
            return .object(members)
        default:
            return rng.chance(50) ? self.value(depth: 0) : value
        }
    }
}

/// Seeded property tests: serialization round trips, pointer escaping,
/// diff and apply, patch atomicity, merge patch, and hash consistency.
final class PropertyTests: XCTestCase {
    // PROPERTY_SEEDS=n and PROPERTY_CASES=n run a longer pass.
    private let seeds: [UInt64] = {
        if let n = ProcessInfo.processInfo.environment["PROPERTY_SEEDS"].flatMap({ UInt64($0) }) {
            return Array(1...max(n, 1))
        }
        return [1, 2, 3, 0xC0FFEE]
    }()
    private let casesPerSeed = ProcessInfo.processInfo.environment["PROPERTY_CASES"].flatMap { Int($0) } ?? 150

    private func forEachCase(_ body: (inout ValueGenerator, Int) throws -> Void) rethrows {
        for seed in seeds {
            var gen = ValueGenerator(rng: SeededRNG(seed: seed))
            for i in 0..<casesPerSeed { try body(&gen, i) }
        }
    }

    func testSerializeParseRoundTrip() throws {
        try forEachCase { gen, _ in
            let v = gen.value(depth: 4)
            let text = JSONSerializer.serialize(v)
            let parsed = try JSONParser.parse(text)
            XCTAssertEqual(parsed, v, text)
            XCTAssertEqual(JSONSerializer.serialize(parsed), text, "serialization is not stable")
            XCTAssertEqual(try JSONParser.parse(JSONSerializer.serializePretty(v)), v)
            XCTAssertEqual(parsed.hashValue, v.hashValue)
        }
    }

    func testPointerRoundTrip() throws {
        try forEachCase { gen, _ in
            let tokens = (0..<gen.rng.below(5)).map { _ in gen.string() }
            let p = JSONPointer(tokens: tokens)
            let fromString = try JSONPointer(string: p.string)
            let fromFragment = try JSONPointer(uriFragment: p.uriFragment)
            for q in [fromString, fromFragment] {
                XCTAssertEqual(q.tokens.count, tokens.count)
                XCTAssertTrue(zip(q.tokens, tokens).allSatisfy { jsonStringsEqual($0, $1) }, p.string)
                XCTAssertEqual(q, p)
            }
        }
    }

    func testPointerResolvesEveryGeneratedLocation() throws {
        try forEachCase { gen, _ in
            let v = gen.value(depth: 4)
            for (path, expected) in locations(in: v, prefix: []) {
                let p = try JSONPointer(string: JSONPointer(tokens: path).string)
                XCTAssertEqual(try p.resolve(in: v), expected)
            }
        }
    }

    private func locations(in v: JSONValue, prefix: [String]) -> [([String], JSONValue)] {
        var out = [(prefix, v)]
        switch v {
        case .array(let a):
            for (i, e) in a.enumerated() { out += locations(in: e, prefix: prefix + [String(i)]) }
        case .object(let m):
            for e in m { out += locations(in: e.value, prefix: prefix + [e.key]) }
        default:
            break
        }
        return out
    }

    func testDiffThenApplyReproducesTarget() throws {
        try forEachCase { gen, i in
            let from = gen.value(depth: 4)
            let to = gen.mutate(from, depth: 4)
            // Every few cases, force the LCS fallback.
            let cells = i % 4 == 0 ? 1 : JSONPatch.defaultMaxArrayCells
            let patch = JSONPatch.diff(from: from, to: to, maxArrayCells: cells)
            XCTAssertEqual(try patch.apply(to: from), to)
            XCTAssertTrue(JSONPatch.diff(from: to, to: to).operations.isEmpty)
            // The patch survives serialization.
            let text = JSONSerializer.serialize(Self.patchJSON(patch))
            XCTAssertEqual(try JSONPatch(fromJSONString: text).apply(to: from), to)
        }
    }

    /// The patch as a JSON document (the library has no encoder for it).
    static func patchJSON(_ patch: JSONPatch) -> JSONValue {
        .array(patch.operations.map { op in
            var m = [JSONMember(key: "op", value: .string(op.op.rawValue)),
                     JSONMember(key: "path", value: .string(op.path.string))]
            if let v = op.value { m.append(JSONMember(key: "value", value: v)) }
            if let f = op.from { m.append(JSONMember(key: "from", value: .string(f.string))) }
            return .object(m)
        })
    }

    func testPatchIsAtomicAndMatchesStepwiseApplication() throws {
        try forEachCase { gen, _ in
            let doc = gen.value(depth: 3)
            let before = JSONSerializer.serialize(doc)
            let target = gen.mutate(doc, depth: 3)
            var ops = JSONPatch.diff(from: doc, to: target).operations
            // Splice in an operation that may fail.
            let bad = JSONPatchOperation(op: gen.rng.pick([JSONPatchOperation.Op.remove, .test, .move]),
                                         path: JSONPointer(tokens: [gen.string()]),
                                         value: .null, from: JSONPointer(tokens: [gen.string()]))
            ops.insert(bad, at: gen.rng.below(ops.count + 1))
            // Stepwise reference: one operation at a time.
            var current: JSONValue? = doc
            var failedAt: Int?
            for (k, op) in ops.enumerated() {
                do {
                    current = try JSONPatch(operations: [op]).apply(to: current!)
                } catch {
                    failedAt = k
                    break
                }
            }
            do {
                let result = try JSONPatch(operations: ops).apply(to: doc)
                XCTAssertNil(failedAt)
                XCTAssertEqual(result, current)
            } catch let error as JSONPatchError {
                XCTAssertEqual(error.operationIndex, failedAt)
            }
            XCTAssertEqual(JSONSerializer.serialize(doc), before, "input changed")
        }
    }

    func testMergePatchCreateAndApply() throws {
        try forEachCase { gen, _ in
            let from = gen.value(depth: 4)
            let to = gen.mutate(from, depth: 4)
            let patch = JSONMergePatch.create(from: from, to: to)
            let applied = JSONMergePatch(patch).apply(to: from)
            if hasNullMember(to) {
                if let exact = try? JSONMergePatch.createExact(from: from, to: to) {
                    XCTAssertEqual(JSONMergePatch(exact).apply(to: from), to)
                }
            } else {
                XCTAssertEqual(applied, to)
                XCTAssertEqual(try JSONMergePatch.createExact(from: from, to: to), patch)
            }
            // Applying a merge patch twice is the same as applying it once.
            let p = gen.value(depth: 3)
            let once = JSONMergePatch(p).apply(to: from)
            XCTAssertEqual(JSONMergePatch(p).apply(to: once), once)
        }
    }

    private func hasNullMember(_ v: JSONValue) -> Bool {
        guard case .object(let members) = v else { return false }
        return members.contains { $0.value.isNull || hasNullMember($0.value) }
    }

    func testEqualValuesHashEqual() throws {
        try forEachCase { gen, _ in
            let v = gen.value(depth: 4)
            let shuffled = reorder(v)
            XCTAssertEqual(shuffled, v)
            XCTAssertEqual(shuffled.hashValue, v.hashValue)
        }
        let i = JSONValue.number(JSONNumber(int: 3))
        let d = JSONValue.number(JSONNumber(double: 3.0))
        XCTAssertEqual(i, d)
        XCTAssertEqual(i.hashValue, d.hashValue)
    }

    /// The same value with every object's members reversed and integral
    /// small integers written as decimals.
    private func reorder(_ v: JSONValue) -> JSONValue {
        switch v {
        case .array(let a): return .array(a.map(reorder))
        case .object(let m): return .object(m.reversed().map { JSONMember(key: $0.key, value: reorder($0.value)) })
        case .number(let n):
            if let i = n.intValue, i.magnitude < 1 << 52 { return .number(JSONNumber(double: Double(i))) }
            return v
        default: return v
        }
    }
}
