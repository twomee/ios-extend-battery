"""The installer must not contain tar features the device dpkg rejects."""
import gzip
import io
import subprocess
import sys
import tarfile
import tempfile
import unittest
from pathlib import Path
from test_release_license import ar_member

ROOT = Path(__file__).resolve().parents[1]
TOOL = ROOT / 'tools/verify_package_format.py'


def deb(names, *, fmt=tarfile.USTAR_FORMAT, symlink_target=None):
    def tar(entries):
        output = io.BytesIO()
        with tarfile.open(fileobj=output, mode='w', format=fmt) as archive:
            for entry in entries:
                member = tarfile.TarInfo(entry)
                if symlink_target and entry.endswith('link'):
                    member.type, member.linkname = tarfile.SYMTYPE, symlink_target
                    archive.addfile(member)
                else:
                    member.size = 1
                    archive.addfile(member, io.BytesIO(b'x'))
        return gzip.compress(output.getvalue())
    return (b'!<arch>\n' + ar_member('debian-binary', b'2.0\n') + ar_member('control.tar.gz', tar(['./control']))
            + ar_member('data.tar.gz', tar(names)))


class PackageFormatTests(unittest.TestCase):
    def check(self, data):
        with tempfile.NamedTemporaryFile(suffix='.deb') as handle:
            handle.write(data)
            handle.flush()
            return subprocess.run([sys.executable, str(TOOL), handle.name], capture_output=True, text=True)

    def test_short_paths_pass(self):
        result = self.check(deb(['var/jb/Library/Unplugged/IEBLocalizations.bundle/zh-Hant.lproj/Localizable.strings']))
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_pax_header_for_long_path_fails(self):
        long = 'var/jb/Library/Application Support/iOSExtendBattery/IEBLocalizations.bundle/ar.lproj/Localizable.strings'
        result = self.check(deb([long], fmt=tarfile.PAX_FORMAT))
        self.assertEqual(result.returncode, 1)
        self.assertIn('PAX header', result.stderr)

    def test_gnu_long_name_fails(self):
        result = self.check(deb(['a/' * 60 + 'file'], fmt=tarfile.GNU_FORMAT))
        self.assertEqual(result.returncode, 1)
        self.assertIn('longer than 100 bytes', result.stderr)

    def test_long_symlink_target_fails(self):
        result = self.check(deb(['var/link'], fmt=tarfile.GNU_FORMAT, symlink_target='/' + 'b' * 120))
        self.assertEqual(result.returncode, 1)
        self.assertIn('link longer', result.stderr)


if __name__ == '__main__':
    unittest.main()
