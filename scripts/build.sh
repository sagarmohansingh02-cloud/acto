#!/bin/zsh
# Builds "Acto.app": our copy of Stats (Monitor/) plus the root fan helper (Helper/).
# The helper, its folder and the bundle id keep the older name "fanhold", so settings and the admin approval stay valid.
set -euo pipefail
cd "${0:A:h}/.."
L=com.sagarmohansingh.fanhold.helper; APP="build/Acto.app"; R="$APP/Contents/Resources"
nice -n 10 xcodebuild -project Monitor/Stats.xcodeproj -scheme Stats -configuration Release -derivedDataPath build/dd \
  -jobs 4 ARCHS=arm64 ONLY_ACTIVE_ARCH=NO CODE_SIGNING_ALLOWED=NO COMPILER_INDEX_STORE_ENABLE=NO build > build/xcodebuild.log 2>&1 \
  || { grep -E 'error:' build/xcodebuild.log | sort -u | head -40; exit 1 }
rm -rf "$APP"; ditto build/dd/Build/Products/Release/Stats.app "$APP"
mv "$APP/Contents/MacOS/Stats" "$APP/Contents/MacOS/Acto"
/usr/libexec/PlistBuddy -c "Set :CFBundleExecutable Acto" "$APP/Contents/Info.plist"
# Needs an Apple certificate (desktop widgets, the original helper), or not used here.
rm -rf "$APP/Contents/PlugIns" "$APP/Contents/Library/LaunchServices" "$APP/Contents/Library/LaunchDaemons" "$R/smc"
nice -n 10 swiftc -O -swift-version 5 -target arm64-apple-macos14.0 Monitor/SMC/smc.swift Helper/*.swift -o "$R/$L"
# Our own icon, in the Finder and in the menu bar when paused.
swift scripts/make-icon.swift build/icon-1024.png
I=build/AppIcon.iconset; rm -rf $I; mkdir -p $I
for s in 16 32 128 256 512; do
  sips -z $s $s build/icon-1024.png --out $I/icon_${s}x${s}.png >/dev/null
  sips -z $((s*2)) $((s*2)) build/icon-1024.png --out $I/icon_${s}x${s}@2x.png >/dev/null
done
iconutil -c icns $I -o "$R/AppIcon.icns"; rm -f "$R/Stats.icns"
cp $I/icon_16x16.png "$R/MenuBarIcon.png"; cp $I/icon_16x16@2x.png "$R/MenuBarIcon@2x.png"
/usr/libexec/PlistBuddy -c "Set :CFBundleIconFile AppIcon" -c "Delete :CFBundleIconName" "$APP/Contents/Info.plist"
cp Resources/$L.plist scripts/{un,}install-helper.sh LICENSE "$R/"
codesign --force --sign - "$R/$L"
codesign --force --deep --sign - --preserve-metadata=identifier "$APP" 2>/dev/null
codesign --verify --deep --strict "$APP"
echo "built $APP"
