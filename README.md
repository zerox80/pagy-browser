# mavi-browser for PC

A browser based on Chromium with a built-in ad blocker.
The filter list comes from [pagy-blocker](https://github.com/zerox80/pagy-blocker), but the blocker is not an extension, it sits right in the network part of the browser.
The browser also never talks to Google on its own.
It was called Pagy Browser before.
The version for Android is in [mavi-browser](https://github.com/zerox80/mavi-browser).

There is no Chromium code in this repo, only patches, the code of the blocker and scripts.
With that anyone can build the browser, always from the newest Chromium version.

If you do not want to build it, there are finished packages for Debian, Ubuntu, Fedora, openSUSE and others under [Releases](https://github.com/zerox80/mavi-browser-pc/releases).

## Build it yourself

You need Linux (x64), about 100 GB of free space, ideally 16 GB RAM or more, and some time.
The first build takes several hours.

For the default container build only `podman`, `git`, `curl`, `python3` and `xz` have to be installed on the host.
Chromium brings its own compiler and most of the libraries inside the container.
If you build on the host with `--no-container`, you also need `gperf`, `bison`, `flex` and `pkg-config`; on Debian and Ubuntu you can run `build/chromium/src/build/install-build-deps.sh` after the download, it installs the rest.

Everything in one step:

```bash
scripts/all.sh
```

Then start it:

```bash
scripts/run.sh
```

Or build and install it right away, with a menu entry and the command `mavi-browser-pc`:

```bash
scripts/all.sh --install
```

This needs no root, everything goes to `~/.local`.
If you forget `--install`, the script asks at the end if it should install the browser.

To update to the next Chromium version just run the same command again.

If a build was interrupted, add `--keep` to continue with the source and build output that are already there, without fetching the source again:

```bash
scripts/all.sh --keep
```

`--install` also works with `build.sh`.
If you already have a finished build, `scripts/package.sh` and then `scripts/install.sh` are enough.

### Build in a container

The build runs in a rootless Podman container by default, so all build dependencies stay out of your system:

```bash
scripts/all.sh
```

The image uses the newest Ubuntu release (`ubuntu:26.04`) and installs Chromium's build dependencies with `install-build-deps.py`.
It is built once per Chromium version and named `localhost/mavi-pc-build:<version>`.
The host only needs `podman` and the small tools the scripts already use (`git`, `curl`, `python3` and `xz` for fetching).
Source and build folder are mounted at the same paths, so an existing incremental build keeps working.
The build still uses LTO and PGO, and without `MAVI_CCACHE=1` it keeps Siso and the ThinLTO cache.
Releases and installations stay on the host, so `gh` and `~/.local` never go into the container.

If you want to build directly on your machine instead, use `--no-container`:
`all.sh`, `build.sh` and `fetch-source.sh` all accept it.
Then you need all Chromium build dependencies on the host.
`--container` is still accepted to choose the container explicitly.

### .deb and .rpm

`scripts/package.sh` packs the finished browser three times: as `.deb` for Debian, Ubuntu and Mint, as `.rpm` for Fedora and openSUSE and as `tar.xz` for everything else.
You do not need `dpkg` or `rpmbuild` for that, only `readelf` (part of `binutils`).
The packages put the browser into `/opt/mavi-browser-pc` and add a menu entry and the command `mavi-browser-pc`.
They are not signed and there is no package source, so updates have to be installed by hand.

### For Windows

Linux can also build the browser for Windows, but it needs a few files from Microsoft for that.
They are not free to share, so everyone has to pack them once on a Windows computer or in a VM.
Copy `scripts/windows-tools.ps1` over there and run it in a PowerShell as administrator:

```powershell
powershell -ExecutionPolicy Bypass -File windows-tools.ps1 -AcceptLicense
```

It installs Visual Studio Community and the Windows SDK, `-AcceptLicense` means that you accept the [license terms](https://visualstudio.microsoft.com/license-terms/) of Microsoft.
At the end there is a zip in `C:\mavi-windows-tools`, copy that to `build/windows` on the Linux computer.

Then build it:

```bash
scripts/all.sh --windows
```

The result is an installer, `build/mavi-browser-pc-…-windows-x64-setup.exe`.
It installs the browser only for the current user and needs no administrator.
It is not signed, so Windows shows a warning at the first start.

The container image includes libfuse 2 for this. If you build with `--no-container`, libfuse 2 and `fusermount` have to be installed on the host: `libfuse2t64` or `libfuse2` on Debian and Ubuntu, `fuse-libs` on Fedora and `sys-fs/fuse:0` on Gentoo.

### Publish it as a GitHub release

```bash
scripts/all.sh --github
```

This builds the browser and then uploads it as a release, with the `.deb`, the `.rpm` and the `tar.xz`.
The release is always named after the Chromium version inside, for example `v159.0.8154.112`.
If you build the same version again it becomes `v159.0.8154.112-2`.

The repo is the one this folder belongs to.
If there is none yet, the script asks for it before building and remembers the answer.
You can also pass it directly with `--github=name/repo`.
For this [gh](https://cli.github.com) has to be installed and logged in (`gh auth login`), and the repo needs at least one commit.

`--github` also works with `build.sh`.
`scripts/release.sh` uploads a build that is already finished, with `--dry-run` you only see what would be published.
Add `--windows` if there is also a finished build for Windows, then the installer is part of the release.

### Saved answers

The scripts remember which repo you picked, and also if you said no to GitHub or to installing.
After a no they do not ask again, the build then just goes on without it.

If that was a mistake, start over with `--reset`:

```bash
scripts/all.sh --reset
```

This forgets all saved answers, but keeps the source and the finished build.
It also works with `build.sh` and `release.sh`, and together with the other options.
`--install` and `--github=name/repo` also replace an old no.

### The scripts

Every script explains itself with `--help`.

| Script | What it does |
| --- | --- |
| `all.sh` | Everything: find the version, check the patches, get the source, build |
| `latest-version.sh` | Shows the newest version (`stable`, `beta` or `dev`) |
| `check-patches.sh` | Checks in seconds if the patches fit a version, without the whole source |
| `fetch-source.sh` | Downloads Chromium, also a specific version |
| `apply-patches.sh` | Applies the patches, `--revert` removes them again |
| `build.sh` | Builds the browser, `build.sh fast` is a lot quicker but the result is a bit slower |
| `test.sh` | Builds and runs only the tests of this repo |
| `run.sh` | Starts the browser you built |
| `check-google.sh` | Starts the browser with an empty profile and shows if anything goes to Google |
| `check-adblock.sh` | Checks with a local test page if the finished browser blocks ads |
| `update-filters.sh` | Gets the current filter list from pagy-blocker, your own rules stay |
| `mavi-browser-update.sh` | Checks GitHub for updates, gets installed as `mavi-browser-update` |
| `package.sh` | Packs the finished browser as `.deb`, `.rpm` and `tar.xz` |
| `windows-tools.ps1` | Packs the files from Microsoft that `--windows` needs, runs on Windows |
| `install.sh` | Installs the package for your user, with a menu entry, same as `--install` |
| `release.sh` | Packs the finished browser and uploads it as a GitHub release |

You can change some things with variables:

| Variable | Meaning |
| --- | --- |
| `MAVI_WORK_DIR` | Folder for the source and the build, default is `build/` |
| `MAVI_CHANNEL` | `stable`, `beta` or `dev` |
| `MAVI_VERSION` | A fixed version instead of the newest one |
| `MAVI_RAM_PERCENT` | How much of the RAM the build may take at most, default is `70` |
| `MAVI_JOBS` | Number of parallel jobs, default is as many as CPU threads, fewer if there is less than 1 GB for each of them |
| `MAVI_CCACHE` | `1` forces ccache, `0` turns it off |
| `MAVI_CONTAINER_BASE` | Base image for `--container`, default is Ubuntu 26.04 |

The build never takes more than 70 % of the RAM, the kernel makes sure of that.
If this is not enough for all jobs, it goes on with half of them and keeps what is already compiled.

On my Ryzen 5 5600 with 32 GB RAM the first build with `fast` took around three hours.

Chromium's code style checks are turned off, that saves about 8 % of the time and changes nothing in the browser.

### Building again

From the second time on, only what changed gets compiled.
The scripts make sure that unchanged files keep their timestamps, even when the patches are removed and applied again.

If `ccache` is installed before you build a profile for the first time, it gets used automatically.
It mostly helps if you delete the build folder or switch back and forth between versions.
The very first build takes a bit longer with it, because Clang modules and Siso do not work together with ccache and get turned off.
You can switch later, but then everything is compiled once more.

## Updates

The installed browser checks GitHub Releases once a day in the background when it starts.
If there is a newer release, it downloads and checks the signed manifest and the SHA-256 of the archive, unpacks it next to the installation and swaps it in on the next start.
Only the user-local installation from `scripts/install.sh` updates itself; system packages in `/opt` are left to the package manager.
When an update is ready, the desktop shows a notification with `notify-send`, if that tool is installed.
`MAVI_NO_UPDATE=1` turns the check off.

For Windows the browser starts a hidden PowerShell script once a day when it starts.
It verifies the signed manifest and the SHA-256 of the installer, waits until the browser is closed and runs the installer silently for the current user.
Windows shows a notification after the download and another one after the installation.
`MAVI_NO_UPDATE=1` turns it off there too.
With `MAVI_UPDATE_DEBUG=1` in the environment both write down why they stopped: Linux on stderr, Windows into `update.log` next to the release tag in `%LOCALAPPDATA%\mavi-browser-pc`.

Releases are signed with an RSA key, `release.sh` signs the update manifest with `~/.config/mavi-browser/update-key.pem`.
The Linux public key is in `scripts/update-key.pub`, the Windows key in `src/components/mavi_updater/mavi-update-key.xml`, both get installed with the browser.
On Windows the updater script and the key are in the version folder, next to `chrome.dll`, because the installer only copies that folder and `chrome.exe` from the archive.
Keep a copy of the private key outside this machine, without it you cannot publish updates for existing installations.

## The ad blocker

Every request of the browser goes through one place in the network process, before a connection is even opened.
That is where the filter sits.
This covers images, scripts, frames, service workers and WebSockets, and it checks again after every redirect.
WebTransport and preconnects take another way, so they have their own check.

- **Nothing to load at startup:** The list is compiled into the browser.
- **CNAME tricks:** Some trackers hide behind a subdomain of the site you visit. The browser sees that in the DNS answer and stops before it sends anything.
- **No gaps in the page:** Blocked images and frames collapse.
- **Same rules as Pagy Blocker:** Only third-party requests count, so you can still open the website of an ad company.

You can turn it off per site with the icon left of the address under "Intrusive ads", or everywhere at `chrome://settings/content/ads`.

You can add your own rules in `filter_lists/extra_filters.txt`, updates of the pagy-blocker list do not touch that file.
There are already some for ads that get around normal blockers, for example on u.gg and leagueofgraphs.com.

Some sites put a window over the page if their ad scripts do not load.
With `$redirect=` a blocked script is answered with a harmless one from `src/components/pagy_adblock/decoys`, still without any connection to the ad server.

It supports domain rules (`||domain^`), URL patterns with `*`, `^` and `|`, and exceptions with `@@`.
Cosmetic filters, regular expressions and options like `$script` are skipped with a message when building.

## No contact with Google

The network process refuses requests to Google servers if they come from the browser itself.
So this also covers services that Chromium adds in the future.
On top of that, the known background services are turned off at the source.

Websites are not affected.
If you open google.com or YouTube, or a site uses Google Fonts, that goes to Google as usual.

What does not work or is different because of this:

- **No Safe Browsing:** The browser does not warn about known phishing sites and dangerous downloads.
- **No sign-in and no sync** with a Google account.
- **No push messages** from websites, in Chromium they always go through Google.
- **No translation and no dictionaries** for the spell checker, both would come from Google.
- **No automatic updates** for the browser. For extensions you can turn them on, see below.
- **Search:** DuckDuckGo is the default and suggestions while typing are off. You can change both in the settings.
- **New tab:** With DuckDuckGo as the search engine, every new tab loads the start page of duckduckgo.com.

The source and the compiler are downloaded from Google's servers when you build, because that is where Chromium lives.
This is only about building, not about the finished browser.

Check it yourself:

```bash
scripts/check-google.sh
```

## Installing extensions

The install button in the Chrome Web Store does not work here, because it needs background requests to Google.
Use `chrome://add-extension` instead.
You find it in the three-dot menu under "Extensions", on `chrome://extensions` and as a bookmark.
Paste the link from the Web Store, click Install, confirm the permissions, done.

This sends a request to Google, because the files only exist there.
Only this page can do that, and the browser only takes packages that the Web Store has signed.

Automatic updates are off, you can turn them on at the same page.
Then the browser asks Google for new versions at startup and about every five hours.
It sends the IDs and versions of your extensions, the browser version, the language and the operating system.
Without updates, just paste the link again when you want a newer version.

## Layout

```
args/           Build settings (release and fast)
filter_lists/   Filter list and the list of Google hosts
patches/        Changes to Chromium, the order is in patches/series
scripts/        Scripts
src/            My own code, ends up in components/ of the Chromium source
```

## When a patch does not fit anymore

Chromium changes all the time, so at some point a patch will not fit anymore.
`scripts/check-patches.sh beta` shows that weeks before the version becomes stable.
Then fix the place in the source and create the patch again with `git diff`.
A patch is never applied halfway: if one change does not fit, the source stays as it was.

## License

MIT, see [LICENSE](LICENSE).
Chromium itself has its own licenses, see `LICENSE` in the Chromium source.
