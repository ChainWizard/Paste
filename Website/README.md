# Paste website

GitHub Pages serves [the website](https://chainwizard.github.io/Paste/) from
the Pages workflow. Changes to Website on main deploy automatically. Only the
HTML, CSS, JavaScript, favicon and two illustrations are published.

## Publish a new Mac release

1. Update the app version and run `./Scripts/package-website.sh` from a clean
   checkout on a Mac with Xcode. To reuse a package from `package-local.sh`,
   pass the directory containing `Paste.zip` as the first argument.
2. Tag the source commit used for the build. Upload **`Website/downloads/Paste-macOS.zip`**
   to that tag's GitHub Release. Keep the exact asset name on every release.
   The local script uses ad hoc signing. Disclose signing and notarization
   status in the release notes and keep the website notice up to date.
3. Publish as the latest stable release. Verify the
   [direct download](https://github.com/ChainWizard/Paste/releases/latest/download/Paste-macOS.zip)
   against the local SHA-256. The link works without JavaScript. Version, size
   and checksum are optional metadata from the GitHub API.

For offline testing, extract `build/Paste-Website.zip`. That bundle uses the
packaged ZIP and local metadata. Keep build products out of Git and Pages.
