# Paste website

From the repository root on a Mac with Xcode, run `./Scripts/package-website.sh`.
This builds the Release app and stages its ZIP and version metadata in
`Website/downloads/`. To reuse an existing local package, pass the directory
containing `Paste.zip`, for example `./Scripts/package-website.sh build/Local`.

Open `Website/index.html` directly or serve the entire `Website/` directory.
The download links use relative paths. Include both `downloads/release.js` and
the matching ZIP in the deployed folder. They are generated locally and
excluded from Git. A checkout without these files shows build instructions.

The local package uses an ad hoc signature. For public distribution, prepare
a Developer ID signed and notarized app, verify the archive, and update the
signing notice in both languages. Do not publish the build directory or
`BUILD-INFO.txt`.

The script also creates `build/Paste-Website.zip`. Extract it at the static
site root to serve just the current version and its required assets.
