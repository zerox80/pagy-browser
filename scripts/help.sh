# shellcheck shell=bash
# Every script sources this first. --help prints the comment at the top of it.
for arg in "$@"; do
  case "$arg" in
    -h | --help)
      awk 'NR == 1 { next } /^#/ { sub(/^# ?/, ""); print; next } { exit }' "${BASH_SOURCE[1]}"
      exit 0
      ;;
  esac
done
