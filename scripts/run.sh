#!/usr/bin/env bash
# Starts the browser that was built. The profile is kept in ~/.config/mavi-browser-pc.
#
#   scripts/run.sh [release|fast] [browser options]
source "$(dirname "${BASH_SOURCE[0]}")/help.sh"
case "${1:-}" in
  "" | -* | *://*) ;;
  *) export MAVI_PROFILE="$1"; shift ;;
esac
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
[[ -x "$OUT_DIR/chrome" ]] || die "Nothing built yet for profile '$PROFILE', run scripts/build.sh first."
exec "$OUT_DIR/chrome" "$@"
