<p align="center">
  <img src="Website/favicon.svg" width="88" alt="">
</p>

<h1 align="center">Paste</h1>

<p align="center">
  <strong>Your next copy shouldn’t erase your last one.</strong><br>
  A native, local-first clipboard manager for macOS.
</p>

<p align="center">
  <a href="https://patrickstar-developer.github.io/Paste/">Website</a> ·
  <a href="https://github.com/patrickstar-developer/Paste/releases/latest/download/Paste-macOS.zip">Download for macOS</a> ·
  <a href="#get-started">Get started</a> ·
  <a href="#keyboard-shortcuts">Keyboard shortcuts</a> ·
  <a href="#privacy-and-storage">Privacy</a> ·
  <a href="#contributing">Contributing</a>
</p>

Copy a link, a screenshot, and a build command. When you need the link again, press **⌘R**, type part of the address, and press **Return** to paste it back into the app you were using.

Paste lives in the menu bar. Its history opens as a row of cards at the top or bottom of your screen, with the source app, a preview, and the time you copied each item.

<p align="center">
  <img src="Design/NativePreviews/recognition-cards-en.png" width="780" alt="Paste cards showing syntax-highlighted JSON, a Swift function, and a dark blue color swatch with its hex value">
</p>

## What you can do with Paste

- **Remember which app you copied it from?** Filter by app, date, or content type. Browse images and file references alongside links, plain text, and rich text. Press Space to inspect the full item.
- **Keep a project within reach.** Drag snippets onto a pinboard, or create a Smart Pinboard that automatically collects links from a domain like `developer.apple.com`. Favorite the items you want to keep. Drag a pinboard tab to either side of another tab and release at the insertion line. Paste remembers the order of your manual and smart pinboards across restarts. Built-in tabs stay in place.
- **Reuse a command you only run once a month.** The Commands tab picks out common Git, Go, Rust, Docker, and shell commands from any app you allow. Syntax highlighting makes flags and arguments easier to check before you paste.
- **Inspect data without changing it.** Expand minified JSON, preview a color, or copy it as HEX, RGB, or HSL. Regular copy preserves the original text.

## Get started

Paste runs on **macOS 14 or later**. [Download the latest release](https://github.com/patrickstar-developer/Paste/releases/latest/download/Paste-macOS.zip) for Apple Silicon and Intel. Unzip it and move Paste.app to Applications. Check the [release notes](https://github.com/patrickstar-developer/Paste/releases/latest) for signing and Apple notarization details. macOS may block versions through 0.1.1, which were not notarized.

To build it from source, use **Xcode 26**. The app uses SwiftUI and AppKit with no third-party dependencies.

```sh
git clone https://github.com/patrickstar-developer/Paste.git
cd Paste
open Paste.xcodeproj
```

Select the **Paste** scheme, choose **My Mac**, and click **Run** in Xcode. Finish the welcome guide, copy a few items, then press **⌘R** to open your history.

**Direct paste is optional.** Request Accessibility access from **Paste → Settings → General** to let Paste send a paste command to your previous app. Without access, Paste copies the selected item so you can paste it yourself with **⌘V**.

<details>
<summary>Build a local app from Terminal</summary>

From the repository root, run the packaging script with a fresh output directory.

```sh
./Scripts/package-local.sh build/Local
open build/Local/Paste.app
```

The script produces an ad hoc signed app and ZIP for local use. This build is not notarized and does not connect to iCloud.

</details>

## Keyboard shortcuts

| Default | Action |
| --- | --- |
| **⌘R** | Show or hide Paste |
| **⌘F** | Search, or press again to clear the search |
| **← / →** | Select a card |
| **⌘← / ⌘→** | Switch tabs |
| **Space** | Preview the selected item |
| **Return** | Paste the selection |
| **⇧Return** | Paste as plain text |
| **⌘1–9** | Pick one of the first nine results |
| **⌘C** | Copy the selection and close the panel |
| **⌘S** | Add to or remove from Favorites |
| **Esc** | Close the preview or panel |

The global **⌘R** shortcut can take precedence over Reload in browsers or Run in Xcode. Change or disable it in **Settings → Keyboard Shortcuts**. Upgrading preserves explicitly saved shortcuts.

## Privacy and storage

Paste saves history in `~/Library/Application Support/Paste/`. Search and content recognition run on your Mac. Paste recognizes commands from copied text and never runs them or reads your shell history.

- **Control capture.** Pause recording from the menu bar or exclude apps in Privacy settings. Link previews are off by default. Enabling them allows Paste to contact the linked sites.
- **Choose what stays.** Ordinary history defaults to 30 days and commands to 365 days. Both share the item and storage limits. Favorites and manually pinned items are protected from automatic cleanup. Adjust limits in **Settings → General → Advanced Storage Settings**.
- **Keep your files in place.** Paste stores file references. Removing a clip leaves the original file intact.
- **Use iCloud on a configured build.** Sync requires Apple signing and a CloudKit container. On configured builds, sync is on by default for new eligible items, including commands. Older history requires an explicit merge. File paths stay local. See the [iCloud setup guide](Docs/ICLOUD_SYNC_SETUP.md).

## Contributing

Paste supports English, Simplified Chinese, Japanese, Korean, and Arabic, including right-to-left layouts. Contributions to command recognition, translations, and keyboard accessibility are welcome.

Run `swift test` for the core test suite. For a bug report, include your macOS version, the steps to reproduce it, and a minimal example using **sample data**. Please leave real clipboard history, credentials, and private URLs out of reports.

Project notes are currently in Chinese. Explore the [roadmap](DEVELOPMENT_TASKS.md), [content recognition rules](Docs/CONTENT_RECOGNITION.md), [interface guidelines](Design/UI_DESIGN.md), and [manual test guide](Docs/MANUAL_ACCEPTANCE.md).

## License

Paste is licensed under the [MIT License](LICENSE).
