# Status

- **Current milestone:** M6 (done) → M7
- **Last done:** M6 — `JSONPatch.diff(from:to:)`: produces a patch that
  turns one value into another. Objects diffed member by member; arrays
  use a longest-common-subsequence pass so a single insertion is one
  `add`, not a tail rewrite. 1,000 seeded random value pairs round-trip
  (applying the diff to `from` gives `to`); 12 small cases pin the exact
  patch. `check.sh` green (100 test methods) (2026-12-01).
- **Next step:** M7 — Codable bridging and performance.
- **Blocked on:** nothing.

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

- Old `swift-toml` work (M0–M8, `v0.1.0`) is preserved in
  `work/Geist.old-20261201` (the remote was reset to this new project).
- Vendored suites: `json-patch-tests` (Apache-2.0) and `JSONTestSuite`
  parsing cases (MIT), each with a `SOURCE.md`.
- `scripts/check.sh` = `swift build` + `swift test` (matches CI).
- Numbers: `JSONNumber` = `Int64` (exact) | `Double` (decision 0002).
  Equality is RFC 6902 §4.6 (numbers by value, object member order
  ignored). Parser rejects duplicate keys and caps nesting at 1000.
- Parsing conformance: 93/95 `y_` parse + round-trip (2 duplicate-key
  `y_` cases rejected by spec), 188/188 `n_` rejected, 35 `i_` recorded
  in `docs/PARSING.md`.

## Needs the Maintainer

- Nothing yet.

## Log

Newest first; older entries move to `docs/LOG.md`.

- 2026-12-01: M6 — `JSONPatch.diff(from:to:)`: objects diffed member by
  member, arrays via longest-common-subsequence (single insertion = one
  `add`). 1,000 seeded random pairs round-trip; 12 small cases pin the
  exact patch. `check.sh` green (100 test methods).
- 2026-12-01: M5 — `JSONMergePatch` (RFC 7386): apply a merge patch and
  create one from a (from, to) pair. All 15 Appendix A examples pass;
  500 seeded random value pairs round-trip (null-value limit
  documented). `check.sh` green (86 test methods).
