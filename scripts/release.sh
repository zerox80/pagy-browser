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
# --windows adds the installer from a finished build for Windows.
#
# --github=name/repository or MAVI_REPO pick the repository, otherwise it is the
# one of this folder. If there is none the script asks and remembers the answer.
# A no is remembered too, then nothing is uploaded until you use --reset or
# --github=name/repository. --reset forgets all saved answers first and works with
# everything above, the build stays.
source "$(dirname "${BASH_SOURCE[0]}")/help.sh"
dry_run=0 yes=0 setup=0 reset=0 named=0 windows=0 wanted="${MAVI_REPO:-}"
for arg in "$@"; do
  case "$arg" in
    --dry-run) dry_run=1 ;;
    --yes) yes=1 ;;
    --setup) setup=1 ;;
    --windows) windows=1 ;;
    --reset) reset=1 ;;
    --github) ;;
    --github=*) wanted="${arg#*=}" named=1 ;;
    -*) echo "Unknown option $arg, see --help" >&2; exit 1 ;;
    *) export MAVI_PROFILE="$arg" ;;
  esac
done
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
UPDATE_KEY="${MAVI_UPDATE_KEY:-$HOME/.config/mavi-browser/update-key.pem}"
[[ $reset -eq 0 ]] || forget_answers
if [[ $dry_run -eq 0 && $named -eq 0 ]] && said_no "$GITHUB_ANSWER"; then
  warn "You said no to GitHub before, so nothing gets uploaded. Use --reset to change that."
  [[ $setup -eq 1 ]] || exit 1
  exit 0
fi
need gh git openssl

# Remembers the no. With --setup the build goes on, just without a release.
refuse() {
  save_answer "$GITHUB_ANSWER" no
  warn "Nothing gets uploaded, also next time. Use --reset to change that."
  [[ $setup -eq 1 ]] || exit 1
  exit 0
}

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
if [[ -z "$wanted" && -f "$GITHUB_ANSWER" ]] && ! said_no "$GITHUB_ANSWER"; then
  wanted="$(cat "$GITHUB_ANSWER")"
fi
if [[ -z "$wanted" && $in_git -eq 1 ]]; then
  wanted="$(cd "$ROOT_DIR" && gh repo view --json nameWithOwner -q .nameWithOwner 2>/dev/null)" || true
fi
if [[ -n "$wanted" ]]; then
  use_repo "$wanted" || die "No release possible, pick another one with --github=name/repository."
elif [[ $dry_run -eq 0 ]]; then
  [[ -t 0 ]] || die "No GitHub repository known yet, use --github=name/repository."
  until [[ -n "$repo" ]]; do
    read -r -p "Which GitHub repository gets the release (name/repository, empty for no)? " wanted ||
      die "No repository, nothing was done."
    case "$wanted" in
      "" | [nN] | [nN][oO]) refuse ;;
    esac
    use_repo "$wanted" || repo=""
  done
fi
if [[ -n "$repo" ]]; then
  # Only looking with --dry-run does not turn a no into a yes.
  [[ $dry_run -eq 1 ]] && said_no "$GITHUB_ANSWER" || save_answer "$GITHUB_ANSWER" "$repo"
  log "Releases go to $repo on GitHub (${visibility,,})"
fi
[[ $setup -eq 0 ]] || exit 0

tags="" target=()
if [[ -n "$repo" ]]; then
  tags="$(gh release list --repo "$repo" --limit 1000 --json tagName -q '.[].tagName')" ||
    die "Could not read the releases of $repo."
  # Deleted releases must not make an old build number available again. Git tags
  # stay behind even when their release is deleted, so count those as well.
  git_tags="$(gh api --paginate "repos/$repo/git/refs/tags?per_page=100"     --jq '.[].ref | sub("^refs/tags/"; "")')" ||
    die "Could not read the tags of $repo."
  tags+=$'\n'"$git_tags"
fi
# Let the release point to the commit it was built from.
if [[ $in_git -eq 1 && -n "$(git -C "$ROOT_DIR" branch -r --contains HEAD 2>/dev/null)" ]]; then
  target=(--target "$(git -C "$ROOT_DIR" rev-parse HEAD)")
fi

need_source
version="$(source_version)"
# The same Chromium version again, for example with new patches: -2, -3 ...
# Always take the highest existing build plus one, also across deleted releases.
count=1
while IFS= read -r existing; do
  case "$existing" in
    "v$version") build=1 ;;
    "v$version"-*)
      suffix="${existing#"v$version"-}"
      [[ "$suffix" =~ ^[0-9]+$ ]] || continue
      build=$((10#$suffix))
      ;;
    *) continue ;;
  esac
  if (( build >= count )); then
    count=$((build + 1))
  fi
done <<< "$tags"
tag="v$version"
[[ $count -eq 1 ]] || tag="v$version-$count"
title="mavi-browser ${tag#v}"

# The Linux packages, also when this build was for Windows.
MAVI_WINDOWS=0 "$ROOT_DIR/scripts/package.sh" "$PROFILE" --build="$count"
archive="$WORK_DIR/mavi-browser-pc-$version-linux-$(uname -m).tar.xz"
deb="$(ls "$WORK_DIR/mavi-browser-pc_$version-${count}_"*.deb)"
rpm="$(ls "$WORK_DIR/mavi-browser-pc-$version-$count."*.rpm)"
files=("$archive" "$archive.sha256" "$deb" "$rpm") systems="Linux ($(uname -m))"
[[ -f "$UPDATE_KEY" ]] ||
  die "The update signing key is missing: $UPDATE_KEY
       Create one with openssl and keep a copy, existing installs check updates with its public key."
if [[ $windows -eq 1 ]]; then
  MAVI_WINDOWS=1 "$ROOT_DIR/scripts/package.sh" "$PROFILE"
  setup="$WORK_DIR/mavi-browser-pc-$version-windows-x64-setup.exe"
  [[ -f "$setup" ]] || die "The build for Windows is not version $version, run scripts/build.sh --windows again."
  files+=("$setup") systems+=" and Windows (x64)"
  win_manifest="$WORK_DIR/mavi-browser-pc-windows-x64.json"
  win_manifest_sig="$win_manifest.sig"
  setup_sha="$(cut -d' ' -f1 "$setup.sha256")"
  {
    echo "TAG=$tag"
    echo "VERSION=$version"
    echo "BUILD=$count"
    echo "ASSET=$(basename "$setup")"
    echo "SHA=$setup_sha"
  } > "$win_manifest"
  rm -f "$win_manifest_sig"
  openssl dgst -sha256 -sign "$UPDATE_KEY" -out "$win_manifest_sig" "$win_manifest"
  files+=("$win_manifest" "$win_manifest_sig")
fi

manifest="$WORK_DIR/mavi-browser-pc-linux-$(uname -m).json"
manifest_sig="$manifest.sig"
archive_sha="$(cut -d' ' -f1 "$archive.sha256")"
{
  echo "TAG=$tag"
  echo "VERSION=$version"
  echo "BUILD=$count"
  echo "ARCHIVE=$(basename "$archive")"
  echo "SHA=$archive_sha"
} > "$manifest"
rm -f "$manifest_sig"
openssl dgst -sha256 -sign "$UPDATE_KEY" -out "$manifest_sig" "$manifest"
files+=("$manifest" "$manifest_sig")

notes="$(mktemp)"
trap 'rm -f "${notes:?}"' EXIT
download_repo=${repo:-${wanted:-zerox80/mavi-browser-pc}}
download_base="https://github.com/$download_repo/releases/latest/download"
{
  echo "mavi-browser for $systems, built from Chromium $version."
  echo "Ads and trackers are blocked inside the browser, no extension needed."
  echo "I turned off the background services from Google."
  [[ "$PROFILE" != fast ]] ||
    echo "I built this one without LTO and PGO, so it is a bit slower."
  echo
  echo "### Download"
  echo
  [[ $windows -eq 0 ]] ||
    echo "- [Windows]($download_base/$(basename "$setup"))"
  echo "- [Linux (DEB)]($download_base/$(basename "$deb"))"
  echo "- [Linux (RPM)]($download_base/$(basename "$rpm"))"
  echo "- [Linux (TAR.XZ)]($download_base/$(basename "$archive"))"
  echo
  echo "### How to install it"
  echo
  echo "Debian, Ubuntu, Mint:"
  echo
  echo '```bash'
  echo "sudo apt install ./$(basename "$deb")"
  echo '```'
  echo
  echo "Fedora:"
  echo
  echo '```bash'
  echo "sudo dnf install ./$(basename "$rpm")"
  echo '```'
  echo
  echo "openSUSE, the option is needed because I did not sign the package:"
  echo
  echo '```bash'
  echo "sudo zypper install --allow-unsigned-rpm ./$(basename "$rpm")"
  echo '```'
  echo
  echo "Everything else, without installing:"
  echo
  echo '```bash'
  echo "tar -xf $(basename "$archive")"
  echo "./$(basename "$archive" .tar.xz)/chrome"
  echo '```'
  echo
  if [[ $windows -eq 1 ]]; then
    echo "Windows: start \`$(basename "$setup")\`, it installs the browser for your user."
    echo "I did not sign it, so Windows shows a warning first."
    echo "Click on \"More info\" and then on \"Run anyway\"."
    echo
  fi
  echo "The browser checks GitHub Releases once a day for updates."
  echo
  echo "### Checksums (SHA-256)"
  echo
  echo '```'
  cat "$archive.sha256"
  (cd "$WORK_DIR" && sha256sum "$(basename "$deb")" "$(basename "$rpm")")
  [[ $windows -eq 0 ]] || cat "$setup.sha256"
  echo '```'
} > "$notes"

log "Release $tag"
echo "  Repository  ${repo:-none yet}${visibility:+ (${visibility,,})}"
echo "  Title       $title"
for file in "${files[@]}"; do
  echo "  File        $(basename "$file"), $(du -h "$file" | cut -f1)"
done
echo
sed 's/^/  | /' "$notes"
echo
if [[ $dry_run -eq 1 ]]; then
  log "Nothing was uploaded."
  exit 0
fi
if [[ $yes -eq 0 ]]; then
  ignore_typed_keys
  read -r -p "Publish this on GitHub? [y/N] " answer || die "Nothing was uploaded."
  case "$answer" in
    [yY]*) ;;
    "" | [nN]*) refuse ;;
    *) die "Nothing was uploaded." ;;
  esac
fi
# The upload of the big files sometimes stops in the middle, GitHub then leaves a
# draft behind. It gets removed and the whole release is tried again.
uploaded=1
for try in 1 2 3; do
  if gh release create "$tag" "${files[@]}" --repo "$repo" \
      --title "$title" --notes-file "$notes" "${target[@]}"; then
    uploaded=0
    break
  fi
  warn "The upload did not work (try $try of 3), I remove what is there and try again."
  gh release delete "$tag" --repo "$repo" --cleanup-tag --yes >/dev/null 2>&1 || true
  sleep 5
done
[[ $uploaded -eq 0 ]] || die "Could not upload the release $tag."
