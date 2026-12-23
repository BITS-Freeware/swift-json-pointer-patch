# 0004 — Diff uses add/remove/replace with an LCS array pass

## Context

M6 needs `JSONPatch.diff(from:to:)` to produce a patch that turns one
value into another. The ROADMAP fixes the array behavior: "Arrays use a
longest-common-subsequence pass so a single insertion produces one
`add`, not a rewrite of the tail." It does not fix which operations the
diff may use, or how objects are diffed.

## Decision

The diff emits only `add`, `remove`, and `replace` operations (no
`move`/`copy`/`test`), which keeps the produced patch easy to reason
about and always applicable to `from`.

- **Objects** are diffed member by member, walking `to` in its member
  order: a member present only in `to` is `add`ed; a member in both is
  recursed into (or `replace`d if the values differ); a member present
  only in `from` is `remove`d (in `from`'s order, so the patch is
  deterministic).
- **Arrays** are aligned by their longest common subsequence (LCS),
  comparing elements with RFC 6902 §4.6 equality. The unmatched `from`
  elements are `remove`d (highest index first, so lower indices stay
  valid) and the unmatched `to` elements are `add`ed at their target
  indices. A changed element is not part of the common subsequence, so
  it becomes a `remove` followed by an `add` at the same index — not a
  `replace`. This is the natural LCS outcome and still satisfies the
  "single insertion = one `add`" requirement.
- **Root** changes (scalar or type change) are a single `replace` at the
  empty pointer; the applier accepts `replace`/`add` at the root and
  rejects `remove` at the root, so the diff never emits a root `remove`.

## Amendment, 2026-12-23: Changed Elements

A changed element was removed and added again, whole. Changing one member of a
large object in an array therefore produced a patch with the entire object in
it. The unmatched elements of both arrays are now paired by position, and each
pair is diffed like any other two values. Only what is left over is removed or
added. Arrays more than 16 levels inside each other are replaced whole, since
aligning each level costs a pass over everything below it.

## Consequences

- The patch is minimal in the LCS sense for arrays and exact for
  objects, but not always the fewest possible operations overall (pairing by
  position can miss that an element moved and changed at once).
- Because the diff only uses `add`/`remove`/`replace`, the 1,000-pair
  round-trip test (applying the diff to `from` yields `to`) exercises
  the applier's handling of indexed `add` and `remove` at every depth.
