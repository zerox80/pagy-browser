#!/usr/bin/env bash
# Checks the ad blocker in the finished browser with a local test page.
#
#   scripts/check-adblock.sh [release|fast]
source "$(dirname "${BASH_SOURCE[0]}")/help.sh"
[[ $# -lt 1 ]] || export PAGY_PROFILE="$1"
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
need python3
browser="${PAGY_BROWSER:-$OUT_DIR/chrome}"
[[ -x "$browser" ]] || die "$browser does not exist, run scripts/build.sh first."
exec python3 "$ROOT_DIR/scripts/check_adblock.py" "$browser"
