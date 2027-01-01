#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
work=.build/live-sync
mkdir -p "$work"
swiftc -O -module-cache-path "$PWD/$work/cache" -package-name Miditation \
  Sources/MusicEngine/*.swift scripts/LiveSync/*.swift -o "$work/audit"
"$work/audit" "$@"
for patch in "$@"; do
  name=$(basename "$patch" .json)
  python3 scripts/LiveSync/export.py "$work/$name - A.events" "$work/$name - B.events"
done
