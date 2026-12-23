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
  fit in `Int64`. These are exact.
- `.double(Double)` — for every other number (fractional part, exponent,
  or an integer too large for `Int64`).

The parser decides the case from the token:

- A token matching `-?(0|[1-9][0-9]*)` (no `.`, no `e`) is parsed as an
  integer. If it fits in `Int64` it is stored as `.int`; otherwise it is
  stored as `.double` (rounded).
- Any token with a `.` or `e`/`E` is stored as `.double`.

Equality follows RFC 6902 §4.6: two numbers are equal iff they have the
same numeric value. So `.int(123) == .double(123.0)`. `JSONNumber`
implements `==` by exact numeric value: two integers compare as `Int64`,
and an integer equals a decimal only if the decimal is integral and
converts to that exact `Int64` (so `9007199254740992` and
`9007199254740993` differ). `Hashable` hashes integral values as `Int64`,
which keeps the "equal values have equal hashes" invariant. (Amended
2026-12-04: equality used to go through `Double`.)

Consequences for the `i_` cases, recorded in `docs/PARSING.md`:

- Exponent overflow (`1e9999`, …) is rejected with a parse error, because
  infinity cannot be written back as JSON (amended 2026-12-04; it used to
  produce `.double(±infinity)` and serialize as `null`).
- Exponent underflow (`123e-10000000`) produces `.double(0.0)`.
- Integers too large for `Int64` are stored as `.double` (rounded).

## Amendment, 2026-12-23: Exact Beyond 64 Bits

Rounding changed parts of a document that a patch does not touch, such as a
20-digit identifier, and made `test` succeed for two different ones. A number
that neither an `Int64` nor a `Double` stands for now keeps its text too, and
`JSONNumber.text` and the serializer write it. "Stands for" means that the
shortest text of the `Double` is the same decimal number, so `0.1` is an
ordinary `Double`, and `0.1000000000000000000001` is not equal to it.

`kind` still has its two cases, with the nearest `Double` for these numbers,
so existing code compiles and behaves as before. The text is held by a
reference, which keeps `JSONValue` as small as it was.

## Consequences

- The parser never produces `±infinity`. A caller can still build one
  with `JSONNumber(double: .infinity)`; the serializer writes `null` for
  non-finite values.
- Reading `kind` or `doubleValue` of a number beyond 64 bits rounds it;
  `text` does not.
- Keeping the integer/decimal split means the diff (M6) can tell `123`
  from `123.0` and the patch `test` operation (M3) compares by value,
  matching the RFC.
