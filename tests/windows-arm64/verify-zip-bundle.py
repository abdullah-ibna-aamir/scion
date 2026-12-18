"""Extract an official macOS ZIP and check every file without running it.

python -B verify-zip-bundle.py -z release.zip -o expanded --sha256 PUBLISHER_SHA256
Repeat with --verify-only to check the existing tree, including the sidecar.

Use an independently obtained publisher digest and a new or empty output
directory. The ZIP must contain one top-level .app. Other regular files
(licenses, version information) are also extracted. Internal symlinks are
represented by a UTF-8 .app.scion-links sibling, never by Windows links.
This verifies byte identity with the supplied archive, not code signatures.
"""
import argparse
from collections import deque
import hashlib
import json
import os
from pathlib import Path
import re
import stat
import sys
import unicodedata
import zipfile


def require(condition, message):
    if not condition:
        raise ValueError(message)


def check_segment(name):
    require(0 < len(name.encode("utf-16-le")) <= 510 and not name.endswith((" ", ".")),
            f"Invalid path component {name!r}")
    require(not any(c in '<>:"/\\|?*' or unicodedata.category(c) in ("Cf", "Cc") for c in name),
            f"Unsafe character in {name!r}")
    require(not re.match(r"^(CON|PRN|AUX|NUL|CONIN\$|CONOUT\$|(?:COM|LPT)[0-9¹²³]) *(?:\.|$)", name, re.I),
            f"Reserved Windows name {name!r}")


def index_zip(archive):
    files, links, directories, names = {}, {}, set(), {}
    for entry in archive.infolist():
        name = entry.orig_filename
        require(name == entry.filename and not entry.flag_bits & 1, "Invalid or encrypted ZIP entry")
        name = name[:-1] if entry.is_dir() else name
        parts = name.split("/")
        for component in parts:
            check_segment(component)
        require(name not in names, f"Duplicate ZIP path {name!r}")
        mode = stat.S_IFMT(entry.external_attr >> 16)
        names[name] = mode
        directories.update("/".join(parts[:i]) for i in range(1, len(parts)))
        if entry.is_dir():
            require(mode in (0, stat.S_IFDIR) and entry.file_size == 0, "Invalid ZIP directory")
            directories.add(name)
        elif mode == stat.S_IFLNK:
            require(0 < entry.file_size <= 4096, "Invalid link length")
            links[name] = archive.read(entry).decode("utf-8")
        else:
            require(mode in (0, stat.S_IFREG), f"Unsupported ZIP type at {name}")
            files[name] = entry
    apps = [d for d in directories if "/" not in d and d.endswith(".app")]
    require(len(apps) == 1, "Expected a single top-level .app")
    require(not (directories & (files.keys() | links.keys())), "Non-directory entry has descendants")
    require(all(k.startswith(apps[0] + "/") for k in links), "Link outside the app")
    paths = list(directories | files.keys() | links.keys()) + [apps[0] + ".scion-links"]
    require(len({p.casefold() for p in paths}) == len(paths), "Case-insensitive ZIP path collision")
    return apps[0], directories, files, links


def link_map(app, directories, files, links):
    # Expand links before processing '..'. Resolving the path lexically
    # first would change its meaning if a preceding component was a link.
    rows = []
    for src in links:
        parts = [app]
        pending = deque(src.split("/")[1:])
        hops = 0
        while pending:
            component = pending.popleft()
            if component == ".":
                continue
            if component == "..":
                require(len(parts) > 1, f"Link escapes bundle at {src}")
                parts.pop()
                continue
            check_segment(component)
            parts.append(component)
            key = "/".join(parts)
            if key in links:
                hops += 1
                require(hops <= 40, f"Cyclic or excessive link indirection at {src}")
                parts.pop()
                pending.extendleft(reversed(links[key].split("/")))
            else:
                require(key in directories or (not pending and key in files), f"Missing target of {src}")
        target = "/".join(parts)
        require(len(parts) > 1 and not src.startswith(target + "/"), f"Recursive link at {src}")
        rows.append(src[len(app)+1:] + "\t" + target[len(app)+1:] + "\n")
    # Ordinal UTF-16 order, as in verify-bundle.ps1.
    return "".join(sorted(rows, key=lambda r: r.split("\t")[0].encode("utf-16-be"))).encode("utf-8")


def ordinary(path):
    attrs = os.lstat(path)
    require(not stat.S_ISLNK(attrs.st_mode) and not (getattr(attrs, "st_file_attributes", 0) & 0x400),
            "Unexpected link or reparse point in output")
    return attrs


def check_tree(root, directories, filenames):
    require(stat.S_ISDIR(ordinary(root).st_mode), "Output must be an ordinary directory")
    pending, found, dirs = [root], set(), set()
    while pending:
        for child in pending.pop().iterdir():
            attrs = ordinary(child)
            relative = child.relative_to(root).as_posix()
            if stat.S_ISDIR(attrs.st_mode):
                dirs.add(relative)
                pending.append(child)
            else:
                require(stat.S_ISREG(attrs.st_mode), "Unexpected special file")
                found.add(relative)
    require(found == filenames and dirs == directories, "Output file or directory set differs from ZIP")


def digest(stream, destination=None):
    h = hashlib.sha256()
    while True:
        chunk = stream.read(1024 * 1024)
        if not chunk:
            break
        if destination is not None:
            destination.write(chunk)
        h.update(chunk)
    return h.hexdigest()


def verify(args):
    require(re.fullmatch(r"[a-fA-F0-9]{64}", args.sha256), "Provide a publisher SHA-256 digest")
    root = args.out.absolute()
    with args.zip.open("rb") as source:
        archive_hash = digest(source)
        require(archive_hash == args.sha256.lower(), "Archive SHA-256 mismatch")
        with zipfile.ZipFile(source) as archive:
            app, directories, files, links = index_zip(archive)
            sidecar = app + ".scion-links"
            mapping = link_map(app, directories, files, links)
            app_files = [f for f in files if f.startswith(app + "/")]
            require(app_files, "No application files")
            if args.verify_only:
                check_tree(root, directories, set(files) | {sidecar})
            else:
                root.mkdir(parents=True, exist_ok=True)
                ordinary(root)
                require(not any(root.iterdir()), "Use a new or empty directory, or --verify-only")
                for directory in sorted(directories):
                    (root / directory).mkdir()
            for name, entry in files.items():
                path = root / name
                with archive.open(entry) as stream:
                    if args.verify_only:
                        expected = digest(stream)
                    else:
                        with path.open("xb") as dest:
                            expected = digest(stream, dest)
                require(ordinary(path).st_size == entry.file_size, f"Size mismatch at {name}")
                with path.open("rb") as disk:
                    require(digest(disk) == expected, f"SHA-256 mismatch at {name}")
            if not args.verify_only:
                with (root / sidecar).open("xb") as dest:
                    dest.write(mapping)
                check_tree(root, directories, set(files) | {sidecar})
            require((root / sidecar).read_bytes() == mapping, "Sidecar differs from the archive links")
            return dict(status="PASS", bundle=app, archive_sha256=archive_hash,
                        verified_files=len(files), app_files=len(app_files),
                        app_bytes=sum(files[f].file_size for f in app_files),
                        mapped_links=len(links), sidecar_sha256=hashlib.sha256(mapping).hexdigest())


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("-z", "--zip", type=Path, required=True)
    parser.add_argument("-o", "--out", type=Path, required=True)
    parser.add_argument("--sha256", required=True)
    parser.add_argument("--verify-only", action="store_true")
    try:
        print(json.dumps(verify(parser.parse_args()), indent=2))
    except (OSError, ValueError, zipfile.BadZipFile, NotImplementedError) as error:
        sys.exit(f"Bundle verification failed: {error}")
