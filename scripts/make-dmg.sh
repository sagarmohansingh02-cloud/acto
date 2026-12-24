#!/bin/zsh
# Packs build/Acto.app into build/Acto-<version>.dmg. Run scripts/build.sh first.
set -euo pipefail
cd "${0:A:h}/.."
V=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" build/Acto.app/Contents/Info.plist)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
ditto build/Acto.app "$T/Acto.app"
ln -s /Applications "$T/Applications"
hdiutil create -quiet -ov -volname "Acto $V" -srcfolder "$T" -format UDZO "build/Acto-$V.dmg"
shasum -a 256 "build/Acto-$V.dmg"
