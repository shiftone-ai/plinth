#!/bin/zsh
set -eu
cd "${0:A:h:h}"
# Optional arguments are forwarded to SwiftPM (for example, --scratch-path).
swift build -c release -Xswiftc -warnings-as-errors "$@"
plinth_products=$(swift build -c release --show-bin-path "$@")
plinth_bundle="$PWD/.build/Plinth.app"
mkdir -p "$plinth_bundle/Contents/MacOS" "$plinth_bundle/Contents/Resources"
cp "$plinth_products/Plinth" "$plinth_bundle/Contents/MacOS/Plinth"
swift package dump-package | python3 scripts/copy-app-resources.py "$plinth_products" "$plinth_bundle/Contents/Resources"
mkdir -p "$plinth_bundle/Contents/Library/LaunchAgents"
cp Resources/ai.shiftone.plinth.launch.plist "$plinth_bundle/Contents/Library/LaunchAgents/"
cp Resources/Info.plist "$plinth_bundle/Contents/Info.plist"
ditto Resources/Mac "$plinth_bundle/Contents/Resources"
/usr/libexec/PlistBuddy -c 'Delete :NSHumanReadableCopyright' "$plinth_bundle/Contents/Info.plist"
/usr/libexec/PlistBuddy -c 'Set :CFBundleIdentifier ai.shiftone.plinth' "$plinth_bundle/Contents/Info.plist"
/usr/libexec/PlistBuddy -c 'Set :CFBundleShortVersionString 0.1.0' "$plinth_bundle/Contents/Info.plist"
/usr/libexec/PlistBuddy -c 'Set :CFBundleVersion 1' "$plinth_bundle/Contents/Info.plist"
python3 scripts/compile-app-intents.py "$plinth_products" "$plinth_bundle"
# Xcode owns extension packaging and its extension-safe Swift package link.
python3 scripts/create-xcode-project.py >/dev/null
plinth_share_work="$PWD/.build/local-share-extension"
xcodebuild -quiet -project Plinth.xcodeproj -scheme PlinthMacShareExtension \
	-configuration Release -destination 'generic/platform=macOS' \
	-derivedDataPath "$plinth_share_work" CODE_SIGNING_ALLOWED=NO build
mkdir -p "$plinth_bundle/Contents/PlugIns"
ditto "$plinth_share_work/Build/Products/Release/PlinthURLShare.appex" \
	"$plinth_bundle/Contents/PlugIns/PlinthURLShare.appex"
/usr/libexec/PlistBuddy -c 'Set :PlinthSharedURLAppGroup ai.shiftone.plinth.sharedURL' "$plinth_bundle/Contents/Info.plist"
python3 - "$plinth_share_work" <<'PY'
import plistlib
import sys
from pathlib import Path

work = Path(sys.argv[1])
group = {"com.apple.security.application-groups": ["ai.shiftone.plinth.sharedURL"]}
(work / "main.entitlements").write_bytes(plistlib.dumps(group))
(work / "share.entitlements").write_bytes(
    plistlib.dumps({**group, "com.apple.security.app-sandbox": True}))
PY
codesign --force --sign - --identifier ai.shiftone.plinth.ShareURL \
	--entitlements "$plinth_share_work/share.entitlements" \
	"$plinth_bundle/Contents/PlugIns/PlinthURLShare.appex"
codesign --force --sign - --identifier ai.shiftone.plinth \
	--entitlements "$plinth_share_work/main.entitlements" "$plinth_bundle"
print -r -- "$plinth_bundle"
