# Status

- **Current milestone:** maintenance after 0.2.0 (all milestones M0 to M8 are done).
- **Last done:** second review: exact numbers beyond 64 bits, linear patches on
  objects, diffs inside array elements, and patches as JSON (2026-12-23).
- **Next step:** none open.
- **Blocked on:** nothing.

## Needs the Maintainer

- Decide on the breaking changes the audit raised: renaming the public types
  that collide with other libraries (`JSONValue`, `JSONParser`,
  `JSONSerializer`, `JSONParseError`, `JSONNumber`, `JSONMember`) or moving to
  a module name that avoids it, sharing one JSON package across the sibling
  repositories, and turning on Swift 6 language mode.

## Notes

- Vendored suites: `json-patch-tests` (Apache-2.0) and `JSONTestSuite`
  parsing cases (MIT), each with a `SOURCE.md`. The 4 cases that the suite
  marks `disabled` are skipped; `docs/LOG.md` says why.
- `scripts/check.sh` = `swift build` + `swift test` (matches CI);
  `--quick` also runs the small benchmark.
- Numbers: `JSONNumber` = `Int64` | `Double`, with every digit kept
  (decision 0002).
  Equality is RFC 6902 §4.6 (numbers by value, object member order
  ignored). Parser rejects duplicate keys and caps nesting at 1000.
- Parsing conformance: 93/95 `y_` parse + round-trip (2 duplicate-key
  `y_` cases rejected by spec), 188/188 `n_` rejected, 35 `i_` recorded
  in `docs/PARSING.md`.

## Log

Newest first; older entries are in `docs/LOG.md`.

- 2026-12-29: the working guide says which cryptography may be added.
- 2026-12-23: Second review (see the changelog), CI without third-party
  actions. `check.sh` green (174 test methods).
- 2026-12-04: Verification pass: `apply` limits (`maxDepth`,
  `maxCopiedNodes`), in-place edits that really are in place, linear diff
  and merge-patch creation on deep input, U+FEFF fragment fix, seeded
  property and fuzz tests. `check.sh` green (155 test methods).
- 2026-12-23: `JSONValue(encodable:)` undoes the 17-digit doubles of older
  Apple systems.
- 2026-12-23: version 0.2.0.
- 2026-12-24: releases come from a workflow once CI passes on `main`.
- 2026-12-25: the README lists the web pages to keep current with each release.
