#!/usr/bin/env bash
# Runs the tests. With only the Command Line Tools installed (no Xcode),
# Swift Testing's macro plugin sits in a folder SwiftPM doesn't search, so
# point the compiler at it when it's there.
set -euo pipefail
cd "$(dirname "$0")/.."

plugins=/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing
if [[ -d "$plugins" ]]; then
  exec swift test -Xswiftc -plugin-path -Xswiftc "$plugins" "$@"
fi
exec swift test "$@"
