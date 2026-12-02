import Foundation
import JSONPatch

// Benchmark: apply a 1,000-operation patch to a ~1 MB document and report
// the wall-clock time. `--quick` runs a smaller document for the fast
// check in scripts/check.sh.

struct Args {
    var quick = false
}

func parseArgs() -> Args {
    var a = Args()
    for arg in CommandLine.arguments.dropFirst() where arg == "--quick" {
        a.quick = true
    }
    return a
}

/// Build a document of `count` string members, each `keyWidth` chars,
/// sized to approach the target byte count.
func makeDocument(count: Int, keyWidth: Int) -> JSONValue {
    var members: [JSONMember] = []
    members.reserveCapacity(count)
    for i in 0..<count {
        let key = String(format: "key%0*d", keyWidth, i)
        members.append(JSONMember(key: key, value: .string("value-\(i)")))
    }
    return .object(members)
}

/// Build a patch of `ops` replace operations targeting distinct members.
func makePatch(count: Int, keyWidth: Int, step: Int) -> JSONPatch {
    var ops: [JSONPatchOperation] = []
    ops.reserveCapacity(count)
    for k in 0..<count {
        let i = k * step
        let key = String(format: "key%0*d", keyWidth, i)
        ops.append(JSONPatchOperation(
            op: .replace,
            path: JSONPointer(tokens: [key]),
            value: .string("patched-\(k)")
        ))
    }
    return JSONPatch(operations: ops)
}

let args = parseArgs()
let (count, keyWidth, ops, step): (Int, Int, Int, Int) = args.quick
    ? (2_000, 10, 200, 10)
    : (35_000, 10, 1_000, 35)

let doc = makeDocument(count: count, keyWidth: keyWidth)
let patch = makePatch(count: ops, keyWidth: keyWidth, step: step)
let docBytes = JSONSerializer.serializeData(doc).count

// Warm up (JIT / allocator) without counting it.
_ = try patch.apply(to: doc)

let start = Date()
let result = try patch.apply(to: doc)
let elapsed = Date().timeIntervalSince(start)

// Sanity: the patch actually changed the document.
guard result != doc else {
    FileHandle.standardError.write(Data("benchmark sanity check failed: patch had no effect\n".utf8))
    exit(1)
}

print("mode=\(args.quick ? "quick" : "full")")
print("document_members=\(count)")
print("document_bytes=\(docBytes)")
print("patch_operations=\(ops)")
print(String(format: "apply_seconds=%.6f", elapsed))
print(String(format: "ops_per_second=%.0f", Double(ops) / elapsed))
