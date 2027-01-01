#!/usr/bin/env bash
# Packs the finished build and publishes it as a release on GitHub. The release
# is named after the Chromium version that is inside.
# build.sh and all.sh do the same after compiling if they get --github.
#
#   scripts/release.sh [release|fast]            asks before anything is uploaded
#   scripts/release.sh [release|fast] --dry-run  only packs and shows the release
#   scripts/release.sh [release|fast] --yes      does not ask
#   scripts/release.sh --setup                   only picks the repository
#
# --github=name/repository or PAGY_REPO pick the repository, otherwise it is the
# one of this folder. If there is none the script asks and remembers the answer.
dry_run=0 yes=0 setup=0 wanted="${PAGY_REPO:-}"
for arg in "$@"; do
  case "$arg" in
    --dry-run) dry_run=1 ;;
    --yes) yes=1 ;;
    --setup) setup=1 ;;
    --github) ;;
    --github=*) wanted="${arg#*=}" ;;
    -*) echo "Unknown option $arg" >&2; exit 1 ;;
    *) export PAGY_PROFILE="$arg" ;;
  esac
done
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
need gh git
saved_repo="$WORK_DIR/github-repo"

# Sets repo and visibility if $1 is a repository that can take a release.
use_repo() {
  local answer permission empty
  answer="$(gh repo view "$1" --json nameWithOwner,visibility,viewerPermission,isEmpty \
    -q '[.nameWithOwner, .visibility, .viewerPermission, .isEmpty] | @tsv' 2>/dev/null)" || {
    warn "Cannot find '$1' on GitHub."
    return 1
  }
  IFS=$'\t' read -r repo visibility permission empty <<<"$answer"
  case "$permission" in
    ADMIN | MAINTAIN | WRITE) ;;
    *) warn "You are not allowed to publish in $repo."; return 1 ;;
  esac
  if [[ "$empty" == true ]]; then
    warn "$repo is still empty. Push something first, GitHub needs that for a release."
    return 1
  fi
}

in_git=0
[[ "$(git -C "$ROOT_DIR" rev-parse --show-toplevel 2>/dev/null)" != "$ROOT_DIR" ]] || in_git=1

# Everything that can go wrong comes first, compiling and packing take a while.
repo="" visibility=""
if [[ $dry_run -eq 0 || -n "$wanted" ]]; then
  gh auth status >/dev/null 2>&1 || die "You are not logged in to GitHub, run: gh auth login"
fi
if [[ -z "$wanted" && -f "$saved_repo" ]]; then
  wanted="$(cat "$saved_repo")"
fi
if [[ -z "$wanted" && $in_git -eq 1 ]]; then
  wanted="$(cd "$ROOT_DIR" && gh repo view --json nameWithOwner -q .nameWithOwner 2>/dev/null)" || true
fi
if [[ -n "$wanted" ]]; then
  use_repo "$wanted" || die "No release possible, pick another one with --github=name/repository."
elif [[ $dry_run -eq 0 ]]; then
  [[ -t 0 ]] || die "No GitHub repository known yet, use --github=name/repository."
  until [[ -n "$repo" ]]; do
    read -r -p "Which GitHub repository gets the release (name/repository, empty to cancel)? " wanted ||
      wanted=""
    [[ -n "$wanted" ]] || die "No repository, nothing was done."
    use_repo "$wanted" || repo=""
  done
fi
if [[ -n "$repo" ]]; then
  mkdir -p "$WORK_DIR"
  echo "$repo" > "$saved_repo"
  log "Releases go to $repo on GitHub (${visibility,,})"
fi
[[ $setup -eq 0 ]] || exit 0

"$ROOT_DIR/scripts/package.sh" "$PROFILE"
tags="" target=()
if [[ -n "$repo" ]]; then
  tags="$(gh release list --repo "$repo" --limit 1000 --json tagName -q '.[].tagName')" ||
    die "Could not read the releases of $repo."
fi
# Let the release point to the commit it was built from.
if [[ $in_git -eq 1 && -n "$(git -C "$ROOT_DIR" branch -r --contains HEAD 2>/dev/null)" ]]; then
  target=(--target "$(git -C "$ROOT_DIR" rev-parse HEAD)")
fi

version="$(source_version)"
archive="$WORK_DIR/pagy-browser-$version-linux-$(uname -m).tar.xz"

# The same Chromium version again, for example with new patches: -2, -3 ...
tag="v$version" count=1
while grep -qxF -- "$tag" <<<"$tags"; do
  count=$((count + 1))
  tag="v$version-$count"
done
title="Pagy Browser ${tag#v}"

notes="$(mktemp)"
trap 'rm -f "${notes:?}"' EXIT
{
  echo "Pagy Browser for Linux ($(uname -m)), built from Chromium $version."
  echo "Ads and trackers are blocked inside the browser, no extension needed."
  echo "I turned off the background services from Google."
  [[ "$PROFILE" != fast ]] ||
    echo "I built this one without LTO and PGO, so it is a bit slower."
  echo
  echo "### How to start it"
  echo
  echo '```bash'
  echo "tar -xf $(basename "$archive")"
  echo "./$(basename "$archive" .tar.xz)/chrome"
  echo '```'
  echo
  echo "### Checksum (SHA-256)"
  echo
  echo '```'
  cat "$archive.sha256"
  echo '```'
} > "$notes"

log "Release $tag"
echo "  Repository  ${repo:-none yet}${visibility:+ (${visibility,,})}"
echo "  Title       $title"
echo "  File        $(basename "$archive"), $(du -h "$archive" | cut -f1)"
echo
sed 's/^/  | /' "$notes"
echo
if [[ $dry_run -eq 1 ]]; then
  log "Nothing was uploaded."
  exit 0
fi
if [[ $yes -eq 0 ]]; then
  read -r -p "Publish this on GitHub? [y/N] " answer || answer=""
  [[ "$answer" == [yY]* ]] || die "Nothing was uploaded."
fi
gh release create "$tag" "$archive" "$archive.sha256" --repo "$repo" \
  --title "$title" --notes-file "$notes" "${target[@]}"
