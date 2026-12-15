import SwiftUI

@MainActor
final class ActionEditorModel: ObservableObject {
    @Published var draft: QuickAction
    private let original: QuickAction
    var hasChanges: Bool { draft != original }
    let isNew: Bool
    let scope: PageScope
    let conflicts: (HotkeySpec) -> String?

    init(draft: QuickAction, isNew: Bool, scope: PageScope, conflicts: @escaping (HotkeySpec) -> String?) {
        self.draft = draft
        self.original = draft
        self.isNew = isNew
        self.scope = scope
        self.conflicts = conflicts
    }

    var missingInput: String? {
        guard !draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return "请填写动作名称" }
        for (index, step) in draft.steps.enumerated() {
            let prefix = draft.steps.count > 1 ? "第 \(index + 1) 步，" : ""
            switch step.kind {
            case .openURL(let url):
                let value = url.trimmingCharacters(in: .whitespacesAndNewlines)
                if value.isEmpty || ["http://", "https://"].contains(value.lowercased()) { return prefix + "请填写网址" }
            case .open(let path) where path.isEmpty: return prefix + "请选择应用或文件"
            case .pasteText(let text, _) where text.isEmpty: return prefix + "请填写要输入的文本"
            case .copyText(let text) where text.isEmpty: return prefix + "请填写要复制的文本"
            case .shell(let text), .appleScript(let text), .runShortcut(let text):
                if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return prefix + "请补全「\(step.kind.type.title)」" }
            default: break
            }
        }
        return nil
    }

    var canSave: Bool {
        !draft.steps.isEmpty && missingInput == nil && draft.hotkey.flatMap(conflicts) == nil
    }

    func append(_ kind: StepKind, suggestedName: String) {
        if draft.steps.isEmpty && draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            draft.title = suggestedName
        }
        draft.steps.append(ActionStep(kind))
    }

    /// Commit the selection only after the picker returns a target. Cancel leaves the draft untouched.
    func chooseApp(_ app: InstalledApp, replacing stepID: UUID?) {
        if let stepID {
            guard let i = draft.steps.firstIndex(where: { $0.id == stepID }) else { return }
            draft.steps[i].kind = .open(path: app.path)
        } else {
            append(.open(path: app.path), suggestedName: app.name)
        }
    }

    func move(_ id: UUID, by offset: Int) {
        guard let i = draft.steps.firstIndex(where: { $0.id == id }) else { return }
        let j = i + offset
        guard draft.steps.indices.contains(j) else { return }
        draft.steps.swapAt(i, j)
    }
}

struct ActionEditorView: View {
    static let size = CGSize(width: 682, height: 624)
    @ObservedObject var model: ActionEditorModel
    let iconsDirectory: URL
    let onSave: () -> Void
    let onCancel: () -> Void
    let onDelete: () -> Void

    @AppStorage("windowAppearance") private var appearance = PanelAppearance.system
    @State private var addingStep = false
    @State private var scrollToStep: UUID?
    @State private var choosingApp = false
    @State private var replacingStep: UUID?
    @State private var recordingKeys = false
    @State private var choosingIcon = false
    @State private var confirmDelete = false
    @FocusState private var titleFocused: Bool
    @Environment(\.colorScheme) private var scheme

    private var showingLibrary: Bool { model.draft.steps.isEmpty || addingStep }

    static func size(for draft: QuickAction) -> CGSize {
        if draft.steps.isEmpty { return Self.size }
        let height: CGFloat
        switch draft.steps.count {
        case 1:
            switch draft.primaryStep {
            case .shell, .appleScript: height = 548
            case .pasteText, .copyText, .askInput: height = 484
            case .screenOCR, .scanQRCode, .audioOutput: height = 382
            default: height = 420
            }
        case 2: height = 570
        default: height = Self.size.height
        }
        return CGSize(width: Self.size.width, height: height)
    }

    var body: some View {
        let contentSize = showingLibrary ? Self.size : Self.size(for: model.draft)
        VStack(spacing: 0) {
            if showingLibrary {
                stepLibrary
            } else {
                identity
                Divider()
                stepsList
            }
            Divider()
            footer
        }
        .frame(width: contentSize.width, height: contentSize.height)
        .background(Theme.canvas(scheme))
        .tint(Theme.jade)
        .preferredColorScheme(appearance.colorScheme)
        .sheet(isPresented: $choosingApp) {
            AppPickerView(onPick: { app in
                model.chooseApp(app, replacing: replacingStep)
                choosingApp = false
                if replacingStep == nil { finishAdding() }
            }, onCancel: { choosingApp = false })
        }
        .sheet(isPresented: $recordingKeys) {
            VStack(spacing: 14) {
                SquircleBadge(symbol: StepType.hotkey.symbol, color: .blue, size: 42)
                Text("发送快捷键").font(.system(size: 18, weight: .semibold))
                Text("按下要发给前台应用的组合键。")
                    .font(.system(size: 13)).foregroundStyle(Theme.secondary)
                HotkeyRecorder(hotkey: Binding(get: { nil }, set: { spec in
                    guard let spec else { return }
                    model.append(.hotkey(spec: spec), suggestedName: spec.displayText)
                    recordingKeys = false
                    finishAdding()
                }), allowsClear: false, requiresModifier: false, recordOnAppear: true,
                               onCancelRecording: { recordingKeys = false })
                Button("取消") { recordingKeys = false }.keyboardShortcut(.cancelAction)
            }
            .padding(26).frame(width: 356)
        }
        .alert("删除这个动作？", isPresented: $confirmDelete) {
            Button("取消", role: .cancel) {}
            Button("删除动作", role: .destructive, action: onDelete)
        } message: { Text("「\(model.draft.title)」将从\(model.scope.displayName)中移除。") }
    }

    // MARK: Library

    private var stepLibrary: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(model.draft.steps.isEmpty ? "选择第一个步骤" : "添加步骤")
                        .font(.system(size: 17, weight: .semibold))
                    Text(model.draft.steps.isEmpty ? "先选要做的事，再调整名称和图标。" : "新步骤会排在现有的 \(model.draft.steps.count) 步之后。")
                        .font(.system(size: 13)).foregroundStyle(Theme.secondary)
                }
                Spacer()
            }
            .padding(.bottom, 17)
            ForEach(StepType.Category.allCases, id: \.self) { group in
                VStack(alignment: .leading, spacing: 7) {
                    SectionCaption(text: group.rawValue)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 8) {
                        ForEach(group.types) { type in
                            if type == .open {
                                StepChoice(title: "打开应用", symbol: "app.dashed", color: .blue, hint: "启动或切换到应用") {
                                    replacingStep = nil
                                    choosingApp = true
                                }
                                StepChoice(title: "打开文件", symbol: "folder.fill", color: .teal, hint: "选择文件或文件夹", action: pickFile)
                            } else {
                                StepChoice(title: type.title, symbol: type.symbol, color: type.color, hint: type.hint) {
                                    if type == .hotkey {
                                        recordingKeys = true
                                    } else {
                                        model.append(type.makeDefault(), suggestedName: type.title)
                                        finishAdding()
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(.bottom, 13)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 26).padding(.top, 22)
    }

    private func pickFile() {
        let picker = NSOpenPanel()
        picker.canChooseDirectories = true
        picker.canChooseFiles = true
        picker.allowsMultipleSelection = false
        guard picker.runModal() == .OK, let url = picker.url else { return }
        model.append(.open(path: url.path), suggestedName: ActionFactory.action(forFile: url).title)
        finishAdding()
    }

    private func finishAdding() {
        if addingStep { scrollToStep = model.draft.steps.last?.id }
        addingStep = false
    }

    // MARK: Identity and trigger

    private var identity: some View {
        let type = model.draft.primaryStep?.type ?? .hotkey
        return HStack(spacing: 20) {
            Button { choosingIcon.toggle() } label: {
                ActionIconView(action: previewAction)
                    .padding(5)
                    .frame(width: 66, height: 66)
                    .overlay(alignment: .topTrailing) {
                        Image(systemName: "pencil.circle.fill")
                            .symbolRenderingMode(.palette).foregroundStyle(.white, Theme.accent)
                            .font(.system(size: 19)).padding(3)
                    }
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain).help("更换图标").accessibilityLabel("更换图标，当前预览为\(previewAction.title)")
            .popover(isPresented: $choosingIcon, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 13) {
                    Text("动作图标").font(.headline)
                    IconPicker(icon: $model.draft.icon, iconsDirectory: iconsDirectory, suggested: (type.symbol, type.color))
                }
                .padding(18).frame(width: 350, alignment: .leading)
            }
            VStack(alignment: .leading, spacing: 10) {
                TextField("动作名称", text: $model.draft.title)
                    .textFieldStyle(.plain).font(.system(size: 15, weight: .medium)).focused($titleFocused)
                    .padding(.horizontal, 10).frame(height: 36)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 9))
                    .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(titleFocused ? Theme.accent : Theme.hairline, lineWidth: 1))
                HStack(spacing: 12) {
                    Text("全局触发键").font(.system(size: 12.5, weight: .medium))
                    HotkeyRecorder(hotkey: $model.draft.hotkey, placeholder: "可选，点击录制")
                    if let hotkey = model.draft.hotkey, let other = model.conflicts(hotkey) {
                        Label("与「\(other)」冲突", systemImage: "exclamationmark.triangle.fill")
                            .font(.system(size: 11.5)).lineLimit(2).foregroundStyle(.orange)
                    }
                }
            }
        }
        .padding(.horizontal, 26).padding(.vertical, 18)
        .background(Theme.surface.opacity(0.62))
    }

    private var previewAction: QuickAction {
        var action = model.draft
        if action.title.isEmpty { action.title = "未命名" }
        return action
    }

    private var stepsList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("执行步骤").font(.system(size: 15, weight: .semibold))
                        Spacer()
                        if model.draft.steps.count > 1 {
                            Text("按顺序执行 · 共 \(model.draft.steps.count) 步").font(.system(size: 12)).foregroundStyle(Theme.secondary)
                        }
                    }
                    ForEach(Array(model.draft.steps.enumerated()), id: \.element.id) { index, step in
                        StepCard(kind: Binding(get: {
                            model.draft.steps.first { $0.id == step.id }?.kind ?? step.kind
                        }, set: { newKind in
                            if let i = model.draft.steps.firstIndex(where: { $0.id == step.id }) {
                                model.draft.steps[i].kind = newKind
                            }
                        }), number: index + 1, isFirst: index == 0, isLast: index == model.draft.steps.count - 1,
                                 onMoveUp: { model.move(step.id, by: -1) }, onMoveDown: { model.move(step.id, by: 1) },
                                 onDelete: { model.draft.steps.removeAll { $0.id == step.id } },
                                 onPickApp: { replacingStep = step.id; choosingApp = true })
                        .id(step.id)
                    }
                    Button { addingStep = true } label: {
                        Label("添加步骤", systemImage: "plus.circle.fill").font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Theme.accent).frame(maxWidth: .infinity).frame(height: 34)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 26).padding(.vertical, 18)
            }
            .scrollBounceBehavior(.basedOnSize)
            .task(id: scrollToStep) {
                guard let id = scrollToStep else { return }
                await Task.yield()
                guard !Task.isCancelled else { return }
                proxy.scrollTo(id, anchor: .bottom)
                scrollToStep = nil
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            if !model.isNew && !showingLibrary {
                Button { confirmDelete = true } label: { Image(systemName: "trash") }
                    .buttonStyle(.borderless).foregroundStyle(Theme.secondary)
                    .accessibilityLabel("删除动作").help("删除动作")
                Divider().frame(height: 16)
            }
            Label(model.scope.displayName, systemImage: "square.grid.2x2").lineLimit(1)
                .font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.secondary)
            Spacer()
            if addingStep && !model.draft.steps.isEmpty {
                Button("返回编辑") { addingStep = false }.keyboardShortcut(.cancelAction)
            } else {
                if !showingLibrary, let missing = model.missingInput {
                    Text(missing).font(.system(size: 12)).foregroundStyle(Theme.secondary).lineLimit(1)
                }
                Button("取消", action: onCancel).keyboardShortcut(.cancelAction)
                if !showingLibrary {
                    Button(model.isNew ? "添加动作" : "保存", action: onSave)
                        .keyboardShortcut("s", modifiers: .command)
                        .buttonStyle(.borderedProminent).disabled(!model.canSave)
                }
            }
        }
        .controlSize(.large).padding(.horizontal, 26).frame(height: 58)
        .background(Theme.surface.opacity(0.62))
    }
}

private struct StepChoice: View {
    let title: String
    let symbol: String
    let color: BadgeColor
    let hint: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        Button(action: action) {
            HStack(spacing: 10) {
                SquircleBadge(symbol: symbol, color: color, size: 30)
                Text(title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                Spacer(minLength: 0)
                if hover { Image(systemName: "chevron.right").font(.caption).foregroundStyle(Theme.accent) }
            }
            .padding(.horizontal, 12).frame(height: 54)
            .background(Theme.accent.opacity(hover ? 0.08 : 0), in: shape)
            .overlay(alignment: .bottom) { Divider() }
            .contentShape(shape)
        }
        .buttonStyle(PressableStyle()).onHover { hover = $0 }
        .help(hint).accessibilityHint(hint)
    }
}
