#!/bin/bash
# Builds build/MatchaMusic.app for Apple Silicon and Intel.
#   scripts/build-app.sh [version]
# SIGN_IDENTITY names the signing certificate. Without it the app is signed ad hoc:
# fine on this Mac, but macOS asks for the permissions again after every build.
set -euo pipefail
cd "$(dirname "$0")/.."

version=${1:-0.0.0}
app=build/MatchaMusic.app
archs=(--arch arm64 --arch x86_64)

# the compiler lists the texts to translate as it goes. The list is kept inside .build, because only
# recompiled files are written again. Xcode 26 ignores the folder and leaves the lists among its own build
# files, so all of .build is searched
texts=$PWD/.build/stringsdata
mkdir -p "$texts"
swift build -c release --product MatchaMusic "${archs[@]}" \
	-Xswiftc -emit-localized-strings -Xswiftc -emit-localized-strings-path -Xswiftc "$texts"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build -c release "${archs[@]}" --show-bin-path)/MatchaMusic" "$app/Contents/MacOS/"
# the debug map names the folder and the user it was built in
strip -S "$app/Contents/MacOS/MatchaMusic"
if strings - "$app/Contents/MacOS/MatchaMusic" | grep -F "$HOME"; then
	echo "the program holds paths of this Mac" >&2
	exit 1
fi
cp Resources/Info.plist "$app/Contents/"
cp -R Resources/*.lproj "$app/Contents/Resources/"
python3 scripts/strings.py .build "$app/Contents/Resources"
# the glass icon, and a flat .icns for the macOS versions before it
xcrun actool Resources/MatchaMusic.icon --compile "$app/Contents/Resources" --app-icon MatchaMusic \
	--platform macosx --minimum-deployment-target 15.0 --output-partial-info-plist build/icon.plist --errors --warnings >build/icon.log || true
[[ -f $app/Contents/Resources/Assets.car ]] || { cat build/icon.log; echo "the icon needs Xcode 26 or later" >&2; exit 1; }
plutil -replace CFBundleShortVersionString -string "$version" "$app/Contents/Info.plist"
plutil -replace CFBundleVersion -string "$version" "$app/Contents/Info.plist"
codesign --force --options runtime --entitlements Resources/MatchaMusic.entitlements --sign "${SIGN_IDENTITY:--}" "$app"
codesign --verify --strict "$app"
echo "$app $version"
