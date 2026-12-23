# Changelog

All notable changes to this project are documented here. The format is
based on [Keep a Changelog](https://keepachangelog.com/), and the project
adheres to [Semantic Versioning](https://semver.org/).

## [Unreleased]

## [0.2.0] - 2026-12-23

### Fixed

- `JSONValue(encodable:)` reads a `Double` back as itself on older Apple
  systems, where Foundation writes `1.1` as `1.1000000000000001`.
- Numbers keep every digit. An integer beyond 64 bits or a long decimal was
  rounded to the nearest `Double`, also in parts of a document that a patch
  does not touch, and two different ones could pass a `test`.
- Applying a patch takes linear time in its length for objects, as it did for
  arrays. A patch that adds 40,000 members took 44 seconds and takes 0.03.
- `JSONPatch.diff` changes an array element where it is, instead of removing
  it and adding it whole.
- Overlong UTF-8 sequences, such as `C0 AF` for "/", are refused.
- A `%` without two hex digits in a URI fragment is refused.
- Moving a value onto itself changes nothing. Moving the root onto itself
  failed.
- A bad pointer in a patch document throws a `JSONPatchError` that names the
  operation, instead of a bare `JSONPointerError`.
- Encoding a `JSONValue` with a `JSONEncoder` that has a key strategy no
  longer renames the keys of the data.

- Integers compare exactly: `9007199254740992` and `9007199254740993` are
  no longer equal, so `test` and `diff` handle them correctly.
- Behavior change: numbers that overflow `Double` (such as `1e999`) are
  now a parse error instead of silently becoming `null` when serialized.
- Behavior change: `JSONPointer(string:)` rejects `~` not followed by `0`
  or `1` (for example `/a~2`), and invalid UTF-8 in a URI fragment.
- Object keys, string values and pointer tokens compare by code point, not
  canonical equivalence, so `"\u00e9"` and `"e\u0301"` are different keys.
- JSON Merge Patch is RFC 7396 (the documentation said RFC 7386).
- `JSONPatch.apply` is linear in the number of operations (it used to
  rebuild the parent containers on every operation).
- `JSONPatch.diff` skips the common prefix and suffix of arrays and bounds
  its LCS table (`maxArrayCells`); object diff and merge patch use hash
  lookups instead of linear scans.
- `JSONPatch.apply` no longer copies the parent array or object on every
  `add`, `remove` or `replace`, which made long patches quadratic.
- `JSONPatch.diff` and `JSONMergePatch.create` are linear on deeply nested
  documents (they compared every subtree at every level), and the array
  LCS compares each element once instead of once per table cell.
- `JSONPointer(uriFragment:)` keeps a leading U+FEFF instead of dropping
  it as a byte order mark, so `#%EF%BB%BF/a` is rejected rather than read
  as `/a`.
- Behavior change: `JSONPatch.apply` rejects an operation that would nest
  a value deeper than `maxDepth` (default: the parser's limit, 1000), and
  stops once `copy` operations have duplicated more than `maxCopiedNodes`
  values (default 1,000,000). A few dozen root copies used to build a
  document too large to serialize, and stacked values could exceed the
  depth the parser and the recursive equality and diff code handle.

### Added

- `JSONPatch.jsonValue` and `JSONPatchOperation.jsonValue`, the JSON form of a
  patch, and `JSONPatch(_:)`, which reads it from a `JSONValue`.
- `JSONPatch`, `JSONMergePatch`, and `JSONPointer` are `Codable`, `JSONPatch`
  is `Hashable`, and `JSONPointerError` and `JSONPatchError` are `Equatable`.
- `JSONNumber.text` and `JSONNumber(text:)`.
- `JSONParser.parse(_:maxDepth:)` and `JSONParser.defaultMaxDepth`.
- `JSONPatch.diff(from:to:maxArrayCells:)`.
- `JSONPatch.apply(to:maxDepth:maxCopiedNodes:)`,
  `JSONPatch.defaultMaxCopiedNodes` and
  `JSONPatchError.Kind.limitExceeded`.
- `JSONMergePatch.createExact(from:to:)` and `JSONMergePatchError`, for
  targets with explicit `null` members that a merge patch cannot express.
- `Sendable` conformance on `JSONSerializer`, `JSONParser` and the error
  types and their kinds.
- License texts next to the vendored conformance data.
- Seeded property tests and a mutation fuzz test over the conformance
  inputs.

### Changed (source compatibility)

- `JSONPatchError.Kind` has a new case, `limitExceeded`; an exhaustive
  `switch` over it needs a new branch.
- `apply(to:)`, `diff(from:to:)` and `JSONParser.parse(_:)` gained
  defaulted parameters. Calls are unchanged, but a function reference
  written as `patch.apply(to:)` must now name the full signature.
- `JSONMember` and `JSONPointer` equality compare keys and tokens by code
  point instead of canonical equivalence.

## [0.1.0] - 2026-12-01

First release.

### Added

- **JSON Pointer (RFC 6901)** — `JSONPointer` parses the JSON string and
  URI fragment forms, handles `~0`/`~1` escaping and percent-encoding,
  and resolves against a `JSONValue`. `JSONPointerError` names the
  failing token.
- **JSON value type** — `JSONValue` and `JSONNumber` with a strict
  byte-level RFC 8259 parser (duplicate keys rejected, depth cap 1000),
  a compact and a pretty serializer, and RFC 6902 §4.6 equality (numbers
  compare by value, object members compare by key). `JSONValue` is
  `Equatable`, `Hashable`, `Sendable` and `Codable`.
- **JSON Patch (RFC 6902)** — `JSONPatch` decodes a patch document and
  applies `add`, `remove`, `replace`, `move`, `copy` and `test`
  atomically. `JSONPatchError` names the failing operation by index.
- **JSON Merge Patch (RFC 7396)** — `JSONMergePatch` applies a merge
  patch and `create(from:to:)` produces one that turns a value into
  another.
- **Diff** — `JSONPatch.diff(from:to:)` produces a patch that turns one
  value into another. Objects are diffed member by member; arrays are
  aligned by their longest common subsequence so a single insertion is
  one `add`.
- **Codable bridging** — `JSONValue` bridges to and from any
  `Encodable`/`Decodable` type with an injectable `JSONEncoder`/
  `JSONDecoder`.
- **Conformance** — held to the public `json-patch-tests` suite and the
  `JSONTestSuite` parsing cases, both vendored under
  `Tests/JSONPatchTests/conformance/`.
- **Performance** — `JSONPatchBench` executable and `docs/PERF.md`.

[0.2.0]: https://github.com/BITS-Freeware/swift-json-pointer-patch/releases/tag/v0.2.0
[0.1.0]: https://github.com/BITS-Freeware/swift-json-pointer-patch/releases/tag/v0.1.0
