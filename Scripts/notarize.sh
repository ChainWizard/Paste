#!/bin/bash
# Build the direct-download archive. Credentials stay in the macOS keychain.
set -euo pipefail
if [[ $# != 3 || -z "$1" || -z "$2" || -z "$3" ]]; then
    echo 'Usage: notarize.sh "Developer ID Application: … (TEAMID)" keychain-profile new-output-directory' >&2
    exit 2
fi
identity="$1"
profile="$2"
dest="$3"
[[ "$identity" == 'Developer ID Application: '* ]] || { echo 'Developer ID Application required' >&2; exit 2; }
root="$(cd "$(dirname "$0")/.." && pwd)"
[[ -z "$(git -C "$root" status --porcelain)" ]] || { echo 'Commit or set aside changes before building.' >&2; exit 1; }
commit="$(git -C "$root" rev-parse HEAD)"
mkdir -p "$(dirname "$dest")"
mkdir "$dest"
dest="$(cd "$dest" && pwd)"
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
xcodebuild -quiet -project "$root/Paste.xcodeproj" -scheme Paste -configuration Release \
    -derivedDataPath "$scratch/build" CODE_SIGNING_ALLOWED=NO ONLY_ACTIVE_ARCH=NO \
    ARCHS='arm64 x86_64' build
[[ "$(git -C "$root" rev-parse HEAD)" == "$commit" && -z "$(git -C "$root" status --porcelain)" ]] || {
    echo 'Source changed during build.' >&2; exit 1;
}
app="$dest/Paste.app"
ditto "$scratch/build/Build/Products/Release/Paste.app" "$app"
plist="$app/Contents/Info.plist"
version="$(plutil -extract CFBundleShortVersionString raw "$plist")"
build="$(plutil -extract CFBundleVersion raw "$plist")"
plutil -insert PasteBuildCommit -string "$(git -C "$root" rev-parse --short HEAD)" "$plist"
plutil -insert PasteBuildDate -string "$(date -u '+%Y-%m-%d %H:%M:%S UTC')" "$plist"
lipo "$app/Contents/MacOS/Paste" -verify_arch arm64 x86_64
codesign --force --options runtime --timestamp --sign "$identity" "$app"
codesign --verify --deep --strict --verbose=2 "$app"
codesign -dv --verbose=4 "$app" 2> "$dest/signature.txt"
grep -Fx "Authority=$identity" "$dest/signature.txt"
grep '^Timestamp=' "$dest/signature.txt"
grep 'flags=.*runtime' "$dest/signature.txt"
printf 'Version: %s (%s)\nSource: %s\n' "$version" "$build" "$commit" > "$dest/BUILD-INFO.txt"
ditto -c -k --sequesterRsrc --keepParent "$app" "$scratch/submission.zip"
xcrun notarytool submit "$scratch/submission.zip" --keychain-profile "$profile" \
    --output-format json > "$dest/submission.json"
id="$(plutil -extract id raw "$dest/submission.json")"
echo "Apple submission $id"
xcrun notarytool wait "$id" --keychain-profile "$profile" --timeout 30m --output-format json > "$dest/status.json"
status="$(plutil -extract status raw "$dest/status.json")"
if [[ "$status" != Accepted ]]; then
    echo "Apple returned $status. See notarization-log.json." >&2
    xcrun notarytool log "$id" --keychain-profile "$profile" "$dest/notarization-log.json"
    exit 1
fi
xcrun stapler staple "$app"
xcrun stapler validate "$app"
ditto -c -k --sequesterRsrc --keepParent "$app" "$scratch/Paste-macOS.zip"
ditto -x -k "$scratch/Paste-macOS.zip" "$scratch/unpacked"
verified="$scratch/unpacked/Paste.app"
codesign --verify --deep --strict --verbose=2 "$verified"
xcrun stapler validate "$verified"
spctl --assess --type execute --verbose=4 "$verified"
mv "$scratch/Paste-macOS.zip" "$dest/"
cd "$dest"
shasum -a 256 Paste-macOS.zip > SHA256SUMS
cat SHA256SUMS
echo "Verified $dest/Paste-macOS.zip"
