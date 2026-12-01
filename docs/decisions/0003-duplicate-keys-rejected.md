# 0003 — Duplicate keys are rejected, even in `y_` cases

## Context

The M1 milestone body says: "Objects keep insertion order and **reject
duplicate keys on parse**." But the M1 "Done when" line says "every
`JSONTestSuite` `y_` case parses." The vendored JSONTestSuite contains two
`y_` (should-parse) cases with duplicate keys:

- `y_object_duplicated_key.json` — `{"a": 1, "a": 2}`
- `y_object_duplicated_key_and_value.json` — `{"a": 1, "a": 1}`

These two requirements conflict for those two cases.

## Decision

The milestone body's requirement wins: the parser **rejects** duplicate
object keys with `duplicate key at byte N`. The two duplicate-key `y_`
cases are therefore treated as documented deviations — they are expected
to be rejected, not parsed.

Rationale: duplicate keys make a JSON object ambiguous, and for a patch
library the ambiguity is load-bearing. A `test` or `replace` operation
that reads a duplicated key has no well-defined value to compare against
or replace. Rejecting them at parse time is the safe, unambiguous choice
and matches the milestone's explicit instruction.

The conformance test asserts the two cases throw, and the deviation is
recorded in `docs/PARSING.md` under "Deviations from the `y_` set."

## Consequences

- The "Done when" line is read as "every `y_` case parses **except the
  two duplicate-key cases, which are rejected by spec**."
- Any future `y_` case with duplicate keys must be added to the
  `yRejected` set in `ConformanceParsingTests` and to `docs/PARSING.md`.
- The parser's duplicate-key check is per-object (a `Set<String>` of keys
  seen in the current object), so nested objects are checked
  independently.
