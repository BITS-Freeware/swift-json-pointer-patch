import XCTest
import Foundation
@testable import JSONPatch

/// A seeded mutation fuzzer over the vendored conformance inputs. A crash
/// (trap) is a bug; thrown errors are fine. Every input that parses must
/// also round-trip, and patches built from it must reproduce their target.
///
/// The default run is small so it can stay in the suite. FUZZ_CASES=n and
/// FUZZ_SEED=n run a longer pass (use a release build).
final class FuzzTests: XCTestCase {
    private var conformanceDir: URL {
        URL(fileURLWithPath: #file).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Conformance")
    }

    /// Inputs to mutate: the suite documents and patches, a sample of the
    /// JSONTestSuite files, and pointer strings.
    private func corpus() throws -> (texts: [[UInt8]], docs: [JSONValue], pairs: [(JSONValue, JSONValue)]) {
        var texts: [[UInt8]] = []
        var docs: [JSONValue] = []
        var pairs: [(JSONValue, JSONValue)] = []
        for name in ["tests.json", "spec_tests.json"] {
            let data = try Data(contentsOf: conformanceDir.appendingPathComponent("json-patch-tests/\(name)"))
            guard case .array(let cases) = try JSONParser.parseLenient(data) else { continue }
            for c in cases {
                for key in ["doc", "patch", "expected"] {
                    if let v = c.member(key) {
                        texts.append(Array(JSONSerializer.serialize(v).utf8))
                        if key == "doc" { docs.append(v) }
                    }
                }
                if let d = c.member("doc"), let p = c.member("patch") { pairs.append((d, p)) }
                for op in c.member("patch")?.arrayValue ?? [] {
                    if let p = op.member("path")?.stringValue { texts.append(Array(p.utf8)) }
                }
            }
        }
        let parsing = conformanceDir.appendingPathComponent("JSONTestSuite/test_parsing")
        let files = try FileManager.default.contentsOfDirectory(atPath: parsing.path).sorted()
        for (i, f) in files.enumerated() where f.hasPrefix("y_") || i % 4 == 0 {
            texts.append(Array(try Data(contentsOf: parsing.appendingPathComponent(f))))
        }
        return (texts, docs, pairs)
    }

    /// Byte strings that stress the parser and the pointer code.
    private static let inserts: [[UInt8]] = [
        "[", "{\"a\":", "~", "~2", "/", "-", "01", "%", "%EF%BB%BF", "\\ud800", "\\udc00x", "\\u0000",
        "1e999", "-0", "123456789012345678901234567890", "1.0e-400", "\u{661}\u{662}", "\u{FF11}",
        "e\u{301}", "\u{FEFF}", "\u{1F600}", "\"", "\\", ",", ":", "null",
    ].map { Array($0.utf8) } + [[0xFF], [0xC0, 0xAF], [0xED, 0xA0, 0x80], [0xF4, 0x90, 0x80, 0x80]]

    private func mutate(_ input: [UInt8], _ rng: inout SeededRNG) -> [UInt8] {
        var b = input
        for _ in 0..<(1 + rng.below(3)) {
            let at = b.isEmpty ? 0 : rng.below(b.count + 1)
            switch rng.below(7) {
            case 0 where !b.isEmpty:
                let i = rng.below(b.count)
                b[i] ^= UInt8(1 << rng.below(8))
            case 1:
                b = Array(b.prefix(at))
            case 2 where !b.isEmpty:
                let start = rng.below(b.count)
                let end = min(b.count, start + 1 + rng.below(16))
                b.insert(contentsOf: b[start..<end], at: at)
            case 3:
                let n = 1 + rng.below(rng.chance(10) ? 3_000 : 40)
                let open: [UInt8] = rng.chance(50) ? Array("[".utf8) : Array("{\"k\":".utf8)
                let close: [UInt8] = open.count == 1 ? Array("]".utf8) : Array("}".utf8)
                let deep = Array([[UInt8]](repeating: open, count: n).joined()) + Array("0".utf8)
                    + Array([[UInt8]](repeating: close, count: n).joined())
                b.insert(contentsOf: deep, at: at)
            case 4 where !b.isEmpty:
                b.remove(at: rng.below(b.count))
            default:
                b.insert(contentsOf: rng.pick(Self.inserts), at: at)
            }
        }
        return b
    }

    /// How many inputs got past each parser, printed so a run that only
    /// exercises error paths is visible.
    private var parsed = (values: 0, patches: 0, applied: 0, pointers: 0)

    private func exercise(_ bytes: [UInt8], docs: [JSONValue], _ rng: inout SeededRNG) {
        let doc = docs.isEmpty ? JSONValue.object([]) : rng.pick(docs)
        if let v = try? JSONParser.parse(Data(bytes)) {
            parsed.values += 1
            let text = JSONSerializer.serialize(v)
            guard let again = try? JSONParser.parse(text) else {
                return XCTFail("serialized value does not parse: \(text.prefix(200))")
            }
            XCTAssertEqual(again, v)
            XCTAssertEqual(JSONSerializer.serialize(again), text)
            XCTAssertEqual(try JSONPatch.diff(from: doc, to: v).apply(to: doc), v)
            let merge = JSONMergePatch.create(from: doc, to: v)
            _ = JSONMergePatch(merge).apply(to: doc)
            _ = JSONMergePatch(v).apply(to: doc)
        }
        if let patch = try? JSONPatch(from: Data(bytes)) {
            parsed.patches += 1
            if (try? patch.apply(to: doc)) != nil { parsed.applied += 1 }
        }
        let s = String(decoding: bytes, as: UTF8.self)
        for pointer in [try? JSONPointer(string: s), try? JSONPointer(uriFragment: "#" + s)] {
            guard let p = pointer else { continue }
            parsed.pointers += 1
            XCTAssertEqual(try JSONPointer(string: p.string), p)
            XCTAssertEqual(try JSONPointer(uriFragment: p.uriFragment), p)
            _ = try? p.resolve(in: doc)
        }
    }

    /// Mutate a suite patch at the JSON level (operation names, paths and
    /// values), apply it to its own document, and check that any result
    /// can be written out and parsed back.
    private func exerciseStructured(doc: JSONValue, patch: JSONValue, _ rng: inout SeededRNG) {
        var gen = ValueGenerator(rng: SeededRNG(seed: rng.next()))
        let ops: [JSONValue] = (patch.arrayValue ?? []).map { op in
            guard case .object(var members) = op, rng.chance(60) else { return op }
            for i in members.indices where rng.chance(40) {
                let m = members[i]
                switch m.key {
                case "op":
                    members[i] = JSONMember(key: "op", value: .string(rng.pick(["add", "remove", "replace",
                                                                                 "move", "copy", "test", "Add"])))
                case "path", "from":
                    var text = m.value.stringValue ?? ""
                    if rng.chance(50) { text += rng.pick(["/-", "/0", "/01", "/~1", "/~2", "/", "/\u{FEFF}"]) }
                    if rng.chance(30) { text = String(text.prefix(rng.below(text.count + 1))) }
                    if rng.chance(15) { text = "" }
                    members[i] = JSONMember(key: m.key, value: .string(text))
                default:
                    members[i] = JSONMember(key: m.key, value: gen.value(depth: 3))
                }
            }
            if rng.chance(10) { members.removeAll { _ in rng.chance(30) } }
            return .object(members)
        }
        var all = ops
        if rng.chance(30) { all += all }
        guard let p = try? JSONPatch(fromJSONString: JSONSerializer.serialize(.array(all))) else { return }
        parsed.patches += 1
        guard let result = try? p.apply(to: doc) else { return }
        parsed.applied += 1
        XCTAssertEqual(try JSONParser.parse(JSONSerializer.serialize(result)), result)
        XCTAssertEqual(try JSONPatch.diff(from: doc, to: result).apply(to: doc), result)
    }

    func testMutatedCorpusNeverCrashes() throws {
        let env = ProcessInfo.processInfo.environment
        let cases = env["FUZZ_CASES"].flatMap { Int($0) } ?? 500
        let seed = env["FUZZ_SEED"].flatMap { UInt64($0) } ?? 0x5EED
        let (texts, docs, pairs) = try corpus()
        XCTAssertGreaterThan(texts.count, 100)
        var rng = SeededRNG(seed: seed)
        for _ in 0..<cases {
            if rng.chance(40) {
                let (doc, patch) = rng.pick(pairs)
                exerciseStructured(doc: doc, patch: patch, &rng)
                continue
            }
            let input = mutate(rng.pick(texts), &rng)
            exercise(input, docs: docs, &rng)
        }
        print("fuzz seed \(seed): \(cases) cases, \(parsed.values) parsed, \(parsed.patches) patches "
            + "(\(parsed.applied) applied), \(parsed.pointers) pointers")
    }
}
