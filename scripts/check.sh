#!/bin/sh
# Runs exactly what CI runs: build, then test.
set -eu

swift build
swift test
