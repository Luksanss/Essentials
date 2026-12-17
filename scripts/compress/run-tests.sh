#!/bin/sh
# Builds the app's compressor with the app's Swift settings into a test harness and runs it on
# videos and photos the harness makes itself. Nothing is downloaded or uploaded, and everything it
# writes, the harness included, is in one temporary folder that's removed afterwards.
#
#   scripts/compress/run-tests.sh                          all scenarios
#   scripts/compress/run-tests.sh "the same file twice"    only the named ones
#   KEEP=1 scripts/compress/run-tests.sh                   leave the folder, to look at the results
set -eu

root="$(cd "$(dirname "$0")/../.." && pwd)"
work="$(mktemp -d "${TMPDIR:-/tmp}/essentials-compress-tests.XXXXXX")"
cleanup() {
  # The full-disk scenario mounts a small disk image there; it detaches it itself unless it died.
  if [ -d "$work/full-volume" ]; then hdiutil detach "$work/full-volume" -force >/dev/null 2>&1 || true; fi
  if [ -n "${KEEP:-}" ]; then
    echo "Kept: $work"
  else
    chmod -R u+rwX "$work" 2>/dev/null || true
    rm -rf "$work"
  fi
}
trap cleanup EXIT INT TERM

# The app target's settings: Swift 6, MainActor by default, approachable concurrency, macOS 27.
xcrun swiftc -O -warnings-as-errors \
  -swift-version 6 \
  -default-isolation=MainActor \
  -enable-upcoming-feature InferIsolatedConformances \
  -enable-upcoming-feature MemberImportVisibility \
  -enable-upcoming-feature NonisolatedNonsendingByDefault \
  -target "$(uname -m)-apple-macos27.0" \
  -module-name Essentials \
  "$root"/Essentials/Compress/*.swift \
  "$root"/scripts/compress/*.swift \
  -o "$work/harness"

"$work/harness" "$work" "$@"
