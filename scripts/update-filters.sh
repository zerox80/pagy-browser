#!/usr/bin/env bash
# Gets the current filter list from the pagy-blocker repository.
# It becomes part of the browser with the next scripts/build.sh.
#
#   scripts/update-filters.sh
source "$(dirname "${BASH_SOURCE[0]}")/help.sh"
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
need curl python3

url="${MAVI_FILTER_URL:-https://raw.githubusercontent.com/zerox80/pagy-blocker/HEAD/filter_lists/filter_optimized.txt}"
target="$ROOT_DIR/filter_lists/pagy_filters.txt"
download="$(mktemp)"
tmp="$(mktemp)"
trap 'rm -f "${download:?}" "${tmp:?}"' EXIT

log "Downloading $url"
curl -fsSL --retry 3 -o "$download" "$url" || die "Download failed, keeping the old list."
# The comments of the original are in German, only the rules are needed here.
{
  echo "! Ads and trackers, from https://github.com/zerox80/pagy-blocker"
  echo "! Do not edit, scripts/update-filters.sh replaces this file."
  grep '^! Version:' "$download" || true
  echo "!"
  grep -vE '^[[:space:]]*(!|$)' "$download" || true
} > "$tmp"
compile_filters "$tmp" || die "The new list is not usable, keeping the old one."

if cmp -s "$tmp" "$target"; then
  log "Already up to date"
else
  diff <(sort "$target") <(sort "$tmp") | grep '^[<>]' || true
  cat "$tmp" > "$target"
  log "List updated"
fi
