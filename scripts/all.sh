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
#   --reset                   forget all saved answers first, the build stays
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
# Ask now and not after hours of downloading and compiling.
[[ -z "$github" ]] || "$ROOT_DIR/scripts/release.sh" --setup "$github"

version="${PAGY_VERSION:-$("$ROOT_DIR/scripts/latest-version.sh")}"
# Takes seconds and saves a long download if the patches are not ready yet.
"$ROOT_DIR/scripts/check-patches.sh" "$version"
"$ROOT_DIR/scripts/fetch-source.sh" "$version"
"$ROOT_DIR/scripts/build.sh" "$PROFILE" $install ${github:+--github}
