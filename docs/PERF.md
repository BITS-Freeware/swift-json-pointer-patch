# Performance

The benchmark is the `JSONPatchBench` executable target. It builds a
document of string members, builds a 1,000-operation `replace` patch
targeting distinct members, warms up once (not counted), then times a
single `apply` of the full patch.

## How to run

```sh
swift build
.build/debug/JSONPatchBench          # full: ~1 MB document, 1,000 ops
.build/debug/JSONPatchBench --quick  # quick: small document, 200 ops
```

`scripts/check.sh --quick` runs the quick benchmark after the tests, so
the fast local check exercises the perf path. CI runs the plain
`scripts/check.sh` (build + test only); the benchmark is a local tool.

## Measured (Apple silicon, macOS, Debug build)

| mode   | document bytes | patch ops | apply time | ops/s |
|--------|---------------:|----------:|-----------:|------:|
| full   | 1,038,891      | 1,000     | 1.654 s    | 605   |
| quick  | 56,891         | 200       | 0.019 s    | 10,776 |

## Notes

- The Debug build is not optimized; a release build (`swift build -c
  release`) will be faster. These numbers are a baseline, not a target.
- Those figures are for 0.1.0, where each operation searched and copied the
  object it changed. Since then `apply` edits a working document
  (`docs/decisions/0006-working-document.md`): the full benchmark takes about
  0.006 s in a release build on Linux, or 170,000 operations a second, and the
  time no longer grows with the size of the containers.
- The benchmark is deterministic in shape (fixed member count, key
  width, and operation count); only the wall-clock time varies between
  runs.
