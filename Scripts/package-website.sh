#!/bin/bash
# Build the app or stage an existing package-local.sh output directory.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
if [[ $# == 0 ]]; then
    mkdir -p "$root/build"
    package="$(mktemp -d "$root/build/WebRelease.XXXXXX")"
    "$root/Scripts/package-local.sh" "$package"
else
    package="$1"
fi

# Validate the archive visitors will actually receive.
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
ditto -x -k "$package/Paste.zip" "$scratch"
app="$scratch/Paste.app"
codesign --verify --deep --strict "$app"
lipo "$app/Contents/MacOS/Paste" -verify_arch arm64 x86_64
version="$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")"
minimum="$(plutil -extract LSMinimumSystemVersion raw "$app/Contents/Info.plist")"
[[ "$version" =~ ^[0-9]+(\.[0-9]+)*$ && "$minimum" =~ ^[0-9]+(\.[0-9]+)*$ ]]
dest="$root/Website/downloads"
mkdir -p "$dest"
name="Paste-$version-macOS.zip"
cp "$package/Paste.zip" "$dest/$name"
hash="$(shasum -a 256 "$dest/$name" | awk '{print $1}')"
bytes="$(stat -f %z "$dest/$name")"
printf 'window.pasteRelease = { version: "%s", minimum: "%s", file: "%s", bytes: %s, sha256: "%s" };\n' \
    "$version" "$minimum" "$name" "$bytes" "$hash" > "$dest/release.js"
echo "Ready: $dest/$name"

# Keep the deployment bundle independent of old releases and local build metadata.
mkdir -p "$root/build"
(
    cd "$root/Website"
    zip -q -X "$scratch/Paste-Website.zip" index.html styles.css app.js favicon.svg \
        assets/dawn.svg assets/lake.svg downloads/release.js "downloads/$name"
)
mv "$scratch/Paste-Website.zip" "$root/build/Paste-Website.zip"
echo "Static site: $root/build/Paste-Website.zip"
