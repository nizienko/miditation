#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
swift test
bash scripts/package.sh
open -R dist/Miditation.app
