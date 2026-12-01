# 0001 — CI uses the Xcode-bundled Swift on macOS

## Context

`swift-actions/setup-swift` installs a standalone Swift toolchain. On
`macos-latest` that toolchain (Swift 6.1.3) does not match the runner's
Xcode 26.6 SDK (built with Swift 6.3.3), so building `XCTest` fails with
"this SDK is not supported by the compiler". On Linux there is no
Xcode, so a standalone toolchain is required.

## Decision

CI runs two jobs:

- `linux` (`ubuntu-24.04`): installs Swift 6.1 via
  `swift-actions/setup-swift@v2`, then runs `scripts/check.sh`. The
  runner is pinned to 24.04 because `ubuntu-latest` (26.04) is not
  supported by `setup-swift@v2`.
- `macos` (`macos-latest`): uses the Xcode-bundled `swift` (no
  `setup-swift` step), then runs `scripts/check.sh`.

`scripts/check.sh` is `swift build` + `swift test` and is the single
source of truth for what CI checks.

## Consequences

- The macOS job always tracks the Xcode version on `macos-latest`, so it
  may use a newer Swift than the Linux job. The package must therefore
  stay compatible with the older of the two (currently Swift 6.1 on
  Linux).
- If a future `macos-latest` Xcode ships a Swift older than the Linux
  toolchain, the Linux toolchain version must be lowered to match.
