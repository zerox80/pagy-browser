#!/usr/bin/env bash
# Puts our code, the filter lists and the patches into the Chromium checkout.
#
#   scripts/apply-patches.sh            apply, replaces an older set
#   scripts/apply-patches.sh --revert   restore the original Chromium files
source "$(dirname "${BASH_SOURCE[0]}")/help.sh"
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
need git python3

revert() {
  [[ -f "$APPLIED_PATCH" ]] || return 0
  local files component
  mapfile -t files < <(
    sed -n 's|^--- a/||p' "$APPLIED_PATCH"
    cd "$SRC_DIR" && find "${COMPONENT_PATHS[@]}" -type f 2>/dev/null
  )
  save_timestamps "${files[@]}"
  git -C "$SRC_DIR" apply -R --whitespace=nowarn "$APPLIED_PATCH" ||
    die "Could not take the old patches out, some of the patched files were edited.
       Save your changes, then reset the files with git checkout in $SRC_DIR
       and delete $APPLIED_PATCH."
  for component in "${COMPONENT_PATHS[@]}"; do
    rm -rf "${SRC_DIR:?}/${component:?}"
  done
  # Was called like this before the browser got its new name.
  rm -rf "${SRC_DIR:?}/components/pagy_extensions"
  rm -f "${APPLIED_PATCH:?}"
}

case "${1:-}" in
  --revert)
    if [[ -f "$APPLIED_PATCH" ]]; then
      log "Removing patches"
      revert
    fi
    exit 0
    ;;
  "") ;;
  *) die "Unknown option: $1" ;;
esac

need_source
mapfile -t patches < <(list_patches)
[[ ${#patches[@]} -gt 0 ]] || die "patches/series is empty."

log "Checking the filter lists"
compile_filters

revert

log "Applying ${#patches[@]} patches"
result=0
cat "${patches[@]}" | apply_patch_stream "$SRC_DIR" || result=$?
case $result in
  0) ;;
  2) warn "Chromium changed close to some of the patches. They still fit, but
         run scripts/check-patches.sh to see which ones should be looked at." ;;
  *) die "The patches do not fit this Chromium version, it is unpatched now.
       scripts/check-patches.sh shows which ones have to be updated." ;;
esac

# Remember what really was changed, --revert has to work after an update of
# patches/ and for patches that did not fit perfectly.
mapfile -t files < <(sed -n 's|^--- a/||p' "${patches[@]}" | sort -u)
git -C "$SRC_DIR" diff --no-color --no-ext-diff -- "${files[@]}" > "$APPLIED_PATCH"

log "Copying our own code"
for component in "${COMPONENT_PATHS[@]}"; do
  mkdir -p "$SRC_DIR/$component"
  cp -R "$ROOT_DIR/src/$component/." "$SRC_DIR/$component/"
done
mkdir -p "$SRC_DIR/$COMPONENT_PATH/filters"
cp "$ROOT_DIR"/filter_lists/*.txt "$SRC_DIR/$COMPONENT_PATH/filters/"
restore_timestamps
log "Done"
