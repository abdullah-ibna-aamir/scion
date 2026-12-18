"""Test the ZIP verifier with synthetic fixtures. Run with python -I -B."""
from argparse import Namespace
import hashlib
from io import BytesIO
from pathlib import Path
import runpy
import stat
from tempfile import TemporaryDirectory
from zipfile import ZipFile, ZipInfo


verifier = runpy.run_path(str(Path(__file__).with_name("verify-zip-bundle.py")))


def archive_bytes(files, links):
    stream = BytesIO()
    with ZipFile(stream, "w") as archive:
        for path in files:
            archive.writestr(path, b"test")
        for path, target in links.items():
            info = ZipInfo(path)
            info.create_system = 3
            info.external_attr = (stat.S_IFLNK | 0o777) << 16
            archive.writestr(info, target.encode("utf-8"))
    return stream.getvalue()


def mapping(files, links):
    with ZipFile(BytesIO(archive_bytes(files, links))) as archive:
        return verifier["link_map"](*verifier["index_zip"](archive))


def rejects(label, callback, *args):
    try:
        callback(*args)
    except ValueError:
        return
    raise RuntimeError(f"Accepted invalid {label}")


files = ["Demo.app/D/Versions/A/bin"]
links = {"Demo.app/D/Versions/Current": "A", "Demo.app/D/link": "Versions/Current/bin"}
expected = b"D/Versions/Current\tD/Versions/A\nD/link\tD/Versions/A/bin\n"
if mapping(files, links) != expected:
    raise RuntimeError("Version symlink chain did not resolve correctly")

bad_entries = [
    "Demo.app/foo/../x", "Demo.app/CON.txt", "demo.app/D/Versions/A/other",
    "Demo.app/D/Versions/A/bin:fork", "Demo.app.scion-links", "Demo.app/foo. ",
    "Demo.app/D/Versions/A/bin/child", "Demo.app/D/link/child", "Demo.app/..\\escaped",
]
for entry in bad_entries:
    rejects(entry, mapping, files + [entry], links)

bad_targets = ["/outside", "../../away", "link", "Versions/missing", "Versions/A/bin/t", "../D"]
for target in bad_targets:
    rejects(target, mapping, files, {"Demo.app/D/link": target})

# A purely lexical cleanup of Short/../../D would look safe, but Short
# resolves to a directory one level higher. The second '..' escapes the app.
rejects("nested traversal", mapping, files + ["Demo.app/Q/bin"], {
    "Demo.app/D/Short": "../Q", "Demo.app/D/link": "Short/../../D/Versions/A/bin"
})
rejects("two-link cycle", mapping, files, {"Demo.app/D/a": "b", "Demo.app/D/b": "a"})

with TemporaryDirectory(dir=Path.cwd()) as scratch:
    root = Path(scratch)
    raw = archive_bytes(files, links)
    archive = root / "fixture.zip"
    archive.write_bytes(raw)
    args = Namespace(zip=archive, out=root / "expanded", sha256="0" * 64, verify_only=False)
    verify = verifier["verify"]
    rejects("publisher hash", verify, args)
    if args.out.exists():
        raise RuntimeError("Created output before checking the publisher hash")
    args.sha256 = hashlib.sha256(raw).hexdigest()
    verify(args)
    args.verify_only = True
    verify(args)
    sidecar = args.out / "Demo.app.scion-links"
    if sidecar.read_bytes() != expected:
        raise RuntimeError("Unexpected sidecar bytes")
    sidecar.write_bytes(b"")
    rejects("altered sidecar", verify, args)
    sidecar.write_bytes(expected)
    (args.out / files[0]).write_bytes(b"edit")
    rejects("same-size file edit", verify, args)
print("ZIP BUNDLE OK: verified extraction, traversal rejection and tamper detection")
