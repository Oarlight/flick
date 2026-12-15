import Carbon.HIToolbox
import Foundation

/// Flat, UI-facing list of step types. Adding a new capability = add a StepKind case + one entry here.
public enum StepType: String, CaseIterable, Identifiable, Sendable {
    case open, openURL, hotkey, pasteText, copyText, askInput
    case shell, appleScript, runShortcut
    case screenOCR, scanQRCode, audioOutput, showToast, delay

    public var id: String { rawValue }

    public enum Category: String, CaseIterable, Sendable {
        case launch = "打开"
        case keyboard = "键盘与文本"
        case tools = "系统工具"
        case script = "脚本与自动化"
        case flow = "流程"

        public var types: [StepType] { StepType.allCases.filter { $0.category == self } }
    }

    public var category: Category {
        switch self {
        case .open, .openURL: return .launch
        case .hotkey, .pasteText, .copyText: return .keyboard
        case .screenOCR, .scanQRCode, .audioOutput: return .tools
        case .shell, .appleScript, .runShortcut: return .script
        case .askInput, .showToast, .delay: return .flow
        }
    }

    public var title: String {
        switch self {
        case .open: return "打开应用 / 文件"
        case .openURL: return "打开网址"
        case .hotkey: return "发送快捷键"
        case .pasteText: return "输入文本"
        case .copyText: return "复制到剪贴板"
        case .askInput: return "询问输入"
        case .shell: return "Shell 脚本"
        case .appleScript: return "AppleScript"
        case .runShortcut: return "运行快捷指令"
        case .screenOCR: return "截屏识字 (OCR)"
        case .scanQRCode: return "识别二维码"
        case .audioOutput: return "切换音频输出"
        case .showToast: return "显示提示"
        case .delay: return "等待"
        }
    }

    public var symbol: String {
        switch self {
        case .open: return "app.badge"
        case .openURL: return "safari"
        case .hotkey: return "command"
        case .pasteText: return "character.cursor.ibeam"
        case .copyText: return "doc.on.clipboard"
        case .askInput: return "text.bubble"
        case .shell: return "terminal"
        case .appleScript: return "applescript"
        case .runShortcut: return "square.2.layers.3d"
        case .screenOCR: return "text.viewfinder"
        case .scanQRCode: return "qrcode.viewfinder"
        case .audioOutput: return "hifispeaker.2"
        case .showToast: return "bell.badge"
        case .delay: return "hourglass"
        }
    }

    public var color: BadgeColor {
        switch self {
        case .open: return .graphite
        case .openURL: return .indigo
        case .hotkey: return .blue
        case .pasteText: return .orange
        case .copyText: return .yellow
        case .askInput: return .pink
        case .shell: return .graphite
        case .appleScript: return .purple
        case .runShortcut: return .pink
        case .screenOCR: return .teal
        case .scanQRCode: return .green
        case .audioOutput: return .purple
        case .showToast: return .red
        case .delay: return .graphite
        }
    }

    public var hint: String {
        switch self {
        case .open: return "启动或切换到应用，也可打开任意文件 / 文件夹"
        case .openURL: return "网址或 URL Scheme，可插入 {selection} 等变量"
        case .hotkey: return "向当前前台应用发送组合键"
        case .pasteText: return "把文本粘贴到当前输入位置，支持变量"
        case .copyText: return "把文本写入剪贴板，支持变量"
        case .askInput: return "弹出输入框，结果存入 {input}"
        case .shell: return "zsh 执行，输出存入 {result}；变量以 $QP_SELECTION 等环境变量提供"
        case .appleScript: return "osascript 执行，输出存入 {result}"
        case .runShortcut: return "运行 macOS「快捷指令」App 中的指令"
        case .screenOCR: return "框选区域，Apple Vision 识别文字并复制"
        case .scanQRCode: return "框选区域，识别二维码内容并复制"
        case .audioOutput: return "在光标处弹出音频输出设备菜单"
        case .showToast: return "在屏幕顶部显示一条轻提示"
        case .delay: return "等待一段时间再执行下一步"
        }
    }

    public func makeDefault() -> StepKind {
        switch self {
        case .open: return .open(path: "")
        case .openURL: return .openURL(url: "https://")
        case .hotkey: return .hotkey(spec: HotkeySpec(keyCode: UInt16(kVK_ANSI_A), modifiers: [.command, .shift]))
        case .pasteText: return .pasteText(text: "", pressReturn: false)
        case .copyText: return .copyText(text: "{selection}")
        case .askInput: return .askInput(prompt: "请输入", defaultValue: "{selection}")
        case .shell: return .shell(script: "")
        case .appleScript: return .appleScript(script: "")
        case .runShortcut: return .runShortcut(name: "")
        case .screenOCR: return .screenOCR
        case .scanQRCode: return .scanQRCode
        case .audioOutput: return .audioOutput
        case .showToast: return .showToast(text: "完成")
        case .delay: return .delay(milliseconds: 300)
        }
    }
}

public extension StepKind {
    var type: StepType {
        switch self {
        case .open: return .open
        case .openURL: return .openURL
        case .hotkey: return .hotkey
        case .pasteText: return .pasteText
        case .copyText: return .copyText
        case .askInput: return .askInput
        case .shell: return .shell
        case .appleScript: return .appleScript
        case .runShortcut: return .runShortcut
        case .screenOCR: return .screenOCR
        case .scanQRCode: return .scanQRCode
        case .audioOutput: return .audioOutput
        case .showToast: return .showToast
        case .delay: return .delay
        }
    }

    var summary: String {
        switch self {
        case .open(let path):
            return path.isEmpty ? "未选择应用" : "打开 " + ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        case .openURL(let url): return url
        case .hotkey(let spec): return "快捷键 " + spec.displayText
        case .pasteText(let text, _): return "输入「\(text.prefix(24))」"
        case .copyText(let text): return "复制「\(text.prefix(24))」"
        case .askInput(let prompt, _): return "询问：\(prompt)"
        case .shell(let script): return "Shell：" + (script.split(separator: "\n").first.map(String.init) ?? "")
        case .appleScript: return "AppleScript"
        case .runShortcut(let name): return "快捷指令「\(name)」"
        case .screenOCR: return "框选区域识别文字"
        case .scanQRCode: return "框选区域识别二维码"
        case .audioOutput: return "切换音频输出设备"
        case .showToast(let text): return "提示「\(text)」"
        case .delay(let ms): return "等待 \(ms) 毫秒"
        }
    }

    /// Hotkeys/paste need the panel fully gone before they fire; launch-type steps don't.
    var needsPanelHiddenFirst: Bool {
        switch self {
        case .hotkey, .pasteText, .screenOCR, .scanQRCode: return true
        default: return false
        }
    }
}
