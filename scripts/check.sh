#!/bin/sh
# Runs exactly what CI runs: build, then test.
#
# With --quick it also runs the benchmark in quick mode (a small document)
# so the fast local check still exercises the perf path without the full
# ~1 MB run.
set -eu

swift build
swift test

if [ "${1:-}" = "--quick" ]; then
    echo "benchmark (quick)"
    .build/debug/JSONPatchBench --quick
fi
