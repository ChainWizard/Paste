#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEST="${1:-$ROOT/build/Local}"
mkdir -p "$DEST"
DEST="$(cd "$DEST" && pwd)"
xcodebuild -project "$ROOT/Paste.xcodeproj" -scheme Paste -configuration Release -derivedDataPath "$ROOT/build" CODE_SIGNING_ALLOWED=NO build
if [[ -e "$DEST/Paste.app" ]]; then
    echo 'Destination already contains Paste.app; choose a fresh output directory.' >&2
    exit 1
fi
ditto "$ROOT/build/Build/Products/Release/Paste.app" "$DEST/Paste.app"
codesign --force --sign - --timestamp=none --identifier local.paste.mac "$DEST/Paste.app"
codesign --verify --deep --strict --verbose=2 "$DEST/Paste.app"
ditto -c -k --sequesterRsrc --keepParent "$DEST/Paste.app" "$DEST/Paste.zip"
printf 'Local application: %s\n' "$DEST/Paste.app"
