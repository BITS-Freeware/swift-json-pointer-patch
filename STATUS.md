# Status

- **Current milestone:** M0 (done) → M1
- **Last done:** M0 skeleton + CI + vendored suites (2026-12-01).
- **Next step:** M1 — `JSONValue`, JSON parser + serializer, JSONTestSuite conformance.
- **Blocked on:** nothing.

## Notes

- Old `swift-toml` work (M0–M8, `v0.1.0`) is preserved in
  `work/Geist.old-20261201` (the remote was reset to this new project).
- Vendored suites: `json-patch-tests` (Apache-2.0) and `JSONTestSuite`
  parsing cases (MIT), each with a `SOURCE.md`.
- `scripts/check.sh` = `swift build` + `swift test` (matches CI).

## Needs the Maintainer

- Nothing yet.

## Log

- 2026-12-01: repository set up with README, AGENTS, ROADMAP and STATUS.
- 2026-12-01: M0 — Package `JSONPatch`, `scripts/check.sh`, CI
  (ubuntu + macos), vendored `json-patch-tests` + `JSONTestSuite` with
  `SOURCE.md`. `check.sh` green locally.
- 2026-12-01: CI fix — macOS job uses Xcode-bundled Swift (standalone
  toolchain mismatched the runner SDK). See `docs/decisions/0001`.
