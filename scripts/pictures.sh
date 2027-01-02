#!/bin/bash
# The offscreen pictures of the panel, the stage and the first-run window as a Mac in one language
# shows them, to see that a translation fits.
#   scripts/pictures.sh en build/pictures-en
# `swift test` has no translations, so SwiftPM's test runner is copied into a bundle that holds the app's.
set -euo pipefail
cd "$(dirname "$0")/.."

language=${1:?usage: scripts/pictures.sh language folder}
mkdir -p "${2:?usage: scripts/pictures.sh language folder}"
folder=$(cd "$2" && pwd)

scripts/build-app.sh
swift build --build-tests
bundle=build/pictures.app/Contents
rm -rf build/pictures.app
trap 'rm -rf build/pictures.app' EXIT
mkdir -p "$bundle/MacOS"
cp -R build/MatchaMusic.app/Contents/Resources build/MatchaMusic.app/Contents/Info.plist "$bundle/"
# not the app's identifier: the tests must not reach its settings
plutil -replace CFBundleIdentifier -string io.github.teamopenorbit.matchamusic.pictures "$bundle/Info.plist"
cp "$(dirname "$(xcrun --find swift)")/../libexec/swift/pm/swiftpm-testing-helper" "$bundle/MacOS/MatchaMusic"
platform=$(xcrun --show-sdk-platform-path)/Developer
tests=$(swift build --show-bin-path)/MatchaMusicTests.xctest/Contents/MacOS/MatchaMusicTests
MATCHA_PICTURES=$folder MATCHA_ICON=$PWD/build/MatchaMusic.app/Contents/Resources/MatchaMusic.icns \
	DYLD_FRAMEWORK_PATH=$platform/Library/Frameworks DYLD_LIBRARY_PATH=$platform/usr/lib \
	"$bundle/MacOS/MatchaMusic" --test-bundle-path "$tests" --testing-library swift-testing "$tests" \
	--filter 'lookPictures|clockPictures|stagePictures|welcomePictures' --no-parallel -AppleLanguages "($language)"
