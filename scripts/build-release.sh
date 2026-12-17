#!/bin/bash
# Builds Essentials (Release) into a disk image, build/release/Essentials-<version>.dmg: the app, a
# link to Applications, and the background from design/dmg/.
#
#   scripts/build-release.sh <version> <build> [signing identity]
#
# The arguments can also come from VERSION, BUILD_NUMBER and SIGNING_IDENTITY.
#
# The app embeds the two Finder Quick Actions, SendAction.appex and CompressAction.appex, and
# Sparkle.framework, the updater. The extensions are sandboxed and the app isn't. Xcode builds and
# signs them all, with the entitlements it derives from each target's build settings, and adds
# get-task-allow to the app and both extensions. This script then signs those three again, inside
# out: the extensions, then the app, each with the hardened runtime and its own entitlements minus
# that one. Never --deep, which would sign the extensions with the app's entitlements and take
# their sandbox away, and sign Sparkle's helpers again. With an identity, that's the identity (an
# Apple Development certificate of team 5KDU5HYH35); without one, it's ad hoc, which the release
# workflow never publishes (docs/releasing.md § Signing).
#
# dmgbuild lays out the image's window; it's installed by hash into build/dmgbuild, with
# Python 3.10 or later.
set -euo pipefail

version=${1:-${VERSION:-}}
build=${2:-${BUILD_NUMBER:-}}
identity=${3:-${SIGNING_IDENTITY:-}}
[[ -n $version && -n $build ]] || { echo "usage: $0 <version> <build> [signing identity]" >&2; exit 64; }

root=$(cd "$(dirname "$0")/.." && pwd)
derived=$root/build/release-DerivedData.noindex # .noindex keeps Spotlight from listing it
out=$root/build/release
app=$derived/Build/Products/Release/Essentials.app
extensions=("$app/Contents/PlugIns/SendAction.appex" "$app/Contents/PlugIns/CompressAction.appex")
framework=$app/Contents/Frameworks/Sparkle.framework
dmg=$out/Essentials-$version.dmg
log=$out/build.log
venv=$root/build/dmgbuild
requirements=$root/scripts/dmgbuild-requirements.txt

if [[ -n $identity ]]; then
  signing=(CODE_SIGN_STYLE=Manual "CODE_SIGN_IDENTITY=$identity" DEVELOPMENT_TEAM=5KDU5HYH35)
else
  signing=(CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM=)
fi

# Start clean, so every file compiles and every warning shows up.
rm -rf "$derived" "$out"
mkdir -p "$out"

# The version goes to all three targets, so the Quick Actions always carry the app's.
xcodebuild -quiet -project "$root/Essentials.xcodeproj" -scheme Essentials -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath "$derived" \
  "${signing[@]}" PROVISIONING_PROFILE_SPECIFIER= \
  "MARKETING_VERSION=$version" "CURRENT_PROJECT_VERSION=$build" \
  build 2>&1 | tee "$log"

# A warning in a file under the repo is ours, and a release doesn't ship with one.
if grep -F ': warning: ' "$log" | grep -F "$root/"; then
  echo "error: the build has warnings in our code (above)" >&2
  exit 1
fi

# The two extensions and Sparkle's framework are the only code nested in the app. Anything else
# would keep the signature Xcode gave it, get-task-allow included, so it has to be signed here first.
nested=$(cd "$app/Contents" && find . -mindepth 1 \( -name '*.appex' -o -name '*.app' -o -name '*.xpc' \
  -o -name '*.framework' -o -name '*.dylib' \) -prune -print | LC_ALL=C sort)
if [[ $nested != $'./Frameworks/Sparkle.framework\n./PlugIns/CompressAction.appex\n./PlugIns/SendAction.appex' ]]; then
  printf 'error: build-release.sh expects only Frameworks/Sparkle.framework, PlugIns/CompressAction.appex and PlugIns/SendAction.appex inside the app, and found:\n%s\n' \
    "$nested" >&2
  exit 1
fi

# Each part keeps the entitlements Xcode signed it with, which Xcode derives from the target's
# build settings (ENABLE_APP_SANDBOX and the like), except get-task-allow. Xcode adds that to every
# build it signs with a development identity or ad hoc, Release included, and it would let any
# process of the user's attach a debugger to Essentials and act with its Accessibility grant.
# CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO would drop the other derived entitlements too.
entitlements() { # <bundle> <file to write them to, left out if there are none>
  codesign -d --entitlements "$2" --xml "$1" 2> /dev/null
  [[ -s $2 ]] || { rm -f "$2"; return 0; }
  /usr/libexec/PlistBuddy -c 'Delete :com.apple.security.get-task-allow' "$2" > /dev/null 2>&1 || true
  [[ $(plutil -convert json -o - "$2") != '{}' ]] || rm "$2"
}
for extension in "${extensions[@]}"; do
  name=$(basename "$extension" .appex)
  entitlements "$extension" "$out/$name.entitlements"
  # Finder doesn't load an app extension that isn't sandboxed.
  [[ $(/usr/libexec/PlistBuddy -c 'Print :com.apple.security.app-sandbox' "$out/$name.entitlements" \
    2> /dev/null) == true ]] || { echo "error: $name.appex isn't sandboxed" >&2; exit 1; }
done
entitlements "$app" "$out/Essentials.entitlements"

# Inside out: the extensions, then the app, whose seal covers their new signatures. Sparkle stays
# as Xcode left it: the framework signed with the same identity, which the hardened runtime's check
# that a library comes from the app's team needs, and the helpers inside it (Autoupdate,
# Updater.app, the XPC services) with Sparkle's own signatures. None of it has get-task-allow,
# which the check below makes sure of.
# --timestamp=none, like Xcode's own signing with a development certificate: no trip to Apple.
sign() { # <bundle> <entitlements file, if there is one>
  local options=(--force --sign "${identity:--}" --options runtime --timestamp=none)
  local requirement
  [[ -f ${2:-} ]] && options+=(--entitlements "$2")
  requirement=$(codesign -d -r- "$1" 2> /dev/null)
  codesign "${options[@]}" "$1"
  # The Accessibility grant follows the app's designated requirement, and an extension's sandbox
  # container follows its own, so every user would lose them if this changed one. An ad hoc one is
  # the cdhash, which changes with any signature.
  if [[ -n $identity && $(codesign -d -r- "$1" 2> /dev/null) != "$requirement" ]]; then
    echo "error: signing ${1##*/} again changed its designated requirement" >&2
    exit 1
  fi
}
for extension in "${extensions[@]}"; do
  sign "$extension" "$out/$(basename "$extension" .appex).entitlements"
done
sign "$app" "$out/Essentials.entitlements"
rm -f "$out"/*.entitlements

codesign --verify --strict --deep "$app"

# Every part has the hardened runtime, and they all come from one team: the app's runtime loads
# only libraries signed by its own.
team() { codesign -dv "$1" 2>&1 | sed -n 's/^TeamIdentifier=//p'; }
for code in "$app" "${extensions[@]}" "$framework"; do
  flags=$(codesign -dv "$code" 2>&1 | sed -nE 's/^CodeDirectory .*flags=0x[0-9a-f]+\(([^)]*)\).*/\1/p')
  [[ ,$flags, == *,runtime,* ]] || { echo "error: ${code##*/} doesn't have the hardened runtime" >&2; exit 1; }
  [[ $(team "$code") == "$(team "$app")" ]] \
    || { echo "error: ${code##*/} isn't signed by the same team as the app" >&2; exit 1; }
done

# What each piece of code in the app is signed with, and none may keep get-task-allow. Not the
# certificate's name: it holds an email address, and the workflow's logs are public.
while IFS= read -r -d '' code; do
  [[ $(file -b --mime-type "$code") == application/x-mach-binary* ]] || continue
  details=$(codesign -dv "$code" 2>&1)
  flags=$(sed -nE 's/^CodeDirectory .*flags=0x[0-9a-f]+\(([^)]*)\).*/\1/p' <<< "$details")
  echo "${code#"$app/"}"
  echo "  $(grep -E '^Identifier=' <<< "$details"), $(grep -E '^TeamIdentifier=' <<< "$details"), flags: $flags"
  granted=$(codesign -d --entitlements - --xml "$code" 2> /dev/null || true)
  if grep -qF '<key>com.apple.security.get-task-allow</key>' <<< "$granted"; then
    echo "error: ${code#"$app/"} still has get-task-allow" >&2
    exit 1
  fi
  if [[ $(plutil -convert json -o - - <<< "$granted" 2> /dev/null || echo '{}') == '{}' ]]; then
    echo "  entitlements: none"
  else
    echo "  entitlements:"
    plutil -p - <<< "$granted" | sed 's/^/    /'
  fi
done < <(find "$app" -type f -print0 | sort -z)

# The venv outlives the clean above, and is rebuilt when the pinned requirements change.
if ! cmp -s "$requirements" "$venv/requirements.txt"; then
  python3 -c 'import sys; sys.exit(sys.version_info < (3, 10))' \
    || { echo "error: dmgbuild needs Python 3.10 or later, and python3 is $(python3 --version)" >&2; exit 1; }
  rm -rf "$venv"
  python3 -m venv "$venv"
  "$venv/bin/pip" install --quiet --disable-pip-version-check --require-hashes -r "$requirements"
  cp "$requirements" "$venv/requirements.txt"
fi
"$venv/bin/dmgbuild" -s "$root/scripts/dmg-settings.py" \
  -D "app=$app" -D "background=$root/design/dmg/background.png" Essentials "$dmg"

echo "$dmg"
shasum -a 256 "$dmg" | cut -d ' ' -f 1
