# 0002 — Numbers keep integers and decimals apart

## Context

`JSONValue` needs a number representation. The ROADMAP fixes this:
"Numbers keep integers and decimals apart and exact." A single `Double`
cannot do that — it collapses `123` and `123.0` into one value and loses
precision on integers above 2⁵³. The JSONTestSuite `i_` cases also
exercise exponents that overflow to ±infinity and integers too large for
64 bits; the suite does not mandate a single behavior for those, it
records whatever the implementation does.

## Decision

A JSON number is stored as `JSONNumber`, an enum with two cases:

- `.int(Int64)` — for numbers with no fractional or exponent part that
  fit in 64 bits. These are exact.
- `.double(Double)` — for every other number (fractional part, exponent,
  or an integer too large for `Int64`).

The parser decides the case from the token:

- A token matching `-?(0|[1-9][0-9]*)` (no `.`, no `e`) is parsed as an
  integer. If it fits in `Int64` it is stored as `.int`; otherwise it is
  stored as `.double` (rounded).
- Any token with a `.` or `e`/`E` is stored as `.double`.

Equality follows RFC 6902 §4.6: two numbers are equal iff they have the
same numeric value. So `.int(123) == .double(123.0)`. `JSONNumber`
implements `==` by numeric value and `Hashable` by the `Double` value,
which keeps the "equal values have equal hashes" invariant.

Consequences for the `i_` cases, recorded in `docs/PARSING.md`:

- Exponent overflow (`1e9999`, …) produces `.double(±infinity)`.
- Exponent underflow (`123e-10000000`) produces `.double(0.0)`.
- Integers too large for `Int64` are stored as `.double` (rounded).

## Consequences

- A value that parsed to `±infinity` cannot be re-serialized as valid
  JSON (the serializer emits `null` for it). This only affects the `i_`
  overflow cases, which the suite does not require to round-trip.
- Integer precision above 2⁵³ is not preserved (they become `.double`).
- Keeping the integer/decimal split means the diff (M6) can tell `123`
  from `123.0` and the patch `test` operation (M3) compares by value,
  matching the RFC.
