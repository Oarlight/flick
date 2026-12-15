# Flick

[简体中文](README.zh-CN.md) · [MIT](LICENSE)

<p><img src="docs/panel.png" alt="Flick" width="302"></p>

A native action panel for Apple silicon Macs running macOS 14 or later. Press a mouse button to open Flick at the pointer. Your global actions stay in place while the lower grid follows the app you're using.

Built with SwiftUI and AppKit. No third-party runtime dependencies. The interface is currently in Simplified Chinese.

## Try it

1. Open **触发方式** in settings to choose a mouse button or keyboard shortcut. Allow Flick in **System Settings → Privacy & Security → Accessibility** for global input.
2. Open the panel. Click an action, or hold **⌥** to see position keys. Drag to an empty slot to move, or onto another action to swap. Press **Esc** before dropping to cancel.
3. Press **Space**, type `jt` to find **截图** (screenshot), and use **↑/↓** to select a result. **Return** runs it. **Esc** returns to the grid, then closes it.
4. In **动作库**, create a sequence of steps or bind a global hotkey. **预览面板** lets you explore the layout without running actions.

Actions can launch apps, send keystrokes, paste text, run scripts or Shortcuts, recognize text and QR codes, and switch audio devices. The Finder page includes actions for copying paths and opening Terminal in the current folder.

## Build from source

Install Xcode with Swift 6 support and [XcodeGen](https://github.com/yonaskolb/XcodeGen). The Xcode project is generated locally.

```sh
git clone https://github.com/Oarlight/flick.git
cd flick
./scripts/build-app.sh
open build/Flick.app
```

The default build uses ad-hoc signing. Set `QUICKPAD_SIGN_IDENTITY` to your own signing identity for a stable local signature. macOS may require renewed permissions after a rebuild. The optional `./scripts/install.sh --built` backs up and replaces an existing installation under `/Applications` and launches Flick. Quit any test copy first.

## Permissions and trust

- Screen capture is used for OCR and QR scanning. Finder integration and AppleScript may need Automation access.
- Settings and actions are stored as plain text in `~/Library/Application Support/QuickPad/config.json`. The old folder name and bundle ID are retained for compatibility. Keep secrets out of this file.
- Review actions before importing them. Scripts run as your user. Website actions can transmit selected text or other variables to their destination.
- **External action links require confirmation every time.** Both `flick://run?name=…` and `quickpad://run?name=…` require one unique action name. Review the action and its step types before choosing **仅运行一次** (Run once). Cancel is the default. Links to `flick://panel`, `flick://search` and `flick://settings` open the interface directly.

## Test

Run in an unlocked graphical session so window-focus tests can activate the app.

```sh
xcodegen generate
TEST_RUNNER_QUICKPAD_SNAPSHOT_DIR="$PWD/build/screens" \
  xcodebuild -project QuickPad.xcodeproj -scheme QuickPad -destination 'platform=macOS,arch=arm64' test
```
