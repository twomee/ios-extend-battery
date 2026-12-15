#!/usr/bin/env python3
"""Reject installers whose tar archives the on-device dpkg cannot unpack.

Jailbreak dpkg builds reject PAX extended headers ("unsupported PAX tar header
type 'x'"), which archivers emit for paths over the 100-byte ustar name field.
A package that fails here installs nowhere, and package managers may hide the
error, so the build must fail instead.
"""
import io
import sys
import tarfile
from pathlib import Path
from package_ownership import InvalidPackage, compression, read_ar

MAX_NAME_BYTES = 100


def verify(package):
    archives = [m for m in read_ar(Path(package).read_bytes()) if m[0].startswith(('control.tar', 'data.tar'))]
    if len(archives) != 2:
        raise InvalidPackage('expected one control and one data archive')
    for name, _, content, _ in archives:
        raw = compression(name)[0](content)
        with tarfile.open(fileobj=io.BytesIO(raw), mode='r:') as archive:
            if archive.pax_headers:
                raise InvalidPackage(f'{name}: global PAX header is not supported by device dpkg')
            for member in archive:
                if member.pax_headers:
                    raise InvalidPackage(f'{name}: PAX header for {member.name} is not supported by device dpkg')
                for field, value in (('path', member.name), ('link', member.linkname)):
                    if len(value.encode('utf-8')) > MAX_NAME_BYTES:
                        raise InvalidPackage(f'{name}: {field} longer than {MAX_NAME_BYTES} bytes: {value}')


if __name__ == '__main__':
    if len(sys.argv) != 2:
        raise SystemExit('Usage: verify_package_format.py <package.deb>')
    try:
        verify(sys.argv[1])
    except (OSError, ValueError, EOFError, tarfile.TarError) as error:
        print(f'Invalid package format: {error}', file=sys.stderr)
        raise SystemExit(1)
    print(f'Package format verified: {sys.argv[1]}')
