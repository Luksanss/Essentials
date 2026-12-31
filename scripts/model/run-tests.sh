#!/bin/sh
# Builds the app's model with the app's Swift settings into a test harness and runs its scenarios:
# the real model, presentation and settings code on the Debug stand-ins for Úschovna, the
# Compressor, BetterTab's engine and the old apps. Nothing is sent, nothing is encoded, and nothing
# outside a temporary folder is touched: the stand-ins' "compressed" files, the settings and Recent
# all live there, and the clipboard, the browser and Finder are only written down.
#
#   scripts/model/run-tests.sh                    all scenarios
#   scripts/model/run-tests.sh "a chain"          only the named ones
set -eu

root="$(cd "$(dirname "$0")/../.." && pwd)"
work="$root/build/model-tests"
rm -rf "$work"
mkdir -p "$work"

# The app target's settings: Swift 6, MainActor by default, approachable concurrency. DEBUG brings
# in the stand-ins (Essentials/Debug). Left out: the real tools, the views and the windows, which
# the model never sees. The real environment (MacEnvironment) is in, for one scenario that writes
# to a pasteboard of its own.
xcrun swiftc -O -warnings-as-errors \
  -swift-version 6 \
  -default-isolation=MainActor \
  -enable-upcoming-feature InferIsolatedConformances \
  -enable-upcoming-feature MemberImportVisibility \
  -enable-upcoming-feature NonisolatedNonsendingByDefault \
  -D DEBUG \
  -module-name Essentials \
  "$root"/Essentials/Model/*.swift \
  "$root"/Essentials/Model/Presentation/*.swift \
  "$root/Essentials/Compress/CompressTypes.swift" \
  "$root/Essentials/Compress/Conversion.swift" \
  "$root/Essentials/Windows/WindowsEngine.swift" \
  "$root/Essentials/Send/UploadService.swift" \
  "$root/Essentials/Send/Limits.swift" \
  "$root/Essentials/Send/FileMeasure.swift" \
  "$root/Essentials/Send/Zipper.swift" \
  "$root/Essentials/App/SettingsStore.swift" \
  "$root/Essentials/App/Migration.swift" \
  "$root/Essentials/App/FinderLink.swift" \
  "$root/Essentials/App/MacEnvironment.swift" \
  "$root/Essentials/App/LaunchAtLogin.swift" \
  "$root/Essentials/Debug/SimulatedUploadService.swift" \
  "$root/Essentials/Debug/SimulatedCompressService.swift" \
  "$root/Essentials/Debug/SimulatedWindowsEngine.swift" \
  "$root/Essentials/Debug/SimulatedOldApps.swift" \
  "$root/Essentials/Debug/RecordingEnvironment.swift" \
  "$root"/scripts/model/*.swift \
  -o "$work/harness"

# English formats, whatever the Mac is set to: the scenarios compare with the design's strings
# ("2.4 GB", "Oct 18").
"$work/harness" "$@" -AppleLocale en_US -AppleLanguages "(en)"
