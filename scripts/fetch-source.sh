#!/usr/bin/env bash
# Downloads depot_tools and the Chromium source.
#
#   scripts/fetch-source.sh                  newest version of the channel
#   scripts/fetch-source.sh 159.0.8154.112   exactly this version
#
# If there is a zip in build/windows, it also gets everything for --windows.
#
# Options:
#   --container      download and run the hooks in a Podman container with all
#                    build dependencies installed (default), the files stay
#                    on the host
#   --no-container   download and run the hooks directly on this machine
#   --windows        get everything needed to build for Windows too
source "$(dirname "${BASH_SOURCE[0]}")/help.sh"
container=1
version=""
for arg in "$@"; do
  case "$arg" in
    --container) container=1 ;;
    --no-container) container=0 ;;
    --windows) export MAVI_WINDOWS=1 ;;
    -*) echo "Unknown option $arg, see --help" >&2; exit 1 ;;
    *) [[ -z "$version" ]] || { echo "Too many versions given." >&2; exit 1; }
       version="$arg" ;;
  esac
done
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
need git curl python3 xz

version="${version:-${MAVI_VERSION:-}}"
[[ -n "$version" ]] || version="$("$ROOT_DIR/scripts/latest-version.sh")"
[[ "$version" =~ ^[0-9]+(\.[0-9]+){3}$ ]] || die "'$version' is not a Chromium version."
log "Chromium $version"

if [[ $container -eq 1 && -z "${MAVI_IN_CONTAINER:-}" ]]; then
  need podman
  build_container_image "$version"
  log "Downloading Chromium $version in a Podman container"
  container_run "$(container_image_name "$version")" \
    bash "$ROOT_DIR/scripts/fetch-source.sh" "$version"
  exit 0
fi

mkdir -p "$CHROMIUM_DIR"
free_gb=$(( $(df -Pk "$WORK_DIR" | awk 'NR==2 {print $4}') / 1024 / 1024 ))
if [[ ! -d "$SRC_DIR" && $free_gb -lt 100 ]]; then
  warn "Only ${free_gb} GB free in $WORK_DIR. Source and build need about 100 GB."
fi

if [[ -d "$DEPOT_TOOLS_DIR/.git" ]]; then
  log "Updating depot_tools"
  git -C "$DEPOT_TOOLS_DIR" pull -q --ff-only || warn "Could not update depot_tools, using what is there."
else
  log "Downloading depot_tools"
  git clone -q --depth 1 https://chromium.googlesource.com/chromium/tools/depot_tools.git "$DEPOT_TOOLS_DIR"
fi
use_depot_tools
# DEPOT_TOOLS_UPDATE=0 also skips the bootstrap of the bundled python, so do it here.
"$DEPOT_TOOLS_DIR/ensure_bootstrap" >/dev/null

# "managed: False" keeps gclient from touching src itself, only the tag below decides.
cat > "$CHROMIUM_DIR/.gclient" <<'GCLIENT'
solutions = [
  {
    "name": "src",
    "url": "https://chromium.googlesource.com/chromium/src.git",
    "managed": False,
    "custom_deps": {},
    "custom_vars": {
      "checkout_pgo_profiles": True,
      "checkout_telemetry_dependencies": False,
    },
  },
]
GCLIENT
# Once the files from Microsoft are there, also get what Windows needs.
if [[ "$WINDOWS" -eq 1 || -n "$(windows_zip)" ]]; then
  echo 'target_os = ["win"]' >> "$CHROMIUM_DIR/.gclient"
fi

# Take our changes out again, otherwise the version switch would hit conflicts.
"$ROOT_DIR/scripts/apply-patches.sh" --revert

if [[ ! -d "$SRC_DIR/.git" ]]; then
  git init -q "$SRC_DIR"
  git -C "$SRC_DIR" remote add origin https://chromium.googlesource.com/chromium/src.git
fi
log "Fetching source for $version"
git -C "$SRC_DIR" fetch -q --depth 1 origin "refs/tags/$version:refs/tags/$version"
git -C "$SRC_DIR" checkout -q --detach "refs/tags/$version"

log "Fetching dependencies (this is the long part)"
cd "$CHROMIUM_DIR"
gclient sync --no-history --nohooks -D --force --reset
log "Running hooks (compiler, sysroot, profiles)"
! grep -q '^target_os' .gclient || use_windows_zip
gclient runhooks

log "Source ready: $SRC_DIR"
