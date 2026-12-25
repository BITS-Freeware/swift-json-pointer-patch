# swift-json-pointer-patch

JSON Pointer (RFC 6901), JSON Patch (RFC 6902) and JSON Merge Patch
(RFC 7396) for Swift, with a diff that produces a patch, and no
dependencies. Works on macOS, iOS, and Linux.

- **JSON Pointer** — parse a pointer string and resolve it against a
  value.
- **JSON Patch** — apply a patch (an array of operations) to a document.
- **JSON Merge Patch** — apply a merge patch, or create one from two
  values.
- **Diff** — produce a JSON Patch that turns one value into another.
- **Codable bridging** — move between `JSONValue` and any
  `Encodable`/`Decodable` type.

License: MIT.

## Requirements

- Swift 5.10 or later
- macOS 13+, iOS 16+ (Linux supported)

## Installation

Add the package to your `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/BITS-Freeware/swift-json-pointer-patch.git", from: "0.2.0"),
],
targets: [
    .target(name: "MyTarget", dependencies: [
        .product(name: "JSONPatch", package: "swift-json-pointer-patch"),
    ]),
]
```

Then `import JSONPatch`.

## Core types

| Type | Purpose |
|------|---------|
| `JSONValue` | A JSON value: `.null`, `.bool`, `.number`, `.string`, `.array`, `.object`. |
| `JSONNumber` | A JSON number: an `Int64` or a `Double`, with every digit kept. |
| `JSONMember` | An object member: a `key` and a `value`. |
| `JSONPointer` | A parsed JSON Pointer (RFC 6901). |
| `JSONPatch` | A JSON Patch document (an ordered list of operations). |
| `JSONPatchOperation` | A single operation: `op`, `path`, optional `value`, optional `from`. |
| `JSONMergePatch` | A JSON Merge Patch document (RFC 7396). |
| `JSONParser` | Parses JSON text or `Data` into a `JSONValue`. |
| `JSONSerializer` | Serializes a `JSONValue` to JSON text or `Data`. |

`JSONValue` is `Equatable`, `Hashable`, `Sendable` and `Codable`.
Equality follows RFC 6902 §4.6: numbers compare by value (`123 == 123.0`),
and object members compare by key (member order is ignored).

## Parsing and serializing

```swift
import JSONPatch

// Parse JSON text into a value.
let value = try JSONParser.parse(#"{"name": "alice", "age": 30}"#)

// Serialize back to compact or pretty text.
let compact = JSONSerializer.serialize(value)      // {"name":"alice","age":30}
let pretty  = JSONSerializer.serializePretty(value)
```

The parser is strict: it rejects duplicate object keys, numbers that
overflow `Double` (such as `1e999`), and nesting deeper than 1,000
(change it with `JSONParser.parse(_:maxDepth:)`). Every
number keeps its value: patching a document never rounds a 20-digit
identifier or a long decimal, and two of them are equal only when they are the
same number. `JSONNumber.text` has all the digits, `intValue` the `Int64`, and
`numericValue` the nearest `Double`.
Keys and strings compare by Unicode code point, not canonical equivalence.

## JSON Pointer (RFC 6901)

```swift
// Build a pointer from a string, a URI fragment, or raw tokens.
let pointer = try JSONPointer(string: "/name")
let byTokens = JSONPointer(tokens: ["name"])
let byFragment = try JSONPointer(uriFragment: "#/name")

// Resolve it against a value.
let name = try pointer.resolve(in: value)   // .string("alice")
```

An empty pointer (`""` or `JSONPointer(tokens: [])`) names the root.

## JSON Patch (RFC 6902)

```swift
// Build a patch from operations.
let patch = JSONPatch(operations: [
    JSONPatchOperation(op: .replace, path: JSONPointer(tokens: ["age"]),
                       value: .number(JSONNumber(int: 31))),
    JSONPatchOperation(op: .add, path: JSONPointer(tokens: ["city"]),
                       value: .string("Paris")),
])

// Or decode one from JSON.
let decoded = try JSONPatch(fromJSONString: #"[{"op": "replace", "path": "/age", "value": 31}]"#)

// Apply it to a document.
let updated = try patch.apply(to: value)

// Write a patch as JSON, to send it.
let text = JSONSerializer.serialize(patch.jsonValue)
```

`JSONPatch`, `JSONMergePatch`, and `JSONPointer` are also `Codable`, so they
can be members of a request type.

All six operations (`add`, `remove`, `replace`, `move`, `copy`, `test`)
are supported. Applying a patch that fails (unknown operation, missing
target, bad array index, …) throws a `JSONPatchError` naming the
operation index and the reason.

## JSON Merge Patch (RFC 7396)

```swift
// Apply a merge patch.
let merge = try JSONMergePatch(fromJSONString: #"{"age": null, "city": "Paris"}"#)
let merged = merge.apply(to: value)

// Create a merge patch that turns one value into another.
// `create` returns the patch as a `JSONValue`; wrap it to apply.
let updated = try JSONParser.parse(#"{"name": "alice", "age": 31, "city": "Paris"}"#)
let diffValue = JSONMergePatch.create(from: value, to: updated)
let diff = JSONMergePatch(diffValue)
let result = diff.apply(to: value)   // == updated
```

A merge patch is a value, not an array of operations. A `null` value
removes a member; an object merges member by member. A merge patch cannot
set a member to `null`, so `create` leaves such members out; use
`try JSONMergePatch.createExact(from:to:)` to get an error instead.

## Diff (produce a patch)

```swift
// Produce a JSON Patch that turns `from` into `to`.
let patch = JSONPatch.diff(from: value, to: updated)
let result = try patch.apply(to: value)   // == updated
```

Arrays are aligned with a longest-common-subsequence pass after skipping
the common prefix and suffix. The pass is capped at `maxArrayCells`
(default 4,000,000); past that the elements of the differing middle are paired by
position, which is still correct but not minimal.

Objects are diffed member by member. Arrays are aligned by their longest
common subsequence, so a single insertion produces one `add` rather than
a rewrite of the tail, and an element that changed is diffed in place. The
diff emits only `add`, `remove` and
`replace`.

## Codable bridging

`JSONValue` is `Codable`, and helpers bridge it to and from any
`Encodable`/`Decodable` type. The `JSONEncoder`/`JSONDecoder` are
injectable so you can configure a date strategy (or any other strategy)
on both sides.

```swift
struct User: Codable, Equatable {
    var name: String
    var age: Int
}

let user = User(name: "alice", age: 30)

// Encodable -> JSONValue.
let value = try user.asJSONValue()

// JSONValue -> Decodable.
let back = try User.fromJSONValue(value)

// Patch between models: encode, diff, apply, decode.
let before = try user.asJSONValue()
let after  = try User(name: "bob", age: 31).asJSONValue()
let patch  = JSONPatch.diff(from: before, to: after)
let patched = try patch.apply(to: before)
let updatedUser = try User.fromJSONValue(patched)
```

## Performance

The `JSONPatchBench` executable times applying a 1,000-operation patch to
a ~1 MB document. See `docs/PERF.md` for the measured numbers and how to
run it.

## Conformance

The package passes the public `json-patch-tests` suite and the
`JSONTestSuite` parsing cases (both vendored under `Tests/JSONPatchTests/
conformance/`). See `STATUS.md` for the current pass counts and the small
number of intentionally skipped cases.

## Web Pages

- [swift-json-pointer-patch on bristleconeit.com](https://bristleconeit.com/freeware/swift-json-pointer-patch/): what it does, how to install it, and the release notes

## License

MIT. See `LICENSE`.
