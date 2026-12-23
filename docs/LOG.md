# Log

Older entries from `STATUS.md` are moved here as the log grows. Newest
first.

## Disabled Conformance Cases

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

## Entries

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
- 2026-12-01: M4 — Conformance: vendored `json-patch-tests` passes.
  108 cases (92 `tests.json` + 16 `spec_tests.json`), all
  expected-error cases included; 4 upstream-`disabled` cases skipped
  and listed in STATUS.md. Added `JSONParser.parseLenient` (internal)
  to load the malformed fixtures. `check.sh` green (82 test methods).
- 2026-12-01: M3 — `JSONPatch` (RFC 6902): decode a patch document and
  apply `add`/`remove`/`replace`/`move`/`copy`/`test`, atomic, errors
  name the failing operation by index. All 16 Appendix A examples
  (A.1–A.16) + root/array/move/copy edge cases + atomicity + §4.6
  equality tested. `check.sh` green (79 tests).
- 2026-12-01: M2 — `JSONPointer` (RFC 6901): JSON string + URI fragment
  forms, `~0`/`~1` escaping, percent-encoding/decoding, resolution, and
  `JSONPointerError` naming the failing token. RFC 6901 §5.1 + §6
  examples and all error cases tested. `check.sh` green (40 tests).
- 2026-12-01: M1 — `JSONValue`/`JSONNumber`, strict byte-level RFC 8259
  parser (duplicate keys rejected, depth cap 1000), compact + pretty
  serializer, RFC 6902 §4.6 equality. JSONTestSuite parsing conformance:
  93/95 `y_` (2 duplicate-key cases rejected by spec), 188/188 `n_`,
  35 `i_` recorded in `docs/PARSING.md`. `check.sh` green (20 tests).
- 2026-12-01: CI fix — macOS job uses Xcode-bundled Swift (standalone
  toolchain mismatched the runner SDK); Linux pinned to ubuntu-24.04
  (setup-swift@v2 rejects 26.04). See `docs/decisions/0001`. CI green.
- 2026-12-01: M0 — Package `JSONPatch`, `scripts/check.sh`, CI
  (ubuntu + macos), vendored `json-patch-tests` + `JSONTestSuite` with
  `SOURCE.md`. `check.sh` green locally.
- 2026-12-01: repository set up with README, AGENTS, ROADMAP and STATUS.
