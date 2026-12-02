# Changelog

All notable changes to this project are documented here. The format is
based on [Keep a Changelog](https://keepachangelog.com/), and the project
adheres to [Semantic Versioning](https://semver.org/).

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
- **JSON Merge Patch (RFC 7386)** — `JSONMergePatch` applies a merge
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
