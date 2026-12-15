# Flick

[English](README.md) · [MIT 许可](LICENSE)

<p><img src="docs/panel.png" alt="Flick" width="302"></p>

Flick 是一款在光标旁呼出的原生快捷动作面板。适用于运行 macOS 14 或更新版本的 Apple 芯片 Mac，使用 SwiftUI 和 AppKit 开发，无第三方运行时依赖。

## 核心功能

- **面板**：鼠标侧键 / 中键、双击 ⌘⌥⌃、或全局快捷键在光标处呼出；上半区是**全局动作**，下半区**跟随前台 App**（有专属页显示专属页，否则显示「通用」页）。网格不抢焦点，搜索时临时接收键盘输入，快捷键和粘贴直接落到你正在用的 App。
- **键盘**：按住 ⌥ 查看键位，按位置键（1234 / QWER / ASDF / ZXCV）直接执行；空格进入搜索，支持拼音与首字母（`jt` → 截图）；左右键移动光标，可选中和粘贴文字。上下键或 Tab、Shift-Tab 选择，回车执行。Esc 从搜索返回面板，再按一次收起。
- **组合动作**：每个动作是一串步骤，依次执行：
  打开应用 / 文件、打开网址、发送快捷键、输入文本、复制到剪贴板、询问输入、Shell、AppleScript、运行快捷指令、截屏识字（Vision OCR）、识别二维码、切换音频输出、显示提示、等待。
- **变量**：`{selection}` `{clipboard}` `{input}` `{result}` `{date}` `{time}` `{datetime}` `{finderFolder}` `{finderSelection}` `{appName}`；脚本里用 `$QP_SELECTION` 等环境变量。只有用到的变量才会被计算。
- **直接操作**：点面板图标执行，点动作库中的行编辑。起拖时保持布局，悬停在分区下沿可展开空行，拖到空格直接移动，拖到其他动作上交换位置。松手前可按 Esc 取消，删除后 6 秒内可撤销。删除后保留原位空格，位置键按格子计算。动作库按格子顺序列出已有动作，也可以把应用、文件或网址拖到动作格或动作库的添加区新建动作。面板右上角的更多菜单可新建动作、专属页或打开设置。
- **每个动作可绑定全局快捷键**，不开面板直接执行。
- **设置**：动作库顶部切换全局、通用和应用专属页。左下角可预览面板并搜索，点击预览中的动作只关闭预览。通用页控制设置和编辑窗口的外观，面板外观单独设置。
- **从 Quicker 导入**：只读读取 Quicker 社区版数据库，按全局 / 通用 / App 专属页导入能 1:1 转换的动作，保留原图标；OCR、二维码、切换音频、发送时间、Bing 搜索等内置模板会映射为 Flick 的原生能力。
- **URL Scheme**：`flick://panel`、`flick://search`、`flick://settings`、`flick://run?name=截图`，可接入快捷指令、Raycast、脚本。原有的 `quickpad://` 链接继续生效。

## 构建与安装

安装支持 Swift 6 的 Xcode 和 [XcodeGen](https://github.com/yonaskolb/XcodeGen)。首次试用建议只构建，打开 `build/Flick.app`。使用安装脚本前先退出试用副本，脚本将备份并替换已有安装。

```bash
./scripts/install.sh        # 构建 Release、签名、替换 /Applications/Flick.app 并重启
./scripts/build-app.sh      # 只构建到 build/Flick.app
swift scripts/make-icon.swift .   # 重新生成 Resources/AppIcon.icns
```

默认使用临时签名，重新构建后可能需要重新授权。可设置环境变量 `QUICKPAD_SIGN_IDENTITY` 指定自己的签名身份。

在「Flick 设置 → 触发方式」点击「录制鼠标键」，将光标停在设置窗口内并按侧键或中键。全局呼出需辅助功能权限。点击「前往开启」，在系统设置中允许 Flick。授权后自动检测，若仍显示监听未启动，可点「重新启动监听」。

## 权限与安全

- 截屏识字、二维码识别需要屏幕录制权限。访达集成和 AppleScript 可能需要自动化权限。
- 配置以明文存储，请勿写入密钥。导入前检查动作内容，脚本以当前用户身份运行，网页动作可能将选中文字等变量发送到目标网站。
- **外部链接每次运行动作都需要确认。** `flick://run?name=…` 和 `quickpad://run?name=…` 必须唯一匹配一个动作。核对动作名和步骤类型后，选择「仅运行一次」才会执行，默认取消。面板、搜索和设置链接仍可直接打开界面。

## 测试

请在已解锁的图形桌面运行，窗口焦点测试需要激活应用。

```bash
xcodegen generate
xcodebuild -project QuickPad.xcodeproj -scheme QuickPad -destination 'platform=macOS' test

# 额外渲染界面截图到指定目录用于视觉检查
TEST_RUNNER_QUICKPAD_SNAPSHOT_DIR="$PWD/build/screens" xcodebuild -project QuickPad.xcodeproj -scheme QuickPad -destination 'platform=macOS' test
```

## 配置

`~/Library/Application Support/QuickPad/config.json`（纯文本，外部修改保存后自动生效），自定义图标与导入的图标在同目录 `icons/`。

## 目录

```
Sources/
  Models/    配置、动作 / 步骤、变量、拼音搜索、旧配置迁移
  Engine/    InputMonitor（全局事件监听）、ActionRunner（步骤执行）、ActionFactory（拖放建动作）
  Services/  键盘与剪贴板、脚本、屏幕识别、音频设备、App 列表、图标缓存、Quicker 导入
  UI/        Panel（悬浮面板）、Editor（动作编辑器）、Settings（设置）、Components（共享组件与设计语言）
```
