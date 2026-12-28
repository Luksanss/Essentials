#!/bin/sh
# Builds the parts of BetterTab's engine that need no Accessibility grant, the tap's state machine,
# ⌘§'s hot key, the ⌘§ switcher's model and the self-test's options and plan, with the app's Swift
# settings into a test harness and runs it. It presses no keys and opens no windows; it registers
# ⌘§ as a hot key for under a second.
#
#   scripts/windows/run-tests.sh
set -eu

root="$(cd "$(dirname "$0")/../.." && pwd)"
work="$root/build/windows-tests"
rm -rf "$work"
mkdir -p "$work"

# The app target's settings: Swift 6, MainActor by default, approachable concurrency. DEBUG, since
# the self-test's logic is a Debug-only part of the app.
xcrun swiftc -warnings-as-errors \
  -swift-version 6 \
  -default-isolation=MainActor \
  -enable-upcoming-feature InferIsolatedConformances \
  -enable-upcoming-feature MemberImportVisibility \
  -enable-upcoming-feature NonisolatedNonsendingByDefault \
  -D DEBUG \
  -framework AppKit -framework Carbon \
  -module-name Essentials \
  "$root/Essentials/Windows/Tap/TapMachine.swift" \
  "$root/Essentials/Windows/Tap/KeyTap.swift" \
  "$root/Essentials/Windows/Tap/KeyAboveTab.swift" \
  "$root/Essentials/Windows/Tap/WindowHotKey.swift" \
  "$root/Essentials/Windows/WindowSwitcher/WindowSwitcherModel.swift" \
  "$root/Essentials/Windows/Keys/KeyLabels.swift" \
  "$root/Essentials/Debug/Windows/SelfTestLogic.swift" \
  "$root/scripts/windows/main.swift" \
  -o "$work/harness"

"$work/harness"
