#!/usr/bin/env bash
# Compiles the browser. Needs a source tree from scripts/fetch-source.sh.
#
#   scripts/build.sh          release build, slow to compile, fast to use
#   scripts/build.sh fast     without LTO and PGO, compiles a lot quicker
#
# Options, they work with both:
#   --install                 also install the result, with a menu entry,
#                             without this it asks at the end and remembers a no
#   --github                  also publish the result as a GitHub release
#   --github=name/repository  the same, but in this repository
#   --container               compile in a Podman container with all build
#                             dependencies installed (default), release and
#                             installation stay on the host
#   --no-container            compile on this machine instead, needs all
#                             Chromium build dependencies installed here
#   --windows                 build for Windows, the result is an installer, see
#                             the README for what this needs
#   --reset                   forget all saved answers first, the build stays
#
# MAVI_JOBS=6 scripts/build.sh limits the number of parallel compile jobs.
# Chromium needs about 4 GB of RAM per job, so use about RAM in GB / 4 (6 on a
# 32 GB machine). Lower it if the build gets killed.
source "$(dirname "${BASH_SOURCE[0]}")/help.sh"
github="" install="" reset="" container=1
for arg in "$@"; do
  case "$arg" in
    --install) install="$arg" ;;
    --github | --github=*) github="$arg" ;;
    --container) container=1 ;;
    --no-container) container=0 ;;
    --windows) export MAVI_WINDOWS=1 ;;
    --reset) reset="$arg" ;;
    -*) echo "Unknown option $arg, see --help" >&2; exit 1 ;;
    *) export MAVI_PROFILE="$arg" ;;
  esac
done
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
[[ "$WINDOWS" -eq 0 || -z "$install" ]] ||
  die "--windows does not work together with --install."

build_browser() {
  need_source
  use_depot_tools
  "$ROOT_DIR/scripts/apply-patches.sh"
  if [[ "$WINDOWS" -eq 1 ]]; then
    use_windows_zip
    [[ -f "$SRC_DIR/build/win_toolchain.json" ]] ||
      die "The source is only for Linux so far, run scripts/fetch-source.sh $(source_version) again."
    # Brings the folder back after a restart, otherwise it has nothing to do.
    (cd "$SRC_DIR" && python3 build/vs_toolchain.py update --force)
  fi
  generate_build_files
  log "Compiling, this takes hours the first time"
  if [[ "$WINDOWS" -eq 1 ]]; then
    compile mini_installer
  else
    compile chrome chrome_sandbox
    log "Done. Start it with: scripts/run.sh $PROFILE"
  fi
}

# Inside the container only patching, configuring and compiling happen.
if [[ -n "${MAVI_IN_CONTAINER:-}" ]]; then
  build_browser
  exit 0
fi

[[ -z "$reset" ]] || forget_answers
need_source
use_depot_tools
# Ask now and not after hours of compiling.
[[ -z "$github" ]] || "$ROOT_DIR/scripts/release.sh" --setup "$github"
! said_no "$GITHUB_ANSWER" || github=""
# Asking for it directly replaces an old no.
[[ -z "$install" ]] || rm -f "${INSTALL_ANSWER:?}"

ram_gb=$(( $(awk '/^MemTotal/ {print $2}' /proc/meminfo) / 1024 / 1024 ))
if [[ $ram_gb -lt 15 ]]; then
  warn "Only $ram_gb GB of memory. Set MAVI_JOBS=2 or lower if the build gets killed."
fi

if [[ $container -eq 1 ]]; then
  need podman
  container_version="$(source_version)"
  build_container_image "$container_version"
  log "Building in a Podman container (profile: $PROFILE)"
  container_run "$(container_image_name "$container_version")" \
    bash "$ROOT_DIR/scripts/build.sh" "$PROFILE"
else
  build_browser
fi
if [[ "$WINDOWS" -eq 1 ]]; then
  "$ROOT_DIR/scripts/package.sh" "$PROFILE" --windows
  [[ -z "$github" ]] || "$ROOT_DIR/scripts/release.sh" "$PROFILE" --windows --yes
  exit 0
fi
[[ -z "$github" ]] || "$ROOT_DIR/scripts/release.sh" "$PROFILE" --yes

if [[ -z "$install" && -z "$github" && -t 0 ]]; then
  ignore_typed_keys
  if said_no "$INSTALL_ANSWER"; then
    log "Not installed, you said no before. Use --install or --reset to change that."
  elif read -r -p "Install mavi-browser now, with a menu entry? [Y/n] " answer; then
    if [[ "$answer" == [nN]* ]]; then
      save_answer "$INSTALL_ANSWER" no
      log "Not installed, also next time. Use --install or --reset to change that."
    else
      install=--install
    fi
  fi
fi
if [[ -n "$install" ]]; then
  # release.sh has already packed it.
  [[ -n "$github" ]] || "$ROOT_DIR/scripts/package.sh" "$PROFILE" --only-tar
  "$ROOT_DIR/scripts/install.sh"
fi
