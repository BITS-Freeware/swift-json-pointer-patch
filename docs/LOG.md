# Log

Older entries from `STATUS.md` are moved here as the log grows. Newest
first.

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
