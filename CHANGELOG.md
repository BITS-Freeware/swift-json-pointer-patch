# Changelog

All notable changes to this project are documented here. The format is
based on [Keep a Changelog](https://keepachangelog.com/), and the project
adheres to [Semantic Versioning](https://semver.org/).

## [Unreleased]

### Fixed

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

### Added

- `JSONParser.parse(_:maxDepth:)` and `JSONParser.defaultMaxDepth`.
- `JSONPatch.diff(from:to:maxArrayCells:)`.
- `JSONMergePatch.createExact(from:to:)` and `JSONMergePatchError`, for
  targets with explicit `null` members that a merge patch cannot express.
- `Sendable` conformance on `JSONSerializer`, `JSONParser` and the error
  types and their kinds.
- License texts next to the vendored conformance data.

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

[0.1.0]: https://github.com/BITS-Freeware/swift-json-pointer-patch/releases/tag/v0.1.0
