<h1 align="center">Flick</h1>
<p align="center"><strong>Press a mouse button. Your Mac shortcuts appear at the pointer.</strong></p>
<p align="center">
  <a href="https://github.com/Oarlight/flick/releases/latest">Download for Mac</a> ·
  <a href="README.zh-CN.md">简体中文</a> ·
  <a href="docs/guide.md">Build &amp; permissions</a> ·
  <a href="LICENSE">MIT</a>
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/panel-dark.png">
    <img src="docs/panel.png" width="302" alt="General panel with time, QR scanning and plain-text paste in the bottom row">
  </picture>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/panel-finder-dark.png">
    <img src="docs/panel-finder.png" width="302" alt="Finder panel with Copy Path, Open in Terminal and New Text File below the same global actions">
  </picture>
</p>
<p align="center"><em>Switch from a browser to Finder. Screenshot stays put. Copy Path appears below.</em></p>

## One button, different jobs

Copy a paragraph from a web page. In your chat app, press your mouse’s side button and choose **Paste as Plain Text**. The words land in the conversation without the original fonts or colors.

Now select a file in Finder and press the same button. **Copy Path** is right there. So is **Open in Terminal** for the current folder.

Keep everyday actions in the top grid. Give each app its own lower grid, or let it use the shared one. Drag actions where you want them and leave gaps wherever you like.

## Get started

**Apple silicon · macOS 14 or later · Simplified Chinese interface**

1. [Download the ZIP](https://github.com/Oarlight/flick/releases/latest), unzip it and move Flick to Applications. Launch it and look for the lightning bolt in the menu bar.
2. Open **Settings → Triggers** and allow Accessibility access for global input. Pick a side button, the middle button or a keyboard shortcut.
3. Select a file in Finder, open Flick and try **Copy Path**. To explore without executing anything, choose **Preview Panel** in settings.

The current build is ad-hoc signed and has not been notarized by Apple. macOS may block it. You can also [build from source](docs/guide.md).

## A few tricks

- **Copy text from a picture.** Choose **OCR** and drag to select the text. Flick copies the recognized text to your clipboard. This requires screen recording permission.
- **Find a missing action.** Press Space in the panel and type `ocr` to find the text recognition action. Hold Option in the grid to reveal position keys.
- **Combine steps.** Follow OCR with an Open URL step and insert `{result}` into a search URL. Running this action sends the recognized text to that site.

Flick is built with SwiftUI and AppKit. Your configuration stays on your Mac. [Read about permissions and script safety](docs/guide.md).

## Help shape Flick

Which app deserves its own grid? [Share your layout or report a bug](https://github.com/Oarlight/flick/issues). For bugs, include your macOS version, trigger and steps to reproduce. Please redact private details from screenshots.

This project is not affiliated with the commercial app of the same name at getflick.dev.

Thanks to the [LINUX DO](https://linux.do) community for its support and feedback.
