# Parsing Conformance Notes

This records how the parser in `Sources/JSONPatch/JSONParser.swift` behaves
on the vendored JSONTestSuite parsing cases
(`Tests/Conformance/JSONTestSuite/test_parsing/`, upstream commit
`1ef36fa01286573e846ac449e8683f8833c5b26a`).

The suite has three prefixes:

- `y_` — must parse (95 cases)
- `n_` — must be rejected (188 cases)
- `i_` — implementation-dependent (35 cases)

## Summary

- All 93 non-duplicate `y_` cases parse, and parse → serialize → parse
  gives an equal value.
- All 188 `n_` cases are rejected with a byte position.
- The 35 `i_` cases are recorded below.

## Deviations from the `y_` set

The ROADMAP spec says objects **reject duplicate keys on parse**. Two `y_`
cases contain duplicate keys, so they are rejected here rather than parsed.
This is a deliberate, documented deviation from the upstream suite:

| Case | Reason |
| --- | --- |
| `y_object_duplicated_key.json` | duplicate key `a` |
| `y_object_duplicated_key_and_value.json` | duplicate key `a` |

Duplicate keys are ambiguous for a patch library (which value wins?), so the
parser rejects them with `duplicate key at byte N`. See
`docs/decisions/0003-duplicate-keys-rejected.md`.

## `i_` outcomes

`parsed` means the parser accepts the input and the serialized form is shown.
`rejected` means the parser rejects it (reason shown). These outcomes are
asserted in `ConformanceParsingTests.testICasesMatchRecordedOutcomes`, so a
silent change to the parser is caught.

| Case | Outcome |
| --- | --- |
| `i_number_double_huge_neg_exp.json` | parsed, digits kept |
| `i_number_huge_exp.json` | rejected (number out of range) |
| `i_number_neg_int_huge_exp.json` | rejected (number out of range) |
| `i_number_pos_double_huge_exp.json` | rejected (number out of range) |
| `i_number_real_neg_overflow.json` | rejected (number out of range) |
| `i_number_real_pos_overflow.json` | rejected (number out of range) |
| `i_number_real_underflow.json` | parsed, digits kept |
| `i_number_too_big_neg_int.json` | parsed, digits kept |
| `i_number_too_big_pos_int.json` | parsed → `[1e+20]` (the same number) |
| `i_number_very_big_negative_int.json` | parsed, digits kept |
| `i_object_key_lone_2nd_surrogate.json` | rejected: lone low surrogate |
| `i_string_1st_surrogate_but_2nd_missing.json` | rejected: lone high surrogate |
| `i_string_1st_valid_surrogate_2nd_invalid.json` | rejected: invalid low surrogate |
| `i_string_UTF-16LE_with_BOM.json` | rejected: not UTF-8 (BOM) |
| `i_string_UTF-8_invalid_sequence.json` | rejected: invalid UTF-8 |
| `i_string_UTF8_surrogate_U+D800.json` | rejected: invalid UTF-8 code point |
| `i_string_incomplete_surrogate_and_escape_valid.json` | rejected: lone high surrogate |
| `i_string_incomplete_surrogate_pair.json` | rejected: lone low surrogate |
| `i_string_incomplete_surrogates_escape_valid.json` | rejected: invalid low surrogate |
| `i_string_invalid_lonely_surrogate.json` | rejected: lone high surrogate |
| `i_string_invalid_surrogate.json` | rejected: lone high surrogate |
| `i_string_invalid_utf-8.json` | rejected: invalid UTF-8 |
| `i_string_inverted_surrogates_U+1D11E.json` | rejected: lone low surrogate |
| `i_string_iso_latin_1.json` | rejected: invalid UTF-8 continuation |
| `i_string_lone_second_surrogate.json` | rejected: lone low surrogate |
| `i_string_lone_utf8_continuation_byte.json` | rejected: invalid UTF-8 |
| `i_string_not_in_unicode_range.json` | rejected: invalid UTF-8 code point |
| `i_string_overlong_sequence_2_bytes.json` | rejected: invalid UTF-8 code point |
| `i_string_overlong_sequence_6_bytes.json` | rejected: invalid UTF-8 |
| `i_string_overlong_sequence_6_bytes_null.json` | rejected: invalid UTF-8 |
| `i_string_truncated-utf-8.json` | rejected: invalid UTF-8 continuation |
| `i_string_utf16BE_no_BOM.json` | rejected: not UTF-8 |
| `i_string_utf16LE_no_BOM.json` | rejected: not UTF-8 |
| `i_structure_500_nested_arrays.json` | parsed (depth 500, under the limit) |
| `i_structure_UTF-8_BOM_empty_object.json` | rejected: not UTF-8 (BOM) |

Notes on the number cases: every number keeps its value. Integers that fit in
`Int64` are stored as one, a number that a `Double` stands for exactly is
stored as one, and any other number keeps its text next to the nearest
`Double`. A number beyond the range of `Double` is rejected, since there is no
nearest one. See `docs/decisions/0002-number-representation.md`.
