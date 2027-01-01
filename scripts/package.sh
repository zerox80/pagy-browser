#!/usr/bin/env bash
# Packs a finished build into a tar.xz that runs on other Linux machines.
#
#   scripts/package.sh [release|fast]
source "$(dirname "${BASH_SOURCE[0]}")/help.sh"
if [[ $# -gt 0 ]]; then
  export PAGY_PROFILE="$1"
fi
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
need tar xz sha256sum
[[ -x "$OUT_DIR/chrome" ]] || die "Nothing built yet for profile '$PROFILE', run scripts/build.sh first."
use_depot_tools

tmp="$(mktemp -d "$WORK_DIR/package.XXXXXX")"
trap 'rm -rf "${tmp:?}"' EXIT

# Ask the browser itself, the source may already be newer than the build.
version="$("$OUT_DIR/chrome" --version --user-data-dir="$tmp/profile" 2>/dev/null |
  grep -oE '[0-9]+(\.[0-9]+){3}')" || die "The browser does not start, cannot pack it."
[[ "$version" == "$(source_version)" ]] ||
  die "The browser is version $version, but the source is already $(source_version).
       Run scripts/build.sh $PROFILE first."
name="pagy-browser-$version-linux-$(uname -m)"
mkdir "$tmp/$name"

# gn knows which files the browser needs at runtime, but also lists thousands
# that only tests and developers use.
(cd "$SRC_DIR" && gn desc "$OUT_DIR" //chrome:chrome runtime_deps) > "$tmp/files"
cd "$OUT_DIR"
grep -v '^\.\./' "$tmp/files" | sed 's|^\./||' | sort -u |
  grep -vE '^(gen|pyproto|angledata)/|^libVkICD_mock_icd\.so$' |
  tar -cf - -T - | tar -xf - -C "$tmp/$name"
cp chrome_sandbox "$tmp/$name/chrome-sandbox"
cp "$SRC_DIR/LICENSE" "$tmp/$name/LICENSE.chromium"
cp "$ROOT_DIR/LICENSE" "$tmp/$name/LICENSE"

# The list of internal function names is only useful for debugging.
if command -v strip >/dev/null 2>&1; then
  find "$tmp/$name" -type f \( -name 'chrome*' -o -name '*.so' -o -name '*.so.*' \) -print0 |
    while IFS= read -r -d '' file; do
      ! cmp -s -n 4 "$file" <(printf '\177ELF') || strip --strip-unneeded "$file"
    done
fi

archive="$WORK_DIR/$name.tar.xz"
log "Packing $archive"
tar -C "$tmp" -cf - "$name" | xz -T0 > "$archive"
(cd "$WORK_DIR" && sha256sum "$name.tar.xz" > "$name.tar.xz.sha256")
log "Done: $(du -h "$archive" | cut -f1)"
