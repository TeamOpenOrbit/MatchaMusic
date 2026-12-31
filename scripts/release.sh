#!/bin/bash
# Builds and signs build/MatchaMusic-<version>.dmg. It does not upload anything.
#   scripts/release.sh 0.1.0
set -euo pipefail
cd "$(dirname "$0")/.."

version=${1:-}
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "usage: scripts/release.sh 1.2.3" >&2; exit 1; }
[[ -z $(git status --porcelain) ]] || { echo "commit your changes first" >&2; exit 1; }

# stops here when the certificate is missing: an ad hoc release would lose every user's permissions
SIGN_IDENTITY="MatchaMusic Release" scripts/build-app.sh "$version"

dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
cp -R build/MatchaMusic.app "$dir/"
ln -s /Applications "$dir/Applications"
dmg=build/MatchaMusic-$version.dmg
hdiutil create -quiet -ov -volname MatchaMusic -srcfolder "$dir" -format UDZO "$dmg"
hdiutil verify -quiet "$dmg"
shasum -a 256 "$dmg"
