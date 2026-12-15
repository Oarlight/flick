import AppKit
import SwiftUI

/// One step in the editor: numbered header + an inline editor specific to the step type.
struct StepCard: View {
    @Binding var kind: StepKind
    let number: Int
    let isFirst: Bool
    let isLast: Bool
    let onMoveUp: () -> Void
    let onMoveDown: () -> Void
    let onDelete: () -> Void
    let onPickApp: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            editor
        }
        .padding(.vertical, 12)
        .overlay(alignment: .top) { Divider() }
    }

    private var header: some View {
        HStack(spacing: 10) {
            SquircleBadge(symbol: kind.type.symbol, color: kind.type.color, size: 30)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 7) {
                    Text(kind.type.title).font(.system(size: 13.5, weight: .semibold))
                    if !isFirst || !isLast {
                        Text("第 \(number) 步").font(.system(size: 11.5)).foregroundStyle(Theme.secondary)
                    }
                }
                Text(kind.type.hint).font(.system(size: 11.5)).foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Menu {
                Button("上移", action: onMoveUp).disabled(isFirst)
                Button("下移", action: onMoveDown).disabled(isLast)
                Divider()
                Button("删除此步骤", role: .destructive, action: onDelete)
            } label: {
                Image(systemName: "ellipsis")
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("第 \(number) 步的排序和删除选项")
        }
    }

    @ViewBuilder
    private var editor: some View {
        switch kind {
        case .open(let path):
            OpenTargetEditor(path: path, onPickApp: onPickApp) { kind = .open(path: $0) }

        case .openURL(let url):
            TemplateField(placeholder: "https://… 或 obsidian://…", text: Binding(get: { url }, set: { kind = .openURL(url: $0) }))

        case .hotkey(let spec):
            HotkeyRecorder(
                hotkey: Binding(get: { spec }, set: { if let new = $0 { kind = .hotkey(spec: new) } }),
                allowsClear: false,
                requiresModifier: false
            )

        case .pasteText(let text, let pressReturn):
            TemplateEditor(text: Binding(get: { text }, set: { kind = .pasteText(text: $0, pressReturn: pressReturn) }))
            Toggle("输入后按回车（适合聊天发送）", isOn: Binding(get: { pressReturn }, set: { kind = .pasteText(text: text, pressReturn: $0) }))
                .toggleStyle(.checkbox)
                .font(.system(size: 12))

        case .copyText(let text):
            TemplateEditor(text: Binding(get: { text }, set: { kind = .copyText(text: $0) }))

        case .askInput(let prompt, let defaultValue):
            LabeledRow("提示语") {
                TextField("请输入", text: Binding(get: { prompt }, set: { kind = .askInput(prompt: $0, defaultValue: defaultValue) }))
                    .textFieldStyle(.roundedBorder)
            }
            LabeledRow("默认值") {
                TemplateField(placeholder: "可留空，或用 {selection}", text: Binding(get: { defaultValue }, set: { kind = .askInput(prompt: prompt, defaultValue: $0) }))
            }

        case .shell(let script):
            CodeEditor(text: Binding(get: { script }, set: { kind = .shell(script: $0) }),
                       placeholder: "open -a Terminal \"$QP_FINDER_FOLDER\"")
            VariableEnvHint()

        case .appleScript(let script):
            CodeEditor(text: Binding(get: { script }, set: { kind = .appleScript(script: $0) }),
                       placeholder: "display notification (system attribute \"QP_SELECTION\")")
            VariableEnvHint()

        case .runShortcut(let name):
            ShortcutNameEditor(name: Binding(get: { name }, set: { kind = .runShortcut(name: $0) }))

        case .showToast(let text):
            TemplateField(placeholder: "完成", text: Binding(get: { text }, set: { kind = .showToast(text: $0) }))

        case .delay(let ms):
            HStack {
                Stepper(value: Binding(get: { ms }, set: { kind = .delay(milliseconds: $0) }), in: 50...10_000, step: 50) {
                    Text("\(ms) 毫秒").monospacedDigit()
                }
            }
            .font(.system(size: 12))

        case .screenOCR, .scanQRCode, .audioOutput:
            EmptyView()
        }
    }
}

// MARK: - Field building blocks

struct LabeledRow<Content: View>: View {
    let label: String
    let content: Content

    init(_ label: String, @ViewBuilder content: () -> Content) {
        self.label = label
        self.content = content()
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(label)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .frame(width: 52, alignment: .trailing)
            content
        }
    }
}

struct VariableMenu: View {
    let onInsert: (String) -> Void

    var body: some View {
        Menu {
            ForEach(TemplateVariable.allCases, id: \.self) { variable in
                Button("\(variable.label)　\(variable.token)") { onInsert(variable.token) }
            }
        } label: {
            Image(systemName: "curlybraces")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("插入变量")
    }
}

struct TemplateField: View {
    let placeholder: String
    @Binding var text: String

    var body: some View {
        HStack(spacing: 6) {
            TextField(placeholder, text: $text)
                .textFieldStyle(.roundedBorder)
            VariableMenu { text += $0 }
        }
    }
}

struct TemplateEditor: View {
    @Binding var text: String

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            BorderedTextEditor(text: $text, monospaced: false, placeholder: "要输入的文本，可插入 {datetime}、{clipboard} 等变量")
                .frame(height: 64)
            VariableMenu { text += $0 }
        }
    }
}

struct CodeEditor: View {
    @Binding var text: String
    let placeholder: String

    var body: some View {
        BorderedTextEditor(text: $text, monospaced: true, placeholder: placeholder)
            .frame(height: 96)
    }
}

private struct BorderedTextEditor: View {
    @Binding var text: String
    let monospaced: Bool
    let placeholder: String

    var body: some View {
        ZStack(alignment: .topLeading) {
            TextEditor(text: $text)
                .font(monospaced ? .system(size: 12, design: .monospaced) : .system(size: 13))
                .scrollContentBackground(.hidden)
                .padding(.horizontal, 3)
                .padding(.vertical, 4)
            if text.isEmpty {
                Text(placeholder)
                    .font(monospaced ? .system(size: 12, design: .monospaced) : .system(size: 13))
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .allowsHitTesting(false)
            }
        }
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color(nsColor: .textBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.5))
    }
}

private struct VariableEnvHint: View {
    var body: some View {
        Text("可用环境变量：$QP_SELECTION  $QP_CLIPBOARD  $QP_INPUT  $QP_RESULT  $QP_FINDER_FOLDER  $QP_FINDER_SELECTION。标准输出会存入 {result}。")
            .font(.system(size: 10.5))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct OpenTargetEditor: View {
    let path: String
    let onPickApp: () -> Void
    let onChange: (String) -> Void

    var body: some View {
        HStack(spacing: 10) {
            if path.isEmpty {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.2), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .frame(width: 32, height: 32)
                Text("请选择应用或文件").foregroundStyle(Theme.secondary).font(.system(size: 12))
            } else {
                Image(nsImage: AppIconCache.shared.icon(forAppPath: path)).resizable().frame(width: 34, height: 34)
                Text(FileManager.default.displayName(atPath: path))
                    .font(.system(size: 13, weight: .medium)).lineLimit(1).truncationMode(.middle)
                    .help(path)
            }
            Spacer(minLength: 8)
            Button("选择应用…", action: onPickApp).fixedSize()
            Button("选择文件…") {
                let panel = NSOpenPanel()
                panel.canChooseDirectories = true
                panel.canChooseFiles = true
                panel.allowsMultipleSelection = false
                if panel.runModal() == .OK, let url = panel.url { onChange(url.path) }
            }
            .fixedSize()
        }
        .controlSize(.regular)
    }
}

private struct ShortcutNameEditor: View {
    @Binding var name: String
    @State private var available: [String] = []

    var body: some View {
        HStack(spacing: 6) {
            TextField("快捷指令名称", text: $name)
                .textFieldStyle(.roundedBorder)
            Menu {
                if available.isEmpty {
                    Text("没有读取到快捷指令")
                }
                ForEach(available, id: \.self) { item in
                    Button(item) { name = item }
                }
            } label: {
                Image(systemName: "list.bullet")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("从「快捷指令」App 中选择")
        }
        .task {
            let output = await ScriptRunner.run("/usr/bin/shortcuts", arguments: ["list"], stdin: nil, environment: [:])
            available = output.stdout.split(separator: "\n").map(String.init)
        }
    }
}
