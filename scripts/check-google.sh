#!/usr/bin/env bash
# Starts the browser with an empty profile, records everything it does on the
# network and reports whether anything went to Google.
#
#   scripts/check-google.sh [release|fast] [seconds]
#
# PAGY_BROWSER=/usr/bin/chromium tests another browser, good for comparing.
source "$(dirname "${BASH_SOURCE[0]}")/help.sh"
[[ $# -lt 1 ]] || export PAGY_PROFILE="$1"
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
need python3 ss

seconds="${2:-60}"
browser="${PAGY_BROWSER:-$OUT_DIR/chrome}"
[[ -x "$browser" ]] || die "$browser does not exist, run scripts/build.sh first."

tmp="$(mktemp -d)"
pid=""
cleanup() {
  [[ -z "$pid" ]] || kill "$pid" 2>/dev/null || true
  rm -rf "${tmp:?}"
}
trap cleanup EXIT

log "Watching $browser for $seconds seconds"
"$browser" --headless=new --user-data-dir="$tmp/profile" \
  --log-net-log="$tmp/netlog.json" https://example.com/ >"$tmp/output" 2>&1 &
pid=$!

# Second opinion from the kernel, in case something bypasses the log.
for ((i = 0; i < seconds; i++)); do
  kill -0 "$pid" 2>/dev/null || { tail -5 "$tmp/output" >&2; die "The browser quit after $i seconds."; }
  # Finds nothing if the browser is still starting or has just quit.
  pids="$(pgrep -f -- "$tmp/profile" | paste -sd'|' || true)"
  ss -Htunp state connected 2>/dev/null |
    awk -v pids="pid=($pids)," '$0 ~ pids {print $6}' >> "$tmp/sockets.raw" || true
  sleep 1
done

# A normal exit, so the log is written completely.
kill "$pid"
wait "$pid" 2>/dev/null || true
pid=""
sort -u "$tmp/sockets.raw" | grep -vE '^(127\.|\[::1\])' > "$tmp/sockets" || true

python3 "$ROOT_DIR/scripts/check_netlog.py" "$tmp/netlog.json" \
  --google-hosts "$ROOT_DIR/filter_lists/google_hosts.txt" --sockets "$tmp/sockets"
