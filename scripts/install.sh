#!/usr/bin/env bash
# Install the signed bundle, retaining the prior application outside Launch Services.
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"
if [[ "${1:-}" != --built ]]; then ./scripts/build-app.sh; fi
src="$ROOT_DIR/build/Flick.app"
dst=/Applications/Flick.app
legacy=/Applications/QuickPad.app
id=com.nidhogg.quickpad
verify() {
  [[ ! -L "$1" && -d "$1" && "$(plutil -extract CFBundleIdentifier raw "$1/Contents/Info.plist")" == "$id" ]] &&
    codesign --verify --deep --strict "$1"
}
verify "$src" || exit 1
if [[ -e "$dst" && -e "$legacy" ]]; then echo '同时检测到两个安装版本，请先核实。' >&2; exit 1; fi
previous="$dst"
if [[ -e "$legacy" ]]; then previous="$legacy"; fi
[[ ! -L "$previous" && ! -L "$dst" && ! -L "$legacy" ]] || exit 1
stage=$(mktemp -d /Applications/.Flick-install.XXXXXXXX)
ditto "$src" "$stage/Flick.app"
verify "$stage/Flick.app" || exit 1
if [[ -e "$previous" ]]; then
  verify "$previous" || exit 1
  backup=$(mktemp -d "$ROOT_DIR/build/.rollback.XXXXXXXX")
  ditto -c -k --keepParent "$previous" "$backup/previous.zip"
  unzip -tq "$backup/previous.zip"
  echo "恢复包 $backup/previous.zip"
  swift - "$previous" <<'SWIFT'
import AppKit
let apps = NSRunningApplication.runningApplications(withBundleIdentifier: "com.nidhogg.quickpad")
if apps.isEmpty { exit(0) }
guard apps.count == 1, let app = apps.first, app.bundleURL?.path == CommandLine.arguments[1],
      let windows = CGWindowListCopyWindowInfo(.optionAll, kCGNullWindowID) as? [[String: Any]] else { exit(1) }
for w in windows where w["kCGWindowOwnerPID"] as? Int32 == app.processIdentifier {
    guard let size = w["kCGWindowBounds"] as? [String: CGFloat] else { exit(1) }
    if (size["Width"] ?? 0) > 180, (size["Height"] ?? 0) > 70,
       !["QuickPad 设置", "Flick 设置"].contains(w["kCGWindowName"] as? String ?? ""),
       w["kCGWindowIsOnscreen"] as? Bool == true {
        print("请先关闭正在使用的窗口，再安装 Flick。")
        exit(1)
    }
}
guard app.terminate() else { exit(1) }
let limit = Date().addingTimeInterval(10)
while !app.isTerminated && Date() < limit { RunLoop.current.run(until: Date().addingTimeInterval(0.1)) }
if !app.isTerminated { exit(1) }
SWIFT
  mv "$previous" "$stage/previous.bundle"
fi
if ! mv "$stage/Flick.app" "$dst" || ! verify "$dst" || ! open -a "$dst" 'flick://settings'; then
  if [[ -d "$dst" && ! -e "$stage/Flick.app" ]]; then mv "$dst" "$stage/failed.bundle"; fi
  if [[ -d "$stage/previous.bundle" ]]; then mv "$stage/previous.bundle" "$previous"; open "$previous"; fi
  exit 1
fi
if [[ -d "$stage/previous.bundle" ]]; then mv "$stage/previous.bundle" "$backup/previous.bundle"; fi
rmdir "$stage"
echo "已启动 $dst"
