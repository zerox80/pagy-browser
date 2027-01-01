#!/usr/bin/env python3
"""Turns a folder with the files of the browser into a .deb and a .rpm.

package.sh uses this. The folder has to look like the root of the installed
system (opt/, usr/). Everything is written directly in the format of the two
packages, so neither dpkg nor rpmbuild has to be installed, only readelf and xz.
"""

import argparse
import hashlib
import io
import os
import re
import shutil
import stat
import struct
import subprocess
import tarfile
import time

NAME = "mavi-browser-pc"
OLD_NAME = "pagy-browser"
SUMMARY = "Browser based on Chromium with a built-in ad blocker"
DESCRIPTION = [
    "Ads and trackers are blocked inside the browser, no extension needed.",
    "The background services from Google are turned off.",
]
HOMEPAGE = "https://github.com/zerox80/mavi-browser-pc"
MAINTAINER = "zerox80 <115537871+zerox80@users.noreply.github.com>"
LICENSE = "MIT and BSD-3-Clause and others, see chrome://credits"

# uname -m: (name for Debian, name for rpm, number for rpm)
ARCHITECTURES = {"x86_64": ("amd64", "x86_64", 1), "aarch64": ("arm64", "aarch64", 19)}

# These only get loaded if Qt is there, so they must not pull it in.
OPTIONAL_FILES = re.compile(r"/libqt\d_shim\.so$")

# Which Debian package contains which library. rpm does not need such a list,
# there packages can depend directly on a library.
DEBIAN_PACKAGES = {
    "libX11.so.6": "libx11-6",
    "libXcomposite.so.1": "libxcomposite1",
    "libXdamage.so.1": "libxdamage1",
    "libXext.so.6": "libxext6",
    "libXfixes.so.3": "libxfixes3",
    "libXrandr.so.2": "libxrandr2",
    # Without a version Ubuntu picks liboss4-salsa-asound2, which lacks functions
    # that the browser needs to start.
    "libasound.so.2": "libasound2 (>= 1.0.17)",
    "libatk-1.0.so.0": "libatk1.0-0",
    "libatk-bridge-2.0.so.0": "libatk-bridge2.0-0",
    "libatspi.so.0": "libatspi2.0-0",
    "libcairo.so.2": "libcairo2",
    "libcups.so.2": "libcups2",
    "libdbus-1.so.3": "libdbus-1-3",
    "libdrm.so.2": "libdrm2",
    "libexpat.so.1": "libexpat1",
    "libgbm.so.1": "libgbm1",
    "libgcc_s.so.1": "libgcc-s1",
    "libgio-2.0.so.0": "libglib2.0-0",
    "libglib-2.0.so.0": "libglib2.0-0",
    "libgobject-2.0.so.0": "libglib2.0-0",
    "libnspr4.so": "libnspr4",
    "libnss3.so": "libnss3",
    "libnssutil3.so": "libnss3",
    "libpango-1.0.so.0": "libpango-1.0-0",
    "libpangocairo-1.0.so.0": "libpangocairo-1.0-0",
    "libsmime3.so": "libnss3",
    "libstdc++.so.6": "libstdc++6",
    "libudev.so.1": "libudev1",
    "libxcb.so.1": "libxcb1",
    "libxkbcommon.so.0": "libxkbcommon0",
    "libxshmfence.so.1": "libxshmfence1",
}
# All part of glibc, this dependency gets a minimum version.
GLIBC = re.compile(r"^(lib(c|dl|m|pthread|resolv|rt|util)|ld-linux.*)\.so\.\d+$")


class File:
    """One file or folder of the package, path starts with a slash."""

    def __init__(self, root, path):
        self.path = path
        self.source = root + path
        info = os.lstat(self.source)
        if not (stat.S_ISREG(info.st_mode) or stat.S_ISDIR(info.st_mode)):
            raise SystemExit(f"error: {path} is neither a file nor a folder")
        self.is_dir = stat.S_ISDIR(info.st_mode)
        self.mode = info.st_mode
        self.mtime = int(info.st_mtime)
        self.size = 0 if self.is_dir else info.st_size

    def digest(self, algorithm):
        if self.is_dir:
            return ""
        return hash_file(self.source, hashlib.new(algorithm, usedforsecurity=False))


def hash_file(path, known):
    with open(path, "rb") as file:
        while block := file.read(1 << 20):
            known.update(block)
    return known.hexdigest()


def find_files(root):
    paths = []
    for folder, _, names in os.walk(root):
        paths.append(folder[len(root):])
        paths += [os.path.join(folder, name)[len(root):] for name in names]
    return [File(root, path) for path in sorted(filter(None, paths), key=os.fsencode)]


def libraries(files):
    """Returns {library: {symbol versions}} for everything that has to be there."""
    needed, own = {}, {os.path.basename(file.path) for file in files}
    for file in files:
        if file.is_dir or OPTIONAL_FILES.search(file.path):
            continue
        with open(file.source, "rb") as content:
            if content.read(4) != b"\x7fELF":
                continue
        output = subprocess.run(
            ["readelf", "-dVW", file.source], check=True, capture_output=True, text=True,
            env={**os.environ, "LC_ALL": "C"}).stdout
        for library in re.findall(r"\(NEEDED\).*\[(.+)\]", output):
            needed.setdefault(library, set())
        library = None
        for line in output.splitlines():
            if match := re.search(r"Version: \d+\s+File: (\S+)", line):
                library = match[1]
            elif not line.strip():
                library = None
            elif library and (match := re.search(r"Name: (\S+)\s+Flags:", line)):
                needed.setdefault(library, set()).add(match[1])
    return {library: needed[library] for library in sorted(needed) if library not in own}


def compress(source, target):
    """Compresses what source(pipe) writes into the file target."""
    with open(target, "wb") as output:
        process = subprocess.Popen(["xz", "-T0", "-c"], stdin=subprocess.PIPE, stdout=output)
        source(process.stdin)
        process.stdin.close()
        if process.wait():
            raise SystemExit("error: xz failed")


def copy_into(path, output):
    with open(path, "rb") as file:
        shutil.copyfileobj(file, output, 1 << 20)


# --- .deb: an ar archive with two tar archives inside ------------------------

def debian_dependencies(needed):
    packages = {"ca-certificates", "libgtk-3-0 | libgtk-4-1", "xdg-utils"}
    glibc = (2, 0)
    for library, versions in needed.items():
        if GLIBC.match(library):
            for version in versions:
                if match := re.fullmatch(r"GLIBC_(\d+)\.(\d+)(\.\d+)?", version):
                    glibc = max(glibc, (int(match[1]), int(match[2])))
        elif library in DEBIAN_PACKAGES:
            packages.add(DEBIAN_PACKAGES[library])
        else:
            raise SystemExit(f"error: No Debian package known for {library}, "
                             f"please add it in {os.path.basename(__file__)}")
    return sorted(packages | {"libc6 (>= %d.%d)" % glibc})


def tar_info(path, mode, mtime, size=None):
    info = tarfile.TarInfo("." + path)
    info.type = tarfile.DIRTYPE if size is None else tarfile.REGTYPE
    info.mode, info.mtime, info.size = stat.S_IMODE(mode), mtime, size or 0
    info.uname = info.gname = "root"
    return info


def build_deb(files, needed, version, arch, now, target):
    size = sum(max(1, -(-file.size // 1024)) for file in files)
    control = "".join(line + "\n" for line in [
        f"Package: {NAME}",
        f"Version: {version}",
        f"Architecture: {arch}",
        f"Maintainer: {MAINTAINER}",
        f"Installed-Size: {size}",
        f"Depends: {', '.join(debian_dependencies(needed))}",
        "Recommends: fonts-liberation",
        "Provides: www-browser",
        # The name of the package before the browser was renamed.
        f"Conflicts: {OLD_NAME}",
        f"Replaces: {OLD_NAME}",
        "Section: web",
        "Priority: optional",
        f"Homepage: {HOMEPAGE}",
        f"Description: {SUMMARY}",
        *(f" {line}" for line in DESCRIPTION),
    ])
    sums = "".join(f"{file.digest('md5')}  {file.path[1:]}\n" for file in files if not file.is_dir)

    def write_control(pipe):
        with tarfile.open(fileobj=pipe, mode="w|", format=tarfile.GNU_FORMAT) as tar:
            tar.addfile(tar_info("/", 0o755, now))
            for name, text in (("control", control), ("md5sums", sums)):
                data = text.encode()
                tar.addfile(tar_info("/" + name, 0o644, now, len(data)), io.BytesIO(data))

    def write_data(pipe):
        with tarfile.open(fileobj=pipe, mode="w|", format=tarfile.GNU_FORMAT) as tar:
            tar.addfile(tar_info("/", 0o755, now))
            for file in files:
                if file.is_dir:
                    tar.addfile(tar_info(file.path, file.mode, file.mtime))
                    continue
                with open(file.source, "rb") as content:
                    tar.addfile(tar_info(file.path, file.mode, file.mtime, file.size), content)

    parts = [("control.tar.xz", write_control), ("data.tar.xz", write_data)]
    with open(target, "wb") as output:
        output.write(b"!<arch>\n")
        output.write(b"%-16s%-12d%-6d%-6d%-8o%-10d`\n" % (b"debian-binary", now, 0, 0, 0o100644, 4))
        output.write(b"2.0\n")
        for name, write in parts:
            part = f"{target}.{name}"
            compress(write, part)
            size = os.path.getsize(part)
            output.write(b"%-16s%-12d%-6d%-6d%-8o%-10d`\n"
                         % (name.encode(), now, 0, 0, 0o100644, size))
            copy_into(part, output)
            output.write(b"\n" * (size % 2))
            os.remove(part)


# --- .rpm: a short lead, a header with checksums, the header, a cpio archive --

INT16, INT32, STRING, BINARY, STRINGS, TRANSLATED = 3, 4, 6, 7, 8, 9
LESS_EQUAL, EQUAL = 2 | 8, 8
FROM_RPMLIB, FROM_FILES = 1 << 24, 1 << 14
SHA256 = 8


def rpm_header(region, entries):
    """Packs {tag: (type, value)}. region is the tag that covers the whole header."""
    index, data = b"", b""
    for tag, (kind, value) in sorted(entries.items()):
        if kind in (INT16, INT32):
            value = value if isinstance(value, list) else [value]
            width, letter = (2, "H") if kind == INT16 else (4, "I")
            data += b"\0" * (-len(data) % width)
            packed, count = struct.pack(f">{len(value)}{letter}", *value), len(value)
        elif kind == BINARY:
            packed, count = value, len(value)
        else:
            value = value if isinstance(value, list) else [value]
            packed, count = b"".join(os.fsencode(text) + b"\0" for text in value), len(value)
        index += struct.pack(">4I", tag, kind, len(data), count)
        data += packed
    count = len(entries) + 1
    index = struct.pack(">4I", region, BINARY, len(data), 16) + index
    data += struct.pack(">2IiI", region, BINARY, -16 * count, 16)
    return b"\x8e\xad\xe8\x01\0\0\0\0" + struct.pack(">2I", count, len(data)) + index + data


def rpm_dependencies(needed):
    result = [(name, FROM_RPMLIB | LESS_EQUAL, version) for name, version in (
        ("rpmlib(CompressedFileNames)", "3.0.4-1"),
        ("rpmlib(FileDigests)", "4.6.0-1"),
        ("rpmlib(PayloadFilesHavePrefix)", "4.0-1"),
        ("rpmlib(PayloadIsXz)", "5.2-1"),
    )]
    # GTK gets loaded while the browser runs, so it is not in the list.
    result += [(name, 0, "") for name in ("ca-certificates", "xdg-utils")]
    for library, versions in {**needed, "libgtk-3.so.0": set()}.items():
        if library.startswith("ld-linux"):
            continue
        for version in ["", *versions]:
            if version != "GLIBC_PRIVATE":
                result.append((f"{library}({version})(64bit)", FROM_FILES, ""))
    return sorted(result)


def build_rpm(files, needed, version, release, arch, number, now, target):
    # Folders like /usr/bin belong to the system and not to us.
    files = [file for file in files
             if not file.is_dir or f"/{NAME}" in file.path]

    def write_payload(pipe):
        def entry(path, inode, mode, links, mtime, size):
            name = os.fsencode(path) + b"\0"
            fields = (inode, mode, 0, 0, links, mtime, size, 0, 0, 0, 0, len(name), 0)
            head = b"070701" + b"".join(b"%08x" % field for field in fields) + name
            pipe.write(head + b"\0" * (-len(head) % 4))
        for inode, file in enumerate(files, 1):
            entry("." + file.path, inode, file.mode, 2 if file.is_dir else 1, file.mtime, file.size)
            if not file.is_dir:
                copy_into(file.source, pipe)
                pipe.write(b"\0" * (-file.size % 4))
        entry("TRAILER!!!", 0, 0, 1, 0, 0)

    payload = f"{target}.payload"
    compress(write_payload, payload)
    payload_digest = hash_file(payload, hashlib.sha256())

    folders = list(dict.fromkeys(os.path.dirname(file.path).rstrip("/") + "/" for file in files))
    requires, count = rpm_dependencies(needed), len(files)
    full_version = f"{version}-{release}"
    header = rpm_header(63, {
        100: (STRINGS, ["C"]),
        1000: (STRING, NAME),
        1001: (STRING, version),
        1002: (STRING, release),
        1004: (TRANSLATED, SUMMARY),
        1005: (TRANSLATED, "\n".join(DESCRIPTION)),
        1006: (INT32, now),
        1007: (STRING, "localhost"),
        1009: (INT32, sum(file.size for file in files)),
        1014: (STRING, LICENSE),
        1016: (TRANSLATED, "Applications/Internet"),
        1020: (STRING, HOMEPAGE),
        1021: (STRING, "linux"),
        1022: (STRING, arch),
        1028: (INT32, [file.size for file in files]),
        1030: (INT16, [file.mode for file in files]),
        1033: (INT16, [0] * count),
        1034: (INT32, [file.mtime for file in files]),
        1035: (STRINGS, [file.digest("sha256") for file in files]),
        1036: (STRINGS, [""] * count),
        1037: (INT32, [0] * count),
        1039: (STRINGS, ["root"] * count),
        1040: (STRINGS, ["root"] * count),
        1044: (STRING, f"{NAME}-{full_version}.src.rpm"),
        1045: (INT32, [0xffffffff] * count),
        1047: (STRINGS, [NAME, f"{NAME}({arch.replace('_', '-')})"]),
        1048: (INT32, [flags for _, flags, _ in requires]),
        1049: (STRINGS, [name for name, _, _ in requires]),
        1050: (STRINGS, [wanted for _, _, wanted in requires]),
        1064: (STRING, "4.14.0"),
        1090: (STRINGS, [OLD_NAME]),
        1095: (INT32, [1] * count),
        1096: (INT32, list(range(1, count + 1))),
        1097: (STRINGS, [""] * count),
        1112: (INT32, [EQUAL] * 2),
        1113: (STRINGS, [full_version] * 2),
        1114: (INT32, [0]),
        1115: (STRINGS, [""]),
        1116: (INT32, [folders.index(os.path.dirname(file.path).rstrip("/") + "/")
                       for file in files]),
        1117: (STRINGS, [os.path.basename(file.path) for file in files]),
        1118: (STRINGS, folders),
        1124: (STRING, "cpio"),
        1125: (STRING, "xz"),
        1126: (STRING, "6"),
        5011: (INT32, SHA256),
        5092: (STRINGS, [payload_digest]),
        5093: (INT32, SHA256),
    })
    everything = hashlib.md5(header, usedforsecurity=False)
    hash_file(payload, everything)
    checksums = rpm_header(62, {
        269: (STRING, hashlib.sha1(header, usedforsecurity=False).hexdigest()),
        273: (STRING, hashlib.sha256(header).hexdigest()),
        1000: (INT32, len(header) + os.path.getsize(payload)),
        1004: (BINARY, everything.digest()),
    })
    with open(target, "wb") as output:
        output.write(struct.pack(">4s2B2H66s2H16x", b"\xed\xab\xee\xdb", 3, 0, 0, number,
                                 f"{NAME}-{full_version}".encode(), 1, 5))
        output.write(checksums + b"\0" * (-len(checksums) % 8))
        output.write(header)
        copy_into(payload, output)
    os.remove(payload)


def main():
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("root", help="folder with opt/ and usr/")
    parser.add_argument("--version", required=True, help="Chromium version")
    parser.add_argument("--build", default="1",
                        help="goes up if the same Chromium version is packed again")
    parser.add_argument("--arch", default=os.uname().machine, choices=ARCHITECTURES)
    parser.add_argument("--output", default=".", help="folder for the packages")
    args = parser.parse_args()

    files = find_files(os.path.abspath(args.root))
    needed = libraries(files)
    debian_arch, rpm_arch, rpm_number = ARCHITECTURES[args.arch]
    version, now = f"{args.version}-{args.build}", int(time.time())

    deb = os.path.join(args.output, f"{NAME}_{version}_{debian_arch}.deb")
    build_deb(files, needed, version, debian_arch, now, deb)
    print(deb)
    rpm = os.path.join(args.output, f"{NAME}-{version}.{rpm_arch}.rpm")
    build_rpm(files, needed, args.version, args.build, rpm_arch, rpm_number, now, rpm)
    print(rpm)


if __name__ == "__main__":
    main()
