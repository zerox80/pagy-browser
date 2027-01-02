#!/bin/sh
# Checks GitHub for a newer Linux release and stages it next to the installed
# browser. The launcher swaps it in on the next start.
#
# When an update is ready, the desktop gets a notification (notify-send).
#
# MAVI_NO_UPDATE=1 in the environment turns the check off.
# MAVI_UPDATE_BASE overrides the release download URL, MAVI_UPDATE_DEBUG=1
# prints why an update stopped.

set -u

debug() { [ -z "${MAVI_UPDATE_DEBUG:-}" ] || printf 'update: %s\n' "$*" >&2; }
stop() { debug "$*"; exit 0; }

# Tells the user that an update is waiting, if the desktop shows notifications.
notify() {  # <tag>
  command -v notify-send >/dev/null 2>&1 || return 0
  case "${LC_ALL:-${LC_MESSAGES:-${LANG:-}}}" in
    de*) notice_title="mavi-browser ${1#v} ist geladen"
         notice_text="Das Update wird beim nächsten Start des Browsers verwendet." ;;
    *) notice_title="mavi-browser ${1#v} is downloaded"
       notice_text="The update is used the next time the browser starts." ;;
  esac
  notify-send --app-name=mavi-browser --icon=mavi-browser-pc \
    --hint=int:transient:0 "$notice_title" "$notice_text" >/dev/null 2>&1 || true
}

app=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd) || exit 0
parent=$(dirname -- "$app")
[ -w "$parent" ] || stop "$parent is not writable"
[ -x "$app/chrome" ] || stop "no chrome in $app"
[ -f "$app/mavi-update.pub" ] || stop "missing mavi-update.pub"
[ -f "$app/mavi-version" ] || stop "missing mavi-version"

field_file() { sed -n "s/^$1=//p" "$2" | head -n 1; }
local_tag=$(field_file TAG "$app/mavi-version")
local_version=$(field_file VERSION "$app/mavi-version")
[ -n "$local_version" ] || stop "mavi-version has no version"
[ -n "$local_tag" ] || local_tag="$local_version"

case "$(uname -m)" in
  x86_64|amd64) arch=x86_64 ;;
  aarch64|arm64) arch=arm64 ;;
  *) stop "unsupported architecture $(uname -m)" ;;
esac

base="${MAVI_UPDATE_BASE:-https://github.com/zerox80/mavi-browser-pc/releases/latest/download}"
manifest_name="mavi-browser-pc-linux-$arch.json"
cache="${XDG_CACHE_HOME:-$HOME/.cache}/mavi-browser-pc"
state_dir="${XDG_CONFIG_HOME:-$HOME/.config}/mavi-browser-pc"
pending_update="$state_dir/update-available"
mkdir -p "$cache" || stop "could not create $cache"

lock="$cache/update.lock"
lf=
if command -v flock >/dev/null 2>&1; then
  exec 9>"$lock" || stop "could not open $lock"
  flock -n 9 || stop "another update check is running"
else
  mkdir "$lock" 2>/dev/null || stop "another update check is running"
  lf=1
fi

tmp=$(mktemp -d "$cache/download.XXXXXX") || exit 0
pending_tmp=
cleanup() {
  rm -rf "$tmp"
  [ -z "$pending_tmp" ] || rm -f "$pending_tmp"
  [ -z "$lf" ] || rmdir "$lock" 2>/dev/null
}
trap cleanup EXIT
trap 'exit 0' HUP INT TERM

fetch() {  # <url> <file>
  if command -v curl >/dev/null 2>&1; then
    curl -fsSL --retry 3 --connect-timeout 15 -o "$2" "$1"
  elif command -v wget >/dev/null 2>&1; then
    wget -q -T 15 -O "$2" "$1"
  else
    return 1
  fi
}

fetch "$base/$manifest_name" "$tmp/manifest" || stop "could not download $manifest_name"
fetch "$base/$manifest_name.sig" "$tmp/manifest.sig" || stop "could not download $manifest_name.sig"

command -v openssl >/dev/null 2>&1 || stop "openssl is missing"
openssl dgst -sha256 -verify "$app/mavi-update.pub" \
  -signature "$tmp/manifest.sig" "$tmp/manifest" >/dev/null 2>&1 ||
  stop "manifest signature does not match"

field() { field_file "$1" "$tmp/manifest"; }
tag=$(field TAG)
version=$(field VERSION)
build=$(field BUILD)
archive=$(field ARCHIVE)
sha=$(field SHA)
[ -n "$tag" ] && [ -n "$version" ] && [ -n "$build" ] &&
  [ -n "$archive" ] && [ -n "$sha" ] || stop "incomplete manifest"
case "$tag" in v[0-9]*) ;; *) stop "bad tag $tag" ;; esac
case "$version" in ''|*[!0-9.]*) stop "bad version $version" ;; esac
case "$build" in ''|*[!0-9]*) stop "bad build $build" ;; esac
case "$archive" in ''|*/*|.*) stop "bad archive name $archive" ;; esac
case "$sha" in ''|*[!0-9a-fA-F]*) stop "bad checksum" ;; esac
[ "${#sha}" -eq 64 ] || stop "bad checksum length"

if [ "$tag" = "$local_tag" ] || {
  [ "$version" = "$local_version" ] && [ "$build" = "$(field_file BUILD "$app/mavi-version" || echo 1)" ]
}; then
  stop "already up to date ($local_tag)"
fi

version_cmp() {  # <dotted a> <dotted b>, prints -1, 0 or 1
  awk -v a="$1" -v b="$2" 'BEGIN {
    na = split(a, x, "."); nb = split(b, y, ".");
    n = (na > nb ? na : nb);
    for (i = 1; i <= n; i++) {
      xi = (i <= na ? x[i] + 0 : 0); yi = (i <= nb ? y[i] + 0 : 0);
      if (xi < yi) { print -1; exit }
      if (xi > yi) { print 1; exit }
    }
    print 0;
  }'
}
build_of_tag() {
  case "$1" in
    *-[0-9]*) printf '%s\n' "${1##*-}" ;;
    *) printf '1\n' ;;
  esac
}
cmp=$(version_cmp "$local_version" "$version")
[ "$cmp" != 1 ] || stop "local version is newer"
if [ "$cmp" = 0 ]; then
  local_build=$(field_file BUILD "$app/mavi-version")
  [ -n "$local_build" ] || local_build=$(build_of_tag "$local_tag")
  [ "$build" -gt "$local_build" ] || stop "remote build is not newer"
fi

fetch "$base/$archive" "$tmp/$archive" || stop "could not download $archive"
command -v sha256sum >/dev/null 2>&1 || stop "sha256sum is missing"
printf '%s  %s\n' "$sha" "$tmp/$archive" | sha256sum -c - >/dev/null 2>&1 ||
  stop "checksum does not match"

staging="${app}.update.new.$$"
rm -rf "$staging"
mkdir -p "$staging" || stop "could not create $staging"
if ! tar -xJf "$tmp/$archive" -C "$staging" --strip-components=1 2>/dev/null; then
  rm -rf "$staging"
  stop "could not unpack $archive"
fi
if [ ! -x "$staging/chrome" ] || [ ! -f "$staging/mavi-version" ]; then
  rm -rf "$staging"
  stop "update is incomplete"
fi
printf 'TAG=%s\nVERSION=%s\nBUILD=%s\n' "$tag" "$version" "$build" > "$staging/mavi-version"
rm -rf "${app}.update"
mv "$staging" "${app}.update" || { rm -rf "$staging"; exit 0; }

# Publish the tag only after the staged update is complete. The temporary file
# is in the same directory, so mv replaces the marker atomically.
if mkdir -p "$state_dir" 2>/dev/null; then
  pending_tmp=$(mktemp "$state_dir/.update-available.XXXXXX") || pending_tmp=
  if [ -n "$pending_tmp" ] &&
    printf '%s\n' "$tag" > "$pending_tmp" &&
    mv -f "$pending_tmp" "$pending_update"; then
    pending_tmp=
  else
    debug "could not write $pending_update"
  fi
else
  debug "could not create $state_dir"
fi

debug "staged $tag"
notify "$tag"
