# Shared settings for all scripts. Meant to be sourced, not executed.
# shellcheck shell=bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# Everything big (depot_tools, Chromium checkout, build output) lives here.
# Override with MAVI_WORK_DIR=/some/big/disk.
WORK_DIR="${MAVI_WORK_DIR:-$ROOT_DIR/build}"
DEPOT_TOOLS_DIR="$WORK_DIR/depot_tools"
CHROMIUM_DIR="$WORK_DIR/chromium"
SRC_DIR="$CHROMIUM_DIR/src"

# Which release channel "latest" means: stable, beta or dev.
CHANNEL="${MAVI_CHANNEL:-stable}"

# Build profile, matches a file in args/. The output goes to out/<profile>.
PROFILE="${MAVI_PROFILE:-release}"
OUT_DIR="$SRC_DIR/out/$PROFILE"
# 1 builds for Windows, that is the option --windows.
WINDOWS="${MAVI_WINDOWS:-0}"
[[ "$WINDOWS" -eq 0 ]] || OUT_DIR+="-windows"
# The zip with the files from Microsoft belongs in here, see windows-tools.ps1.
WINDOWS_DIR="$WORK_DIR/windows"

# Exactly what is currently applied to the checkout, needed to take it out again.
APPLIED_PATCH="$CHROMIUM_DIR/.mavi-applied.patch"
# Our files as they were before the last --revert, see restore_timestamps.
SAVED_DIR="$CHROMIUM_DIR/.mavi-saved"
# The browser was called Pagy Browser before. Without these files a finished
# build would start from zero.
for old in "$CHROMIUM_DIR"/.pagy-* "$SRC_DIR"/out/*/.pagy-version; do
  [[ ! -e "$old" ]] || mv "$old" "${old/\/.pagy-//.mavi-}"
done

# Answers that are remembered, --reset forgets them. A file contains "no", the one
# for GitHub can also contain the repository.
GITHUB_ANSWER="$WORK_DIR/github-repo"
INSTALL_ANSWER="$WORK_DIR/install-answer"

# Where our own sources end up inside the checkout.
COMPONENT_PATH="components/pagy_adblock"
COMPONENT_PATHS=("$COMPONENT_PATH" "components/mavi_extensions" "components/mavi_updater")

# The Chromium build tools have their own usage reporting. It is meant for
# Google employees only, but switch it off anyway.
export DEPOT_TOOLS_METRICS=0
export DEPOT_TOOLS_COLLECT_METRICS=0
export DEPOT_TOOLS_REPORT_BUILD=0
export DEPOT_TOOLS_BUILD_TELEMETRY=0
# depot_tools is updated by fetch-source.sh, not behind your back.
export DEPOT_TOOLS_UPDATE=0
export GCLIENT_SUPPRESS_GIT_VERSION_WARNING=1

# Only relevant if ccache is used, see want_ccache.
export CCACHE_DIR="${CCACHE_DIR:-$WORK_DIR/ccache}"
export CCACHE_BASEDIR="$SRC_DIR"
export CCACHE_MAXSIZE="${CCACHE_MAXSIZE:-30G}"
export CCACHE_SLOPPINESS=include_file_mtime,include_file_ctime,time_macros

[[ "$(uname -s)" == Linux ]] || { echo "These scripts only support Linux." >&2; exit 1; }

log()  { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33mwarning:\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31merror:\033[0m %s\n' "$*" >&2; exit 1; }

need() {
  local tool
  for tool in "$@"; do
    command -v "$tool" >/dev/null 2>&1 || die "'$tool' is missing, please install it first."
  done
}

save_answer() {
  mkdir -p "$WORK_DIR"
  echo "$2" > "$1"
}

said_no() { [[ -f "$1" && "$(cat "$1")" == no ]]; }

forget_answers() {
  rm -f "${GITHUB_ANSWER:?}" "${INSTALL_ANSWER:?}"
  log "All saved answers are forgotten"
}

# Keys pressed while compiling or packing are not an answer.
ignore_typed_keys() {
  [[ -t 0 ]] || return 0
  while read -r -t 0.1; do :; done
}

# The command mavi-browser-pc for the browser in folder $1.
launcher_script() {
  cat <<LAUNCHER
#!/bin/sh
# The browser was called Pagy Browser before, take over its profile. If it is
# still running, just open a window there.
config="\${XDG_CONFIG_HOME:-\$HOME/.config}" cache="\${XDG_CACHE_HOME:-\$HOME/.cache}"
if [ -d "\$config/pagy-browser" ] && [ ! -e "\$config/mavi-browser-pc/Local State" ]; then
  pid="\$(readlink "\$config/pagy-browser/SingletonLock")"
  if [ -n "\$pid" ] && kill -0 "\${pid##*-}" 2>/dev/null; then
    set -- --user-data-dir="\$config/pagy-browser" "\$@"
  else
    # Commands like --version leave a folder without a profile behind.
    rm -rf "\$config/mavi-browser-pc/Crash Reports"
    rmdir "\$config/mavi-browser-pc" 2>/dev/null
    [ -e "\$config/mavi-browser-pc" ] || mv "\$config/pagy-browser" "\$config/mavi-browser-pc"
    [ -e "\$cache/mavi-browser-pc" ] || mv "\$cache/pagy-browser" "\$cache/mavi-browser-pc" 2>/dev/null
  fi
fi
# Swap in an update that the background check already unpacked next to us.
app="$1"
if [ -w "\$(dirname "\$app")" ]; then
  if [ -x "\$app.update/chrome" ]; then
    rm -rf "\$app.old"
    if mv "\$app" "\$app.old"; then
      if mv "\$app.update" "\$app"; then
        rm -rf "\$app.old"
        rm -f "\$config/mavi-browser-pc/update-available"
      else
        mv "\$app.old" "\$app"
      fi
    fi
  fi
  # Look for a newer GitHub release at most once a day, while the browser starts.
  if [ -x "\$app/mavi-browser-update" ] && [ -z "\${MAVI_NO_UPDATE:-}" ]; then
    stamp="\${XDG_CONFIG_HOME:-\$HOME/.config}/mavi-browser-pc/update-check"
    now=\$(date +%s)
    last=\$(cat "\$stamp" 2>/dev/null || echo 0)
    case "\$last" in ''|*[!0-9]*) last=0 ;; esac
    if [ \$((now - last)) -ge 86400 ]; then
      mkdir -p "\$(dirname "\$stamp")" 2>/dev/null && echo "\$now" > "\$stamp" 2>/dev/null
      ("\$app/mavi-browser-update" >/dev/null 2>&1 &)
    fi
  fi
fi
# Same name as the menu entry, so the window gets the right icon.
export CHROME_DESKTOP=mavi-browser-pc.desktop
export CHROME_WRAPPER="\$0"
exec "\$app/chrome" "\$@"
LAUNCHER
}

# The menu entry, $1 is the command that starts the browser.
desktop_entry() {
  cat <<DESKTOP
[Desktop Entry]
Type=Application
Name=mavi-browser
GenericName=Web Browser
Exec=$1 %U
Icon=mavi-browser-pc
Terminal=false
StartupNotify=true
StartupWMClass=mavi-browser-pc
Categories=Network;WebBrowser;
MimeType=text/html;application/xhtml+xml;x-scheme-handler/http;x-scheme-handler/https;
Actions=new-window;private;

[Desktop Action new-window]
Name=New Window
Exec=$1 --new-window

[Desktop Action private]
Name=New Incognito Window
Exec=$1 --incognito
DESKTOP
}

# Puts the icons for the menu entry below the folder $1.
install_icons() {
  local size
  for size in 24 48 64 128 256; do
    install -Dm644 "$SRC_DIR/chrome/app/theme/chromium/product_logo_$size.png" \
      "$1/icons/hicolor/${size}x$size/apps/mavi-browser-pc.png"
  done
}

# Prints the patches in the order of patches/series, one path per line.
list_patches() {
  local name
  while read -r name; do
    [[ -z "$name" || "$name" == \#* ]] && continue
    [[ -f "$ROOT_DIR/patches/$name" ]] || die "patches/series lists $name, but the file is missing."
    echo "$ROOT_DIR/patches/$name"
  done < "$ROOT_DIR/patches/series"
}

# Applies patches from stdin to the git tree in $1, all of them or none.
# Chromium changes quickly. If only the lines around a change are different, one
# matching line on each side is enough. Changed lines always have to match.
# Returns 0 for a perfect fit, 2 if the surroundings differ, 1 for a conflict.
apply_patch_stream() {
  local tree="$1" input result=0
  input="$(mktemp)"
  cat > "$input"
  if git -C "$tree" apply --whitespace=nowarn "$input" 2>/dev/null; then
    result=0
  elif git -C "$tree" apply --whitespace=nowarn -C1 "$input"; then
    result=2
  else
    result=1
  fi
  rm -f "${input:?}"
  return "$result"
}

compile_filters() {
  python3 "$ROOT_DIR/src/$COMPONENT_PATH/tools/compile_filters.py" \
    --filters "${1:-$ROOT_DIR/filter_lists/pagy_filters.txt}" \
    --extra-filters "$ROOT_DIR/filter_lists/extra_filters.txt" \
    --decoys "$ROOT_DIR/src/$COMPONENT_PATH/decoys" \
    --google-hosts "$ROOT_DIR/filter_lists/google_hosts.txt" --verbose
}

# The build only compares timestamps. Taking the patches out and putting the same
# ones back in must not look like a change, otherwise headers that are used
# everywhere would cause an almost complete rebuild every time.
save_timestamps() {
  local file
  rm -rf "${CHROMIUM_DIR:?}/.mavi-saved"
  mkdir -p "$SAVED_DIR"
  for file in "$@"; do
    [[ ! -f "$SRC_DIR/$file" ]] || (cd "$SRC_DIR" && cp -p --parents "$file" "$SAVED_DIR")
  done
}

restore_timestamps() {
  local file
  [[ -d "$SAVED_DIR" ]] || return 0
  while IFS= read -r -d '' file; do
    if cmp -s "$SAVED_DIR/$file" "$SRC_DIR/$file"; then
      touch -r "$SAVED_DIR/$file" "$SRC_DIR/$file"
    fi
  done < <(cd "$SAVED_DIR" && find . -type f -print0)
}

# ccache is used if it is installed when a profile is built for the first time.
# After that the choice stays, changing it means compiling everything again.
# MAVI_CCACHE=1 or MAVI_CCACHE=0 overrides this.
# In the build container ccache is available, but a new profile stays with Siso
# and the ThinLTO cache unless MAVI_CCACHE=1 asks for it.
want_ccache() {
  case "${MAVI_CCACHE:-}" in
    1) need ccache; return 0 ;;
    0) return 1 ;;
  esac
  if [[ -f "$OUT_DIR/args.gn" ]]; then
    grep -q '^cc_wrapper = "ccache"' "$OUT_DIR/args.gn"
  elif [[ -n "${MAVI_IN_CONTAINER:-}" ]]; then
    return 1
  else
    command -v ccache >/dev/null 2>&1
  fi
}

# ---- RAM limit ------------------------------------------------------------
# The kernel makes sure that the build stays below this part of the RAM, the rest
# is for the system. Swap in zram is RAM too, so the build may not use that.
RAM_PERCENT="${MAVI_RAM_PERCENT:-70}"
[[ "$RAM_PERCENT" =~ ^[1-9][0-9]?$ ]] || die "MAVI_RAM_PERCENT has to be a number from 1 to 99."
CONTAINER_LIMITS=()

zram_swap() { grep -q '^/dev/zram' /proc/swaps 2>/dev/null; }

# Sets RAM_MB and MAVI_JOBS. More jobs than CPU threads would not be faster.
plan_jobs() {
  local cpus
  RAM_MB=$(( $(awk '/^MemTotal/ {print $2}' /proc/meminfo) * RAM_PERCENT / 100 / 1024 ))
  if [[ -z "${MAVI_JOBS:-}" ]]; then
    MAVI_JOBS=$(( RAM_MB / 1024 ))
    cpus=$(nproc)
    [[ $MAVI_JOBS -ge 1 ]] || MAVI_JOBS=1
    [[ $MAVI_JOBS -le $cpus ]] || MAVI_JOBS=$cpus
  fi
  export MAVI_JOBS
  log "Using $MAVI_JOBS parallel compile jobs and at most $RAM_MB MB of RAM ($RAM_PERCENT %)"
}

# For the next container_run.
limit_container() {
  if [[ "$(podman info --format '{{.Host.CgroupControllers}}' 2>/dev/null)" != *memory* ]]; then
    warn "Podman cannot limit the RAM on this machine. Lower MAVI_JOBS if it gets full."
    return 0
  fi
  CONTAINER_LIMITS=(--memory="${RAM_MB}m")
  ! zram_swap || CONTAINER_LIMITS+=(--memory-swap="${RAM_MB}m")
}

# The same without a container, systemd sets the limit there.
run_limited() {  # <command...>
  local scope=(systemd-run --user --scope --quiet -p "MemoryMax=${RAM_MB}M" -p OOMPolicy=continue)
  ! zram_swap || scope+=(-p MemorySwapMax=0)
  # shellcheck disable=SC2016  # this is for the shell inside
  if ! "${scope[@]}" bash -c \
    'grep -q "^[0-9]" "/sys/fs/cgroup$(sed -n "s/^0:://p" /proc/self/cgroup)/memory.max"' 2>/dev/null; then
    warn "systemd cannot limit the RAM on this machine. Lower MAVI_JOBS if it gets full."
    scope=()
  fi
  MAVI_LIMITED=1 "${scope[@]}" "$@"
}

# How many processes the kernel has stopped so far because the RAM was full.
oom_kills() {
  awk '/^oom_kill / {print $2}' \
    "/sys/fs/cgroup$(sed -n 's/^0:://p' /proc/self/cgroup)/memory.events" 2>/dev/null || echo 0
}

# ---- Build container ------------------------------------------------------
# The heavy part runs in a rootless Podman container by default, --no-container
# in build.sh/all.sh/fetch-source.sh keeps it on the host. The image is built
# from the newest Ubuntu release and gets the Chromium version as its tag, so
# its packages match the source tree. Source and build folder stay mounted at
# the same paths and keep living on the host.
CONTAINER_IMAGE_PREFIX="${MAVI_CONTAINER_IMAGE:-localhost/mavi-pc-build}"
CONTAINER_BASE_IMAGE="${MAVI_CONTAINER_BASE:-docker.io/library/ubuntu:26.04}"

container_image_name() {
  echo "$CONTAINER_IMAGE_PREFIX:${1:?Chromium version is missing}"
}

build_container_image() {  # <chromium version>
  local version="$1" image
  image="$(container_image_name "$version")"
  podman image exists "$image" && return 0
  log "Building the build container for Chromium $version"
  podman build --pull=always -t "$image" \
    --build-arg "BASE_IMAGE=$CONTAINER_BASE_IMAGE" \
    --build-arg "VERSION=$version" - <<'CONTAINER'
ARG BASE_IMAGE
FROM ${BASE_IMAGE}
ARG VERSION
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get -qq update && apt-get -qq install -y --no-install-recommends \
      binutils bison bzip2 ca-certificates ccache curl file flex fuse3 git \
      gperf lld llvm locales lsb-release make patch perl pkg-config python3 rsync sudo \
      unzip wget xz-utils zip zstd \
    && curl -fsSL --retry 5 -o /tmp/deps.py \
      "https://raw.githubusercontent.com/chromium/chromium/$VERSION/build/install-build-deps.py" \
    && python3 /tmp/deps.py --no-prompt --unsupported \
    && ln -sf fusermount3 /usr/bin/fusermount \
    && rm -rf /tmp/deps.py /var/lib/apt/lists/*
CONTAINER
}

# Runs a command inside the build image, with the same paths as on the host.
container_run() {  # <image> <command...>
  local image="$1"; shift
  local tty=() env=() devices=() mounts=(-v "$ROOT_DIR:$ROOT_DIR")
  [[ ! -t 0 || ! -t 1 ]] || tty=(-t)
  local win_zip=""
  win_zip="$(windows_zip 2>/dev/null || true)"
  if [[ "$WINDOWS" -eq 1 || -n "$win_zip" ]]; then
    [[ -e /dev/fuse ]] || die "Building for Windows needs /dev/fuse on this machine."
    # ciopfs mounts the Windows toolchain files with FUSE. Rootless Podman
    # needs SYS_ADMIN inside its user namespace for that.
    devices+=(--device /dev/fuse --cap-add SYS_ADMIN)
  fi
  case "$WORK_DIR" in
    "$ROOT_DIR" | "$ROOT_DIR"/*) ;;
    *) mounts+=(-v "$WORK_DIR:$WORK_DIR") ;;
  esac
  mkdir -p "$WORK_DIR"
  local var
  for var in MAVI_JOBS MAVI_RAM_PERCENT MAVI_CCACHE MAVI_PROFILE MAVI_VERSION MAVI_CHANNEL \
    MAVI_WORK_DIR MAVI_WINDOWS CCACHE_DIR CCACHE_MAXSIZE CCACHE_SLOPPINESS CCACHE_BASEDIR; do
    [[ -z "${!var+x}" ]] || env+=(-e "$var")
  done
  nice -n 10 podman run --rm -i "${tty[@]}" --init --pids-limit=-1 \
    --security-opt label=disable -e MAVI_IN_CONTAINER=1 "${env[@]}" \
    "${CONTAINER_LIMITS[@]}" "${devices[@]}" "${mounts[@]}" -w "$ROOT_DIR" "$image" "$@"
}

# The Chromium version of the source tree.
source_version() {
  awk -F= '{v = v sep $2; sep = "."} END {print v}' "$SRC_DIR/chrome/VERSION"
}

# While compiling, Chromium also checks its own code style. That takes about 8 %
# of the time and does nothing for the browser. Leaving it out means compiling
# everything again, so a finished profile waits for the next Chromium version.
skip_style_checks() {
  local args="$OUT_DIR/args.gn" built="$OUT_DIR/.mavi-version"
  [[ -f "$args" && -f "$built" ]] || return 0
  grep -q '^clang_use_chrome_plugins = false' "$args" ||
    [[ "$(cat "$built")" != "$(source_version)" ]]
}

# Writes args.gn and the build files of the current profile.
generate_build_files() {
  local args_file="$ROOT_DIR/args/$PROFILE.gn" args
  [[ -f "$args_file" ]] || die "Unknown profile '$PROFILE', there is no args/$PROFILE.gn."
  args="$(cat "$args_file")"
  [[ "$WINDOWS" -eq 0 ]] || args+=$'\n\ntarget_os = "win"\ntarget_cpu = "x64"'
  if want_ccache; then
    need ccache
    log "Using ccache"
    # ccache cannot see what is inside of precompiled Clang modules and Siso
    # does not work together with it.
    args+=$'\n\ncc_wrapper = "ccache"\nuse_clang_modules = false\nuse_siso = false'
  fi
  if skip_style_checks; then
    args+=$'\n\nclang_use_chrome_plugins = false'
  fi
  mkdir -p "$OUT_DIR"
  source_version > "$OUT_DIR/.mavi-version"
  # A new timestamp alone would already cause work, so only write real changes.
  if [[ ! -f "$OUT_DIR/args.gn" || "$(cat "$OUT_DIR/args.gn")" != "$args" ]]; then
    printf '%s\n' "$args" > "$OUT_DIR/args.gn"
  fi
  log "Generating build files (profile: $PROFILE)"
  (cd "$SRC_DIR" && gn gen "$OUT_DIR")
}

# Compiles the given targets. If the RAM is not enough, it goes on with half of the
# jobs. What is already compiled stays.
compile() {
  local before
  while before="$(oom_kills)"
    ! (cd "$SRC_DIR" && autoninja -C "$OUT_DIR" -j "$MAVI_JOBS" "$@"); do
    [[ "$(oom_kills)" -gt "$before" ]] || return 1
    [[ "$MAVI_JOBS" -gt 1 ]] ||
      die "$RAM_PERCENT % of the RAM are not enough for the build, allow more with MAVI_RAM_PERCENT."
    MAVI_JOBS=$(( MAVI_JOBS / 2 ))
    warn "The RAM was full, going on with $MAVI_JOBS parallel compile jobs."
  done
}

use_depot_tools() {
  [[ -x "$DEPOT_TOOLS_DIR/gclient" ]] || die "depot_tools is missing, run scripts/fetch-source.sh first."
  export PATH="$DEPOT_TOOLS_DIR:$PATH"
}

# The newest zip with the compiler files and the SDK from Microsoft.
windows_zip() {
  ls -t "$WINDOWS_DIR"/*.zip 2>/dev/null | head -n 1
}

# Tells the Chromium scripts to use this zip, they only know the one of Google.
use_windows_zip() {
  local zip hash
  zip="$(windows_zip)" || true
  [[ -n "$zip" ]] || die "Building for Windows needs files from Microsoft in $WINDOWS_DIR.
       The README explains how to get them."
  hash="$(sed -n "s/^TOOLCHAIN_HASH = '\(.*\)'.*/\1/p" "$SRC_DIR/build/vs_toolchain.py")"
  export DEPOT_TOOLS_WIN_TOOLCHAIN_BASE_URL="$WINDOWS_DIR"
  export "GYP_MSVS_HASH_$hash=$(basename "$zip" .zip)"
  # Windows does not care about upper and lower case in file names, this makes a
  # folder that works the same way.
  need fusermount
  python3 -c 'import ctypes; ctypes.CDLL("libfuse.so.2")' 2>/dev/null ||
    die "libfuse 2 is missing. It is called libfuse2t64 or libfuse2 on Debian and
       Ubuntu, fuse-libs on Fedora and sys-fs/fuse:0 on Gentoo."
}

need_source() {
  [[ -f "$SRC_DIR/chrome/VERSION" ]] || die "No Chromium source found, run scripts/fetch-source.sh first."
}
