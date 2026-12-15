"""Tests for the flat APT repository generator used by GitHub Pages."""

import bz2
import gzip
import hashlib
import io
import sys
import tarfile
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
import build_apt_repo  # noqa: E402

CONTROL = """Package: com.twomee.unplugged
Name: Unplugged
Version: {version}
Architecture: {arch}
Description: Battery statistics
 second line
Author: twomee
"""


def ar_member(name, data):
    header = f"{name + '/':<16}{0:<12}{0:<6}{0:<6}{100644:<8}{len(data):<10}`\n".encode()
    return header + data + (b"\n" if len(data) % 2 else b"")


def make_deb(path, version="0.2.25", arch="iphoneos-arm64", control=None, debian_binary=b"2.0\n"):
    text = (control if control is not None else CONTROL.format(version=version, arch=arch)).encode()
    buffer = io.BytesIO()
    with tarfile.open(fileobj=buffer, mode="w:gz") as tar:
        info = tarfile.TarInfo("./control")
        info.size = len(text)
        tar.addfile(info, io.BytesIO(text))
    data = (
        b"!<arch>\n"
        + ar_member("debian-binary", debian_binary)
        + ar_member("control.tar.gz", buffer.getvalue())
        + ar_member("data.tar.gz", b"payload")
    )
    path.write_bytes(data)
    return data


class BuildAptRepoTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        self.debs = self.root / "debs"
        self.debs.mkdir()
        self.out = self.root / "site"

    def tearDown(self):
        self.tmp.cleanup()

    def build(self, **kwargs):
        return build_apt_repo.build(self.debs, self.out, **kwargs)

    def test_index_lists_package_with_hashes_and_copies_deb(self):
        data = make_deb(self.debs / "any-name.deb")
        self.assertEqual(self.build(), 1)
        packages = (self.out / "Packages").read_text()
        target = "debs/com.twomee.unplugged_0.2.25_iphoneos-arm64.deb"
        self.assertIn("Package: com.twomee.unplugged\nName: Unplugged\nVersion: 0.2.25", packages)
        self.assertIn("Description: Battery statistics\n second line", packages)
        self.assertIn(f"Filename: {target}", packages)
        self.assertIn(f"Size: {len(data)}", packages)
        self.assertIn(f"SHA256: {hashlib.sha256(data).hexdigest()}", packages)
        self.assertEqual((self.out / target).read_bytes(), data)

    def test_compressed_indexes_and_release_hashes_match(self):
        make_deb(self.debs / "a.deb")
        make_deb(self.debs / "b.deb", version="0.2.26")
        self.build()
        plain = (self.out / "Packages").read_bytes()
        self.assertEqual(gzip.decompress((self.out / "Packages.gz").read_bytes()), plain)
        self.assertEqual(bz2.decompress((self.out / "Packages.bz2").read_bytes()), plain)
        self.assertEqual(plain.count(b"Package: "), 2)
        release = (self.out / "Release").read_text()
        for name in ("Packages", "Packages.gz", "Packages.bz2"):
            body = (self.out / name).read_bytes()
            self.assertIn(f" {hashlib.sha256(body).hexdigest()} {len(body)} {name}\n", release)
            self.assertIn(f" {hashlib.md5(body).hexdigest()} {len(body)} {name}\n", release)  # noqa: S324
        self.assertIn("Architectures: iphoneos-arm64\n", release)

    def test_output_is_deterministic(self):
        make_deb(self.debs / "a.deb")
        self.build()
        first = {p.name: p.read_bytes() for p in self.out.iterdir() if p.is_file()}
        self.build()
        second = {p.name: p.read_bytes() for p in self.out.iterdir() if p.is_file()}
        self.assertEqual(first, second)

    def test_empty_input_builds_valid_empty_repository(self):
        self.assertEqual(self.build(), 0)
        self.assertEqual((self.out / "Packages").read_bytes(), b"")
        self.assertIn(" 0 Packages\n", (self.out / "Release").read_text())

    def test_icon_and_index_page(self):
        icon = self.root / "icon.png"
        icon.write_bytes(b"\x89PNG")
        self.build(icon=icon, url="https://twomee.github.io/ios-extend-battery/")
        self.assertEqual((self.out / "CydiaIcon.png").read_bytes(), b"\x89PNG")
        page = (self.out / "index.html").read_text()
        self.assertIn('href="sileo://source/https://twomee.github.io/ios-extend-battery/"', page)

    def test_index_page_escapes_url(self):
        self.build(url='https://x/"><script>')
        self.assertNotIn("<script>", (self.out / "index.html").read_text())

    def test_rejects_other_package_id(self):
        make_deb(self.debs / "old.deb", control=CONTROL.replace("com.twomee.unplugged", "com.idonamaan.iebproducerprobe").format(version="0.2.24", arch="iphoneos-arm64"))
        with self.assertRaisesRegex(build_apt_repo.RepoError, "is not"):
            self.build()

    def test_rejects_wrong_architecture(self):
        make_deb(self.debs / "a.deb", arch="iphoneos-arm")
        with self.assertRaisesRegex(build_apt_repo.RepoError, "architecture"):
            self.build()

    def test_rejects_duplicate_version(self):
        make_deb(self.debs / "a.deb")
        make_deb(self.debs / "b.deb")
        with self.assertRaisesRegex(build_apt_repo.RepoError, "duplicate"):
            self.build()

    def test_rejects_malformed_archives(self):
        (self.debs / "junk.deb").write_bytes(b"not a deb")
        with self.assertRaisesRegex(build_apt_repo.RepoError, "ar archive"):
            self.build()

    def test_rejects_unsupported_format_and_bad_control(self):
        make_deb(self.debs / "a.deb", debian_binary=b"3.0\n")
        with self.assertRaisesRegex(build_apt_repo.RepoError, "format"):
            self.build()
        make_deb(self.debs / "a.deb", control="Package com.twomee.unplugged\n")
        with self.assertRaisesRegex(build_apt_repo.RepoError, "malformed control"):
            self.build()

    def test_cli_reports_errors_without_traceback(self):
        (self.debs / "junk.deb").write_bytes(b"junk")
        self.assertEqual(build_apt_repo.main(["--debs", str(self.debs), "--out", str(self.out)]), 1)


if __name__ == "__main__":
    unittest.main()
