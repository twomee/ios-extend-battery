#!/bin/sh
# Installs a pinned, checksum-verified ldid for CI. Homebrew no longer ships
# prebuilt packages for Intel Macs, so `brew install ldid` builds from source
# there and exceeds the job time limit.
# Usage: tools/install-ldid.sh <install directory>
set -eu

version=v2.1.5-procursus8
case "$(uname -m)" in
  arm64) asset=ldid_macosx_arm64; sha256=99b8c3052c188184e259b9c512f8ceb7c40ca89e44c99bb96b38c4bd635ff4df ;;
  x86_64) asset=ldid_macosx_x86_64; sha256=d15baf446b7908b202210f3d852e8ba794c6fba4d7f83fe55f9db89b2a2ff9f6 ;;
  *) echo "Unsupported host architecture: $(uname -m)" >&2; exit 1 ;;
esac

destination=${1:?usage: tools/install-ldid.sh <install directory>}
mkdir -p "$destination"
download="$destination/ldid.download"
curl --fail --silent --show-error --location --retry 3 \
  -o "$download" "https://github.com/ProcursusTeam/ldid/releases/download/$version/$asset"
actual=$(shasum -a 256 "$download" | cut -d ' ' -f 1)
if [ "$actual" != "$sha256" ]; then
  rm -f "$download"
  echo "ldid checksum mismatch: expected $sha256, got $actual" >&2
  exit 1
fi
chmod 755 "$download"
mv "$download" "$destination/ldid"
echo "Installed ldid $version ($asset) to $destination"
