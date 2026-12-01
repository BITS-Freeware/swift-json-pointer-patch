# Status

- **Current milestone:** M1 (done) → M2
- **Last done:** M1 — `JSONValue` + `JSONNumber`, strict RFC 8259 parser,
  serializer, JSONTestSuite parsing conformance (2026-12-01).
- **Next step:** M2 — JSON Pointer (RFC 6901): parse, resolve, and
  RFC 6901 §5/§6 example tests.
- **Blocked on:** nothing.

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

- 2026-12-01: repository set up with README, AGENTS, ROADMAP and STATUS.
- 2026-12-01: M0 — Package `JSONPatch`, `scripts/check.sh`, CI
  (ubuntu + macos), vendored `json-patch-tests` + `JSONTestSuite` with
  `SOURCE.md`. `check.sh` green locally.
- 2026-12-01: CI fix — macOS job uses Xcode-bundled Swift (standalone
  toolchain mismatched the runner SDK); Linux pinned to ubuntu-24.04
  (setup-swift@v2 rejects 26.04). See `docs/decisions/0001`. CI green.
- 2026-12-01: M1 — `JSONValue`/`JSONNumber`, strict byte-level RFC 8259
  parser (duplicate keys rejected, depth cap 1000), compact + pretty
  serializer, RFC 6902 §4.6 equality. JSONTestSuite parsing conformance:
  93/95 `y_` (2 duplicate-key cases rejected by spec), 188/188 `n_`,
  35 `i_` recorded in `docs/PARSING.md`. `check.sh` green (20 tests).
