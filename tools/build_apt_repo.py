#!/usr/bin/env python3
"""Build a flat APT repository (the layout Sileo and Zebra read) from .deb files.

Output layout:
    Packages, Packages.gz, Packages.bz2   package index
    Release                               repository metadata and index hashes
    debs/<file>.deb                       the packages
    CydiaIcon.png                         repository icon (optional)
    index.html                            page with an "Add to Sileo" link

Every input must be a valid iphoneos-arm64 package of the allowed package ID;
anything else fails the build instead of publishing a broken repository.
Output is deterministic for the same inputs.
"""

import argparse
import bz2
import gzip
import hashlib
import html
import io
import shutil
import sys
import tarfile
from pathlib import Path

ARCHITECTURE = "iphoneos-arm64"
DEFAULT_PACKAGE = "com.twomee.unplugged"
RELEASE_FIELDS = [
    ("Origin", "Unplugged"),
    ("Label", "Unplugged"),
    ("Suite", "stable"),
    ("Version", "1.0"),
    ("Codename", "ios"),
    ("Architectures", ARCHITECTURE),
    ("Components", "main"),
    ("Description", "Unplugged: battery statistics since unplugging, in Settings > Battery"),
]


class RepoError(Exception):
    pass


def ar_members(data):
    """Yield (name, bytes) for each member of a Unix ar archive."""
    if not data.startswith(b"!<arch>\n"):
        raise RepoError("not an ar archive")
    offset = 8
    while offset < len(data):
        header = data[offset : offset + 60]
        if len(header) < 60 or header[58:60] != b"`\n":
            raise RepoError("truncated or malformed ar header")
        name = header[:16].decode("ascii", "replace").strip().rstrip("/")
        try:
            size = int(header[48:58].decode("ascii").strip())
        except ValueError as error:
            raise RepoError("malformed ar member size") from error
        start = offset + 60
        if start + size > len(data):
            raise RepoError("truncated ar member " + name)
        yield name, data[start : start + size]
        offset = start + size + (size % 2)


def parse_control(text):
    """Parse a deb822 paragraph, keeping field order and continuation lines."""
    fields = {}
    current = None
    for line in text.splitlines():
        if not line.strip():
            continue
        if line[0] in " \t":
            if current is None:
                raise RepoError("continuation line before any field")
            fields[current] += "\n" + line
            continue
        if ":" not in line:
            raise RepoError("malformed control line: " + line)
        key, value = line.split(":", 1)
        current = key.strip()
        if not current or current in fields:
            raise RepoError("empty or duplicate control field: " + current)
        fields[current] = value.strip()
    return fields


def read_control(deb_path):
    members = dict(ar_members(deb_path.read_bytes()))
    if members.get("debian-binary", b"").strip() != b"2.0":
        raise RepoError(f"{deb_path.name}: unsupported deb format")
    archive = next((members[n] for n in ("control.tar.gz", "control.tar.xz", "control.tar") if n in members), None)
    if archive is None:
        raise RepoError(f"{deb_path.name}: no control archive")
    with tarfile.open(fileobj=io.BytesIO(archive)) as tar:
        for member in tar.getmembers():
            if member.isfile() and member.name.lstrip("./") == "control":
                return parse_control(tar.extractfile(member).read().decode("utf-8"))
    raise RepoError(f"{deb_path.name}: control archive has no control file")


def digests(data):
    return {
        "MD5sum": hashlib.md5(data).hexdigest(),  # noqa: S324 - APT index format, not security
        "SHA1": hashlib.sha1(data).hexdigest(),  # noqa: S324 - APT index format, not security
        "SHA256": hashlib.sha256(data).hexdigest(),
    }


def build(debs_dir, out_dir, package_id=DEFAULT_PACKAGE, icon=None, url=None):
    debs = sorted(Path(debs_dir).glob("*.deb"))
    out = Path(out_dir)
    if out.exists():
        shutil.rmtree(out)
    (out / "debs").mkdir(parents=True)

    paragraphs, seen = [], set()
    for deb in debs:
        control = read_control(deb)
        name, version = control.get("Package"), control.get("Version")
        if name != package_id:
            raise RepoError(f"{deb.name}: package {name!r} is not {package_id!r}")
        if control.get("Architecture") != ARCHITECTURE:
            raise RepoError(f"{deb.name}: architecture is not {ARCHITECTURE}")
        if not version:
            raise RepoError(f"{deb.name}: missing Version")
        if (name, version) in seen:
            raise RepoError(f"{deb.name}: duplicate {name} {version}")
        seen.add((name, version))

        data = deb.read_bytes()
        target = f"debs/{name}_{version}_{ARCHITECTURE}.deb"
        (out / target).write_bytes(data)
        entry = dict(control)
        entry.update({"Filename": target, "Size": str(len(data))})
        entry.update(digests(data))
        paragraphs.append("\n".join(f"{k}: {v}" for k, v in entry.items()))

    packages = ("\n\n".join(paragraphs) + "\n").encode() if paragraphs else b""
    indexes = {
        "Packages": packages,
        "Packages.gz": gzip.compress(packages, mtime=0),
        "Packages.bz2": bz2.compress(packages),
    }
    for index_name, data in indexes.items():
        (out / index_name).write_bytes(data)

    release = [f"{k}: {v}" for k, v in RELEASE_FIELDS]
    for field, algorithm in (("MD5Sum", "md5"), ("SHA256", "sha256")):
        release.append(field + ":")
        for index_name, data in indexes.items():
            release.append(f" {hashlib.new(algorithm, data).hexdigest()} {len(data)} {index_name}")
    (out / "Release").write_text("\n".join(release) + "\n")

    if icon:
        shutil.copyfile(icon, out / "CydiaIcon.png")
    if url:
        safe = html.escape(url, quote=True)
        (out / "index.html").write_text(
            "<!DOCTYPE html>\n<html lang=\"en\"><head><meta charset=\"utf-8\">"
            "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">"
            "<title>Unplugged repository</title></head><body>"
            "<h1>Unplugged</h1><p>Battery statistics since unplugging, in Settings &gt; Battery.</p>"
            f"<p><a href=\"sileo://source/{safe}\">Add to Sileo</a></p>"
            f"<p>Or add this source in your package manager: <code>{safe}</code></p>"
            "</body></html>\n"
        )
    return len(paragraphs)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--debs", required=True, help="directory containing .deb files")
    parser.add_argument("--out", required=True, help="output directory (replaced)")
    parser.add_argument("--package", default=DEFAULT_PACKAGE, help="only package ID allowed")
    parser.add_argument("--icon", help="PNG to publish as CydiaIcon.png")
    parser.add_argument("--url", help="public repository URL for index.html")
    args = parser.parse_args(argv)
    try:
        count = build(args.debs, args.out, args.package, args.icon, args.url)
    except (RepoError, OSError, tarfile.TarError, UnicodeDecodeError) as error:
        print(f"build_apt_repo: {error}", file=sys.stderr)
        return 1
    print(f"Repository built with {count} package(s) in {args.out}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
