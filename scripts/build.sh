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
#   --reset                   forget all saved answers first, the build stays
#
# PAGY_JOBS=8 scripts/build.sh limits the number of parallel jobs.
source "$(dirname "${BASH_SOURCE[0]}")/help.sh"
github="" install="" reset=""
for arg in "$@"; do
  case "$arg" in
    --install) install="$arg" ;;
    --github | --github=*) github="$arg" ;;
    --reset) reset="$arg" ;;
    -*) echo "Unknown option $arg, see --help" >&2; exit 1 ;;
    *) export PAGY_PROFILE="$arg" ;;
  esac
done
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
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
  warn "Only $ram_gb GB of memory. Set PAGY_JOBS=2 or lower if the build gets killed."
fi

"$ROOT_DIR/scripts/apply-patches.sh"
generate_build_files
log "Compiling, this takes hours the first time"
compile chrome chrome_sandbox
log "Done. Start it with: scripts/run.sh $PROFILE"
[[ -z "$github" ]] || "$ROOT_DIR/scripts/release.sh" "$PROFILE" --yes

if [[ -z "$install" && -t 0 ]]; then
  ignore_typed_keys
  if said_no "$INSTALL_ANSWER"; then
    log "Not installed, you said no before. Use --install or --reset to change that."
  elif read -r -p "Install Pagy Browser now, with a menu entry? [Y/n] " answer; then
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
