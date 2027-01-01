#!/usr/bin/env bash
# Prints the newest Chromium version of a release channel (default: stable).
#
#   scripts/latest-version.sh [stable|beta|dev]
source "$(dirname "${BASH_SOURCE[0]}")/help.sh"
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
need curl python3

channel="${1:-$CHANNEL}"
url="https://versionhistory.googleapis.com/v1/chrome/platforms/linux/channels/$channel/versions?pageSize=1"

json="$(curl -fsS --retry 3 "$url")" || die "Could not look up the latest version."
version="$(python3 -c '
import json, re, sys
versions = json.load(sys.stdin).get("versions") or [{}]
version = versions[0].get("version", "")
print(version if re.fullmatch(r"\d+(\.\d+){3}", version) else "")
' <<<"$json")"
[[ -n "$version" ]] || die "Unknown channel '$channel' or unexpected answer from the version server."
echo "$version"
