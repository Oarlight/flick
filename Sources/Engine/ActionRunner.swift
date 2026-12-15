import AppKit
import OSLog

/// Where and for whom an action runs.
public struct RunContext {
    public var anchor: CGPoint
    public var targetApp: NSRunningApplication?

    public init(anchor: CGPoint = NSEvent.mouseLocation, targetApp: NSRunningApplication? = NSWorkspace.shared.frontmostApplication) {
        self.anchor = anchor
        self.targetApp = targetApp
    }
}

/// Executes an action's steps in order. Variables are resolved lazily, once per run,
/// so `{selection}` only touches the clipboard when an action actually uses it.
@MainActor
public final class ActionRunner {
    private let logger = Logger(subsystem: "com.nidhogg.quickpad", category: "ActionRunner")
    private var running: Task<Void, Never>?

    public init() {}

    /// Actions run one after another: a paste must finish (and restore the clipboard)
    /// before the next action may touch the clipboard or send keys.
    public func run(_ action: QuickAction, context: RunContext = RunContext()) {
        let previous = running
        running = Task { [weak self] in
            await previous?.value
            await self?.execute(action, context: context)
        }
    }

    private func execute(_ action: QuickAction, context: RunContext) async {
        guard !action.steps.isEmpty else {
            HUDToastController.shared.show(icon: "questionmark.circle", message: "「\(action.title)」还没有步骤")
            return
        }
        // Triggered while QuickPad itself is frontmost (menu bar, URL scheme): give focus back first
        // so keystrokes and pastes reach the user's app.
        if let target = context.targetApp ?? FrontAppTracker.shared.lastExternalApp,
           NSWorkspace.shared.frontmostApplication?.processIdentifier == ProcessInfo.processInfo.processIdentifier {
            target.activate()
            try? await Task.sleep(for: .milliseconds(150))
        }
        let vars = VariableResolver(context: context)
        for step in action.steps {
            if Task.isCancelled { return }
            let ok = await perform(step.kind, vars: vars, context: context)
            if !ok {
                logger.info("Action \(action.title, privacy: .public) stopped at step \(step.kind.type.rawValue, privacy: .public)")
                return
            }
        }
    }

    /// Returns false to stop the remaining steps (user cancelled or step failed).
    private func perform(_ kind: StepKind, vars: VariableResolver, context: RunContext) async -> Bool {
        switch kind {
        case .open(let path):
            return open(path: path)

        case .openURL(let template):
            let raw = await vars.expand(template, urlEncode: true).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !raw.isEmpty else { return false }
            let normalized = raw.contains(":") ? raw : "https://\(raw)"
            guard let url = URL(string: normalized) else {
                HUDToastController.shared.show(icon: "link", message: "无效网址", style: .error)
                return false
            }
            NSWorkspace.shared.open(url)
            return true

        case .hotkey(let spec):
            KeyboardBridge.send(spec)
            try? await Task.sleep(for: .milliseconds(40))
            return true

        case .pasteText(let template, let pressReturn):
            let text = await vars.expand(template)
            guard !text.isEmpty else {
                HUDToastController.shared.show(icon: "character.cursor.ibeam", message: "没有可输入的内容")
                return false
            }
            await KeyboardBridge.paste(text, pressReturn: pressReturn)
            return true

        case .copyText(let template):
            let text = await vars.expand(template)
            guard !text.isEmpty else {
                HUDToastController.shared.show(icon: "doc.on.clipboard", message: "没有可复制的内容")
                return false
            }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            HUDToastController.shared.show(icon: "checkmark.circle.fill", message: "已复制 \(text.count) 字", style: .success)
            return true

        case .askInput(let prompt, let defaultTemplate):
            let initial = await vars.expand(defaultTemplate)
            let value = await InputPromptController.ask(prompt: prompt, initial: initial, near: context.anchor)
            context.targetApp?.activate()
            guard let value else { return false }
            vars.set(.input, value)
            try? await Task.sleep(for: .milliseconds(80))
            return true

        case .shell(let script):
            return await runScript(script, vars: vars) { script, env in
                await ScriptRunner.shell(script, environment: env)
            }

        case .appleScript(let script):
            return await runScript(script, vars: vars) { script, env in
                await ScriptRunner.appleScript(script, environment: env)
            }

        case .runShortcut(let name):
            guard !name.isEmpty else { return false }
            let output = await ScriptRunner.shortcut(named: name)
            guard output.succeeded else {
                HUDToastController.shared.show(icon: "exclamationmark.triangle.fill", message: "快捷指令失败：\(output.stderr.prefix(60))", style: .error)
                return false
            }
            vars.set(.result, output.stdout)
            return true

        case .screenOCR:
            return await recognize(.text, vars: vars)

        case .scanQRCode:
            return await recognize(.qrCode, vars: vars)

        case .audioOutput:
            AudioOutputMenu.present(at: context.anchor)
            return true

        case .showToast(let template):
            HUDToastController.shared.show(icon: "bell.fill", message: await vars.expand(template))
            return true

        case .delay(let ms):
            try? await Task.sleep(for: .milliseconds(max(0, min(ms, 60_000))))
            return true
        }
    }

    private func open(path: String) -> Bool {
        let expanded = (path as NSString).expandingTildeInPath
        guard !expanded.isEmpty, FileManager.default.fileExists(atPath: expanded) else {
            HUDToastController.shared.show(
                icon: "exclamationmark.triangle.fill",
                message: "找不到 \((path as NSString).lastPathComponent)",
                style: .error
            )
            return false
        }
        let url = URL(fileURLWithPath: expanded)
        if url.pathExtension == "app" {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            config.addsToRecentItems = false
            NSWorkspace.shared.openApplication(at: url, configuration: config) { [logger] _, error in
                if let error {
                    logger.error("Open app failed: \(error.localizedDescription, privacy: .public)")
                }
            }
        } else {
            NSWorkspace.shared.open(url)
        }
        return true
    }

    private func runScript(
        _ script: String,
        vars: VariableResolver,
        runner: (String, [String: String]) async -> ScriptRunner.Output
    ) async -> Bool {
        guard !script.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        let env = await vars.environment(for: script)
        let output = await runner(script, env)
        guard output.succeeded else {
            let reason = output.stderr.isEmpty ? "退出码 \(output.status)" : String(output.stderr.prefix(80))
            HUDToastController.shared.show(icon: "exclamationmark.triangle.fill", message: "脚本出错：\(reason)", style: .error)
            return false
        }
        vars.set(.result, output.stdout)
        return true
    }

    private func recognize(_ mode: ScreenVisionService.Mode, vars: VariableResolver) async -> Bool {
        switch await ScreenVisionService.captureAndRecognize(mode) {
        case .found(let text):
            vars.set(.result, text)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            let label = mode == .text ? "已识别并复制 \(text.count) 字" : "二维码内容已复制"
            HUDToastController.shared.show(icon: "checkmark.circle.fill", message: label, style: .success)
            return true
        case .empty:
            HUDToastController.shared.show(icon: mode == .text ? "text.viewfinder" : "qrcode", message: mode == .text ? "没有识别到文字" : "没有识别到二维码")
            return false
        case .failed(let reason):
            HUDToastController.shared.show(icon: "exclamationmark.triangle.fill", message: "识别失败：\(reason)", style: .error)
            return false
        case .cancelled:
            return false
        }
    }
}

/// Lazily computes and memoizes template variables for a single run.
@MainActor
final class VariableResolver {
    private let context: RunContext
    private var values: [TemplateVariable: String] = [:]

    init(context: RunContext) {
        self.context = context
    }

    func set(_ variable: TemplateVariable, _ value: String) {
        values[variable] = value
    }

    func value(_ variable: TemplateVariable) async -> String {
        if let cached = values[variable] { return cached }
        let resolved: String
        switch variable {
        case .selection: resolved = await KeyboardBridge.selectedText()
        case .clipboard: resolved = NSPasteboard.general.string(forType: .string) ?? ""
        case .input, .result: resolved = ""
        case .date: resolved = Self.format("yyyy-MM-dd")
        case .time: resolved = Self.format("HH:mm:ss")
        case .datetime: resolved = Self.format("yyyy-MM-dd HH:mm:ss")
        case .finderFolder: resolved = await FinderBridge.currentFolder()
        case .finderSelection:
            let selection = await FinderBridge.selectedPaths()
            resolved = selection.isEmpty ? await value(.finderFolder) : selection
        case .appName: resolved = context.targetApp?.localizedName ?? ""
        }
        values[variable] = resolved
        return resolved
    }

    func expand(_ template: String, urlEncode: Bool = false) async -> String {
        var resolved: [TemplateVariable: String] = [:]
        for variable in TemplateVariable.referenced(in: template) {
            resolved[variable] = await value(variable)
        }
        return TemplateVariable.expand(template, values: resolved, urlEncode: urlEncode)
    }

    /// Only variables the script mentions are computed — `{selection}` would otherwise press ⌘C.
    func environment(for script: String) async -> [String: String] {
        var env: [String: String] = [:]
        for variable in TemplateVariable.referenced(in: script) {
            env[variable.envName] = await value(variable)
        }
        return env
    }

    private static func format(_ pattern: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = pattern
        return formatter.string(from: Date())
    }
}
