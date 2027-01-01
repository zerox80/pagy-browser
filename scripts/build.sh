#!/usr/bin/env bash
# Compiles the browser. Needs a source tree from scripts/fetch-source.sh.
#
#   scripts/build.sh              release build, slow to compile, fast to use
#   scripts/build.sh fast         without LTO and PGO, compiles a lot quicker
#   scripts/build.sh fast --install  also install the result, with a menu entry,
#                                 without this it asks at the end
#   scripts/build.sh fast --github   also publish the result as a GitHub release
#   PAGY_JOBS=8 scripts/build.sh  limit the number of parallel jobs
github="" install=""
for arg in "$@"; do
  case "$arg" in
    --install) install="$arg" ;;
    --github | --github=*) github="$arg" ;;
    -*) echo "Unknown option $arg" >&2; exit 1 ;;
    *) export PAGY_PROFILE="$arg" ;;
  esac
done
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
need_source
use_depot_tools
# Ask now and not after hours of compiling.
[[ -z "$github" ]] || "$ROOT_DIR/scripts/release.sh" --setup "$github"

ram_gb=$(( $(awk '/^MemTotal/ {print $2}' /proc/meminfo) / 1024 / 1024 ))
if [[ $ram_gb -lt 15 ]]; then
  warn "Only $ram_gb GB of memory. Set PAGY_JOBS=2 or lower if the build gets killed."
fi

"$ROOT_DIR/scripts/apply-patches.sh"
generate_build_files
log "Compiling, this takes hours the first time"
compile chrome chrome_sandbox
log "Done. Start it with: scripts/run.sh $PROFILE"
[[ -z "$github" ]] || "$ROOT_DIR/scripts/release.sh" "$PROFILE" --yes

if [[ -z "$install" && -t 0 ]]; then
  # Keys pressed while compiling are not an answer.
  while read -r -t 0.1; do :; done
  read -r -p "Install Pagy Browser now, with a menu entry? [Y/n] " answer || answer=n
  [[ "$answer" == [nN]* ]] || install=--install
fi
if [[ -n "$install" ]]; then
  # release.sh has already packed it.
  [[ -n "$github" ]] || "$ROOT_DIR/scripts/package.sh" "$PROFILE"
  "$ROOT_DIR/scripts/install.sh"
fi
