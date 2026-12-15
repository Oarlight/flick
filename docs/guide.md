# Flick developer guide

[Back to Flick](../README.md) · [中文指南](guide.zh-CN.md)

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
