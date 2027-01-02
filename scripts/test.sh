#!/usr/bin/env bash
# Compiles and runs our own unit tests. Much smaller than the
# browser itself, but also needs the source tree.
#
#   scripts/test.sh [release|fast]   default is fast
source "$(dirname "${BASH_SOURCE[0]}")/help.sh"
export MAVI_PROFILE="${1:-fast}"
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
need_source
if [[ -z "${MAVI_LIMITED:-}" ]]; then
  plan_jobs
  run_limited "$ROOT_DIR/scripts/test.sh" "$PROFILE"
  exit 0
fi
use_depot_tools

"$ROOT_DIR/scripts/apply-patches.sh"
generate_build_files
tests=(pagy_adblock_unittests mavi_extensions_unittests)
compile "${tests[@]}"
for test in "${tests[@]}"; do
  log "Running $test"
  "$OUT_DIR/$test"
done
