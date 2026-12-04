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
- `JSONPatch.apply` enforces two limits (added in a later verification
  pass): no operation may nest a value deeper than `maxDepth` (default
  1000, the parser's limit), and `copy` operations may duplicate at most
  `maxCopiedNodes` values in total (default 1,000,000). A `move` into a
  deeper position counts the moved values against the same budget,
  because their depth has to be measured. Without these, about 20 root
  copies build a document of a million values, and `add`/`copy`/`move`
  can stack parsed values past the depth the recursive code handles.
- `diff` and `JSONMergePatch.create` recurse member by member instead of
  comparing whole subtrees first (which cost size times depth), and the
  array LCS numbers equal elements once and compares those numbers.

## Consequences

- Inputs such as `1e999` that used to parse now throw `JSONParseError`.
- Pointers such as `/a~` that used to parse now throw.
- Integers of 2^64 or more still become `Double` and lose precision.
- Patches that copy more than a million values, or build documents deeper
  than 1000 levels, now fail with `.limitExceeded` unless the caller
  raises the limits.
- Finding a member of an object during `apply` is still a linear scan, so
  a long patch against one very wide object costs operations times width
  (about 2 s for 20,000 replaces on a 20,000-member object in a release
  build).
- Renaming the colliding public types (`JSONValue`, `JSONParser`, ...) is
  a breaking change left for the maintainer.
