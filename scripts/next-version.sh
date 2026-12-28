#!/bin/bash
# Prints the version the commit that's checked out would be released as, or nothing when it has
# been released already.
#
#   scripts/next-version.sh <MARKETING_VERSION>
#
# It's MARKETING_VERSION and one more than its highest release on origin: with 1.5, the first is
# 1.5.0, then 1.5.1. The tags on origin are the record of what was released.
set -euo pipefail

marketing=${1:-}
[[ $marketing =~ ^[0-9]+\.[0-9]+$ ]] || { echo "usage: $0 <MARKETING_VERSION, like 1.5>" >&2; exit 64; }

root=$(cd "$(dirname "$0")/.." && pwd)
head=$(git -C "$root" rev-parse HEAD)
tags=$(git -C "$root" ls-remote --tags origin 'refs/tags/v*')

# An annotated tag has a second line, `refs/tags/v1.5.0^{}`, with the commit it points at.
if grep -q "^$head" <<< "$tags"; then exit 0; fi

last=$(sed -nE "s|^.*refs/tags/v${marketing/./\\.}\.([0-9]+)(\^\{\})?$|\1|p" <<< "$tags" | sort -n | tail -1)
echo "$marketing.$((${last:--1} + 1))"
