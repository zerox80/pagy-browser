#!/usr/bin/env bash
# Tests whether the patches fit a Chromium version without downloading all of
# it. Only gets the few files that are patched, from the GitHub mirror.
#
#   scripts/check-patches.sh                 newest stable version
#   scripts/check-patches.sh beta            newest version of a channel
#   scripts/check-patches.sh 159.0.8154.112  exactly this version
source "$(dirname "${BASH_SOURCE[0]}")/help.sh"
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
need git curl python3

version="${1:-$CHANNEL}"
if [[ ! "$version" =~ ^[0-9]+(\.[0-9]+){3}$ ]]; then
  version="$("$ROOT_DIR/scripts/latest-version.sh" "$version")"
fi

tmp="$(mktemp -d)"
trap 'rm -rf "${tmp:?}"' EXIT
mapfile -t patches < <(list_patches)
git init -q "$tmp"

mapfile -t files < <(sed -n 's|^--- a/||p' "${patches[@]}" | sort -u)
log "Chromium $version: checking ${#patches[@]} patches, ${#files[@]} files"

# A file that is gone upstream is not fatal here, its patch fails below.
base="https://raw.githubusercontent.com/chromium/chromium/$version"
curl -fsS --retry 3 -o "$tmp/chrome/VERSION" --create-dirs "$base/chrome/VERSION" ||
  die "Version $version is not on the GitHub mirror."
printf '%s\0' "${files[@]}" |
  xargs -0 -P 8 -I{} sh -c \
    'curl -fsS --retry 3 --create-dirs -o "$1/$3" "$2/$3" || echo "  not found: $3" >&2' \
    _ "$tmp" "$base" {}

failed=0
for patch in "${patches[@]}"; do
  result=0
  output="$(apply_patch_stream "$tmp" < "$patch" 2>&1)" || result=$?
  case $result in
    0) printf '  \033[32mok\033[0m    %s\n' "$(basename "$patch")" ;;
    2) printf '  \033[33mok\033[0m    %s (surrounding code changed)\n' "$(basename "$patch")" ;;
    *) printf '  \033[31mFAIL\033[0m  %s\n' "$(basename "$patch")"
       sed 's/^/          /' <<<"$output"
       failed=$((failed + 1)) ;;
  esac
done

[[ $failed -eq 0 ]] || die "$failed of ${#patches[@]} patches have to be updated for $version."
log "All patches fit Chromium $version"
