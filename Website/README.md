# Paste website

GitHub Pages serves [the website](https://patrickstar-developer.github.io/Paste/) from
the Pages workflow. Changes to Website on main deploy automatically. Only the
HTML, CSS, JavaScript, favicon and two illustrations are published.

## Publish a new Mac release

The download buttons always use the latest GitHub Release asset named
`Paste-macOS.zip`. Upload the verified archive unchanged. The existing
**Publish macOS release** Action and `package-local.sh` produce ad hoc builds
and cannot publish a notarized binary from your Mac.

1. Bump the marketing version and build number in both target configurations.
   Commit the changes and check that the working tree is clean.
2. On a Mac with Xcode, a Developer ID Application certificate and its private
   key, use an existing notarytool keychain profile. From the repository root,
   run the following with your signing identity, profile name and a new folder.

   ```sh
   ./Scripts/notarize.sh "$DEVELOPER_ID" "$NOTARY_PROFILE" build/DirectRelease
   ```

   The script submits only the signed app to Apple. It staples the ticket to
   the app, creates a fresh ZIP, and verifies the extracted app with codesign,
   stapler and Gatekeeper. Keep the submission ID and status JSON for your
   records. If the wait times out, check the existing submission with
   `xcrun notarytool info "$ID" --keychain-profile "$NOTARY_PROFILE"`.
3. After approval, push the exact commit in `BUILD-INFO.txt` and tag that
   commit with the matching version. Create a GitHub Release for the tag.
   Upload `Paste-macOS.zip` and `SHA256SUMS`, include signing and notarization
   status in the notes, and mark the release as latest. Do not run the ad hoc
   workflow for the same tag.
4. Download the [live ZIP](https://github.com/patrickstar-developer/Paste/releases/latest/download/Paste-macOS.zip)
   into an empty folder and compare its SHA-256 with the original. Check
   the Pages deployment and website download button after publishing.

For offline testing, extract `build/Paste-Website.zip`. That bundle uses the
packaged ZIP and local metadata. Keep build products out of Git and Pages.
