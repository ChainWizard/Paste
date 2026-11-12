#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEST="${1:-$ROOT/build/Local}"
mkdir -p "$DEST"
DEST="$(cd "$DEST" && pwd)"
if [[ -e "$DEST/Paste.app" ]]; then
    echo 'Destination already contains Paste.app; choose a fresh output directory.' >&2
    exit 1
fi
xcodebuild -project "$ROOT/Paste.xcodeproj" -scheme Paste -configuration Release -derivedDataPath "$ROOT/build" CODE_SIGNING_ALLOWED=NO build
BUILD_COMMIT="$(git -C "$ROOT" describe --always --dirty)"
BUILD_DATE="$(TZ=Asia/Shanghai date '+%Y-%m-%d %H:%M:%S %Z')"
ditto "$ROOT/build/Build/Products/Release/Paste.app" "$DEST/Paste.app"
/usr/libexec/PlistBuddy -c "Add :PasteBuildCommit string $BUILD_COMMIT" "$DEST/Paste.app/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Add :PasteBuildDate string $BUILD_DATE" "$DEST/Paste.app/Contents/Info.plist"
printf 'Source: %s\nCommit: %s\nBuilt: %s\n' "$ROOT" "$BUILD_COMMIT" "$BUILD_DATE" > "$DEST/BUILD-INFO.txt"
touch "$DEST/Paste.app"
codesign --force --sign - --timestamp=none --identifier local.paste.mac "$DEST/Paste.app"
codesign --verify --deep --strict --verbose=2 "$DEST/Paste.app"
ditto -c -k --sequesterRsrc --keepParent "$DEST/Paste.app" "$DEST/Paste.zip"
printf 'Local application: %s\n' "$DEST/Paste.app"
