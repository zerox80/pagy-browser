#!/usr/bin/env bash
# Packs a finished build for other Linux machines: a .deb for Debian and Ubuntu,
# a .rpm for Fedora and openSUSE and a tar.xz that runs everywhere.
#
#   scripts/package.sh [release|fast]             all three
#   scripts/package.sh [release|fast] --only-tar  only the tar.xz, that is quicker
#
# --windows takes the installer from a build for Windows instead.
#
# --build=2 is for packing the same Chromium version again with other patches,
# otherwise the .deb and the .rpm do not count as an update. release.sh sets it.
source "$(dirname "${BASH_SOURCE[0]}")/help.sh"
only_tar=0 build=1
for arg in "$@"; do
  case "$arg" in
    --only-tar) only_tar=1 ;;
    --windows) export MAVI_WINDOWS=1 ;;
    --build=*) build="${arg#*=}" ;;
    -*) echo "Unknown option $arg, see --help" >&2; exit 1 ;;
    *) export MAVI_PROFILE="$arg" ;;
  esac
done
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
need tar xz sha256sum
if [[ "$WINDOWS" -eq 1 ]]; then
  [[ -f "$OUT_DIR/mini_installer.exe" ]] || die "Nothing built yet for Windows, run scripts/build.sh --windows first."
  setup="$WORK_DIR/mavi-browser-pc-$(cat "$OUT_DIR/.mavi-version")-windows-x64-setup.exe"
  cp "$OUT_DIR/mini_installer.exe" "$setup"
  (cd "$WORK_DIR" && sha256sum "$(basename "$setup")" > "$setup.sha256")
  log "Done: $setup, $(du -h "$setup" | cut -f1)"
  exit 0
fi
[[ $only_tar -eq 1 ]] || need python3 readelf
[[ "$build" =~ ^[1-9][0-9]*$ ]] || die "'$build' is not a number for --build."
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
name="mavi-browser-pc-$version-linux-$(uname -m)"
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
# For the updater that the launcher starts in the background.
cp "$ROOT_DIR/scripts/mavi-browser-update.sh" "$tmp/$name/mavi-browser-update"
cp "$ROOT_DIR/scripts/update-key.pub" "$tmp/$name/mavi-update.pub"
chmod 755 "$tmp/$name/mavi-browser-update"
tag="v$version"
[[ "$build" -eq 1 ]] || tag+="-$build"
printf 'TAG=%s\nVERSION=%s\nBUILD=%s\n' "$tag" "$version" "$build" > "$tmp/$name/mavi-version"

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
[[ $only_tar -eq 0 ]] || exit 0

log "Packing the .deb and the .rpm"
root="$tmp/root"
mkdir -p "$root/opt" "$root/usr/bin" "$root/usr/share/applications"
mv "$tmp/$name" "$root/opt/mavi-browser-pc"
launcher_script /opt/mavi-browser-pc > "$root/usr/bin/mavi-browser-pc"
desktop_entry /usr/bin/mavi-browser-pc > "$root/usr/share/applications/mavi-browser-pc.desktop"
install_icons "$root/usr/share"
chmod -R u=rwX,go=rX "$root"
chmod 755 "$root/usr/bin/mavi-browser-pc"
# The sandbox needs this where the system does not allow user namespaces.
chmod 4755 "$root/opt/mavi-browser-pc/chrome-sandbox"
python3 "$ROOT_DIR/scripts/linux_packages.py" "$root" \
  --version "$version" --build "$build" --output "$tmp" > "$tmp/packages"
while read -r package; do
  mv "$package" "$WORK_DIR/"
  log "Done: $WORK_DIR/$(basename "$package"), $(du -h "$WORK_DIR/$(basename "$package")" | cut -f1)"
done < "$tmp/packages"
