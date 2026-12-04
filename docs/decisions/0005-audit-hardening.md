# 0005 — Audit hardening: exact numbers, code point keys, bounded work

## Context

An audit found that numbers above 2^53 compared equal through `Double`,
that object keys compared by canonical equivalence (RFC 8259 and RFC 6901
compare by code point), that `1e999` could not round-trip, that
`/a~2` was accepted as a pointer, and that diff and patch application had
quadratic time or memory.

## Decision

- Integer numbers compare exactly as `Int64` (decision 0002, amended).
- Keys, pointer tokens and string values compare by UTF-8 bytes through
  `jsonStringsEqual`/`ScalarKey`; `hash` is order-independent for objects.
- `JSONPointer(string:)` accepts only `~0` and `~1` escapes.
- The parser rejects numbers that overflow `Double`. The nesting limit
  (default 1000) is now an argument of `JSONParser.parse`.
- `JSONPatch.apply` edits a private copy in place instead of rebuilding
  each parent.
- `diff` strips the common prefix and suffix of arrays and caps the LCS
  table at `maxArrayCells` (default 4,000,000); beyond that the differing
  middle is removed and re-added.
- `JSONMergePatch.createExact` throws when the target needs an explicit
  `null`; `create` keeps its non-throwing behaviour.

## Consequences

- Inputs such as `1e999` that used to parse now throw `JSONParseError`.
- Pointers such as `/a~` that used to parse now throw.
- Integers of 2^64 or more still become `Double` and lose precision.
- Renaming the colliding public types (`JSONValue`, `JSONParser`, ...) is
  a breaking change left for the maintainer.
