# Status

- **Current milestone:** M8 (done) → all milestones complete
- **Last done:** M8 — README API guide (every example verified by
  `READMEExamplesTests`), `CHANGELOG.md`, and tag `v0.1.0`. `check.sh`
  green (113 test methods) (2026-12-01).
- **Next step:** none — all milestones M0–M8 are done.
- **Blocked on:** nothing.

## Needs the Maintainer

- Decide on the breaking changes the audit raised, deliberately left out of
  the audit-fix change: renaming the public types that collide with
  other libraries (`JSONValue`, `JSONParser`, `JSONSerializer`,
  `JSONParseError`, `JSONNumber`, `JSONMember`) or moving to a module name
  that avoids it, sharing one JSON package across the sibling repos, and
  turning on Swift 6 language mode.
- Confirm the new 5.10 CI job passes on GitHub (it could not be run
  locally; the local toolchain is Swift 6.2).
- Optional: integers of 2^64 or more still become `Double` and lose
  precision (decision 0002); decide whether to add an arbitrary-precision
  number type.

## M4: disabled cases (skipped, per ROADMAP)

The suite marks 4 cases `disabled`; they are skipped and pinned in
`ConformancePatchTests.testDisabledCasesAreSkipped`:

- **Toplevel scalar values OK?** — `replace` of a scalar root document.
  Upstream is unsure whether a scalar is a valid target document; we
  treat the root as a document, so this is ambiguous, not a bug.
- **Whole document** — `test` of the whole document with no `path`.
  Same ambiguity: a root `test` with no path is not expressible in our
  pointer model (a pointer always names a member or the root).
- **duplicate ops** — an operation with two `op` members. Our strict
  JSON parser rejects duplicate keys at parse time, so the patch is
  rejected (correctly) but by the parser, not the patch decoder.
- **A.13 Invalid JSON Patch Document** — same duplicate-`op` situation
  as above.

## Notes

- Vendored suites: `json-patch-tests` (Apache-2.0) and `JSONTestSuite`
  parsing cases (MIT), each with a `SOURCE.md`.
- `scripts/check.sh` = `swift build` + `swift test` (matches CI);
  `--quick` also runs the small benchmark.
- Numbers: `JSONNumber` = `Int64` (exact) | `Double` (decision 0002).
  Equality is RFC 6902 §4.6 (numbers by value, object member order
  ignored). Parser rejects duplicate keys and caps nesting at 1000.
- Parsing conformance: 93/95 `y_` parse + round-trip (2 duplicate-key
  `y_` cases rejected by spec), 188/188 `n_` rejected, 35 `i_` recorded
  in `docs/PARSING.md`.

## Log

Newest first; older entries move to `docs/LOG.md`.

- 2026-12-04: Verification pass: `apply` limits (`maxDepth`,
  `maxCopiedNodes`), in-place edits that really are in place, linear diff
  and merge-patch creation on deep input, U+FEFF fragment fix, seeded
  property and fuzz tests. `check.sh` green (155 test methods).
- 2026-12-04: Audit fixes: exact Int64 equality, code point keys, strict
  pointer escapes, out-of-range numbers rejected, in-place patch apply,
  bounded diff, `createExact`, RFC 7396 docs, `Sendable`, license texts,
  5.10 CI job, hostile-input tests (decision 0005).

- 2026-12-01: M8 — README API guide (every example verified by
  `READMEExamplesTests`), `CHANGELOG.md`, tag `v0.1.0`. `check.sh`
  green (113 test methods).
- 2026-12-01: M7 — Codable bridging (`JSONValue` ↔ any `Encodable`/
  `Decodable`, injectable encoder/decoder) + `JSONPatchBench` perf
  executable (~1 MB doc, 1,000 ops: 1.65 s / 605 ops/s, Debug) and
  `docs/PERF.md`; `check.sh --quick` runs the small bench. `check.sh`
  green (107 test methods).
- 2026-12-01: M6 — `JSONPatch.diff(from:to:)`: objects diffed member by
  member, arrays via longest-common-subsequence (single insertion = one
  `add`). 1,000 seeded random pairs round-trip; 12 small cases pin the
  exact patch. `check.sh` green (100 test methods).
- 2026-12-01: M5 — `JSONMergePatch` (RFC 7396): apply a merge patch and
  create one from a (from, to) pair. All 15 Appendix A examples pass;
  500 seeded random value pairs round-trip (null-value limit
  documented). `check.sh` green (86 test methods).
