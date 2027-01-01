#!/usr/bin/env bash
# Installs the newest package from scripts/package.sh for the current user,
# with a menu entry and the command pagy-browser. Needs no root.
# build.sh and all.sh do the same after compiling if they get --install.
#
#   scripts/install.sh
source "$(dirname "${BASH_SOURCE[0]}")/help.sh"
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
need tar xz sha256sum

app_dir="$HOME/.local/opt/pagy-browser"
launcher="$HOME/.local/bin/pagy-browser"
data_dir="${XDG_DATA_HOME:-$HOME/.local/share}"

archive="$(ls -t "$WORK_DIR"/pagy-browser-*-linux-"$(uname -m)".tar.xz 2>/dev/null | head -n 1)" || true
[[ -n "$archive" ]] || die "No package found, run scripts/package.sh first."
(cd "$WORK_DIR" && sha256sum --quiet -c "$(basename "$archive").sha256") ||
  die "The package is damaged, run scripts/package.sh again."

is_running() { pgrep -f "^$app_dir/chrome" >/dev/null; }
if is_running; then
  [[ -t 0 ]] || die "Pagy Browser is running, please close it and run scripts/install.sh again."
  log "Pagy Browser is running, please close it. Waiting for that ..."
  while is_running; do sleep 1; done
fi

log "Installing $(basename "$archive" .tar.xz)"
mkdir -p "$(dirname "$app_dir")" "$(dirname "$launcher")" "$data_dir/applications"
# Unpack next to the old version, so a failure does not break it.
new_dir="$(mktemp -d "$app_dir.XXXXXX")"
trap 'rm -rf "${new_dir:?}"' EXIT
tar -xJf "$archive" -C "$new_dir" --strip-components=1
chmod 755 "$new_dir"
rm -rf "${app_dir:?}"
mv "$new_dir" "$app_dir"

cat > "$launcher" <<'LAUNCHER'
#!/bin/sh
# Same name as the menu entry, so the window gets the right icon.
export CHROME_DESKTOP=pagy-browser.desktop
export CHROME_WRAPPER="$0"
exec "$HOME/.local/opt/pagy-browser/chrome" "$@"
LAUNCHER
chmod 755 "$launcher"

for size in 24 48 64 128 256; do
  install -Dm644 "$SRC_DIR/chrome/app/theme/chromium/product_logo_$size.png" \
    "$data_dir/icons/hicolor/${size}x$size/apps/pagy-browser.png"
done

cat > "$data_dir/applications/pagy-browser.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=Pagy Browser
GenericName=Web Browser
Exec=$launcher %U
Icon=pagy-browser
Terminal=false
StartupNotify=true
StartupWMClass=pagy-browser
Categories=Network;WebBrowser;
MimeType=text/html;application/xhtml+xml;x-scheme-handler/http;x-scheme-handler/https;
Actions=new-window;private;

[Desktop Action new-window]
Name=New Window
Exec=$launcher --new-window

[Desktop Action private]
Name=New Incognito Window
Exec=$launcher --incognito
DESKTOP
! command -v update-desktop-database >/dev/null || update-desktop-database -q "$data_dir/applications" || true

log "Done. Pagy Browser is in the menu now."
case ":$PATH:" in
  *":$HOME/.local/bin:"*) ;;
  *) warn "~/.local/bin is not in your PATH, the command pagy-browser needs that." ;;
esac
