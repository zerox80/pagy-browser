#!/usr/bin/env bash
# From nothing to a finished browser: newest Chromium, patches, build.
# Run it again later to update to the next Chromium version.
#
#   scripts/all.sh            release build, slow to compile, fast to use
#   scripts/all.sh fast       without LTO and PGO, compiles a lot quicker
#
# Options, they work with both:
#   --install                 also install it, with a menu entry,
#                             without this it asks at the end and remembers a no
#   --github                  also publish it as a GitHub release
#   --github=name/repository  the same, but in this repository
#   --container               download and compile in a Podman container with
#                             all build dependencies installed (default),
#                             release and installation stay on the host
#   --no-container            do it all on this machine instead, needs all
#                             Chromium build dependencies installed here
#   --windows                 build for Windows, the result is an installer, see
#                             the README for what this needs
#   --keep                    use the source and build that are already there,
#                             do not fetch the source again
#   --reset                   forget all saved answers first, the build stays
# Without MAVI_JOBS the number of parallel compile jobs is picked from the CPU
# threads and the RAM: each job may use at most 2 GB and all jobs together at
# most 80 % of the RAM, the other 20 % stay free for the linker and the system.
# MAVI_JOBS=6 sets the number yourself.
source "$(dirname "${BASH_SOURCE[0]}")/help.sh"
github="" install="" reset="" keep="" container=1
for arg in "$@"; do
  case "$arg" in
    --install) install="$arg" ;;
    --github | --github=*) github="$arg" ;;
    --container) container=1 ;;
    --no-container) container=0 ;;
    --windows) export MAVI_WINDOWS=1 ;;
    --keep) keep="$arg" ;;
    --reset) reset="$arg" ;;
    -*) echo "Unknown option $arg, see --help" >&2; exit 1 ;;
    *) export MAVI_PROFILE="$arg" ;;
  esac
done
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
[[ -z "$reset" ]] || forget_answers
[[ "$WINDOWS" -eq 0 || -z "$install" ]] ||
  die "--windows does not work together with --install."
# Ask now and not after hours of downloading and compiling.
[[ -z "$github" ]] || "$ROOT_DIR/scripts/release.sh" --setup "$github"

container_flag=--container
[[ $container -eq 1 ]] || container_flag=--no-container
if [[ -n "$keep" ]]; then
  log "Keeping the source and build that are already there"
else
  version="${MAVI_VERSION:-$("$ROOT_DIR/scripts/latest-version.sh")}"
  # Takes seconds and saves a long download if the patches are not ready yet.
  "$ROOT_DIR/scripts/check-patches.sh" "$version"
  fetch_args=("$version" "$container_flag")
  "$ROOT_DIR/scripts/fetch-source.sh" "${fetch_args[@]}"
fi
build_args=("$PROFILE" "$container_flag")
[[ -z "$install" ]] || build_args+=("$install")
[[ -z "$github" ]] || build_args+=("$github")
"$ROOT_DIR/scripts/build.sh" "${build_args[@]}"
