# Roadmap

Goal: `swift-json-pointer-patch` 0.1.0, a dependency-free Swift library (5.10+, macOS 13+, iOS 16+, Linux) that implements JSON Pointer (RFC 6901), JSON Patch (RFC 6902) and JSON Merge Patch (RFC 7386) on its own JSON value type, with a diff that produces a patch and `Codable` bridging.

Fixed choices: Swift Package Manager only; one library product, `JSONPatch`; no dependencies outside the Swift standard library and Foundation; MIT license; `scripts/check.sh` runs exactly what CI runs (`ubuntu-latest` and `macos-latest`, free on public repositories).

Oracles:
- Every example in RFC 6901 sections 5 and 6, RFC 6902 Appendix A, and RFC 7386 Appendix A, written into tests with the section number in each test name.
- The `json-patch-tests` suite (github.com/json-patch/json-patch-tests: `tests.json` and `spec_tests.json`), vendored under `Tests/Conformance/json-patch-tests/` with a `SOURCE.md` naming the upstream commit and license. If its license does not allow vendoring, do not vendor it: record that in a decision and write equivalent cases from the RFCs.
- The `JSONTestSuite` parsing cases (github.com/nst/JSONTestSuite, MIT): every `y_` case must parse and every `n_` case must be rejected. Vendor them the same way.

## M0: Skeleton and CI
Package `JSONPatch`, `scripts/check.sh` (swift build, swift test), `.github/workflows/ci.yml` on `ubuntu-latest` and `macos-latest`, and the vendored suites with their `SOURCE.md` files.
Done when: `scripts/check.sh` passes locally and on CI.

## M1: JSON values
`JSONValue` (null, bool, number, string, array, object). Objects keep insertion order and reject duplicate keys on parse. Numbers keep integers and decimals apart and exact (record the representation in a decision). A parser and serializer for JSON text (RFC 8259) of our own, since `JSONSerialization` loses key order and number kinds. Equality as RFC 6902 section 4.6 defines it: numbers equal by value, object member order ignored.
Done when: every `JSONTestSuite` `y_` case parses, every `n_` case is rejected with a position, the `i_` results are recorded in `docs/PARSING.md`, and parse, serialize, parse gives the same value for every `y_` case.

## M2: JSON Pointer
Parse and format pointers, `~0` and `~1` escaping, the URI fragment form with percent-encoding, resolve against a value, and clear errors that name the token that failed. Array index rules: no leading zeros, and `-` means "past the end" (valid only where RFC 6902 allows it).
Done when: every RFC 6901 example passes, plus unit tests for each error case.

## M3: JSON Patch
Decode a patch document and apply `add`, `remove`, `replace`, `move`, `copy` and `test`. Application is atomic: on any error the original value is unchanged and the error names the failing operation by index.
Done when: every RFC 6902 Appendix A example passes.

## M4: Conformance
Every case in the vendored `json-patch-tests` passes, including the expected-error cases. Cases marked `disabled` upstream are skipped and listed in `STATUS.md` with the reason.
Done when: the full suite passes on CI. Record the pass count in `STATUS.md`.

## M5: Merge Patch
Apply a merge patch (RFC 7386) and create one from two values.
Done when: every RFC 7386 Appendix A example passes, and for 500 seeded random value pairs, applying the created merge patch to the first gives the second (where merge patch can express it; document the null-value limit).

## M6: Diff
`JSONPatch.diff(from:to:)` returns a patch that turns the first value into the second. Arrays use a longest-common-subsequence pass so a single insertion produces one `add`, not a rewrite of the tail.
Done when: for 1,000 seeded random value pairs, applying the diff to the first value gives the second; and unit tests pin the exact patch for at least ten small cases.

## M7: Codable bridging and performance
`JSONValue` is `Codable`; helpers turn any `Encodable` into a `JSONValue` and decode a `JSONValue` into any `Decodable`, so a model can be patched directly. A benchmark applies a 1,000-operation patch to a 1 MB document; record the result in `docs/PERF.md` and run a quick mode in `scripts/check.sh`.
Done when: tests cover the bridging (nested types, optionals, dates through a strategy), and the benchmark runs in `scripts/check.sh`.

## M8: Documentation and 0.1.0
README API guide with examples verified against the real API, `CHANGELOG.md`, and tag `v0.1.0`.
Done when: the tag is pushed with CI green. Then list "Move to BITS-Freeware" under Needs the Maintainer.
