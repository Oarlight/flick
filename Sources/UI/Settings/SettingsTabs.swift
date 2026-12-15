import AppKit
import Combine
import SwiftUI

private struct PreferenceHeading: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.system(size: 15, weight: .semibold))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, 11).overlay(alignment: .bottom) { Divider() }
    }
}

private struct PreferenceRow<Control: View>: View {
    let title: String
    let detail: String
    let control: Control
    init(_ title: String, _ detail: String = "", @ViewBuilder control: () -> Control) {
        self.title = title
        self.detail = detail
        self.control = control()
    }
    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 14))
                if !detail.isEmpty {
                    Text(detail).font(.system(size: 12)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            control
        }
        .padding(.vertical, 10).frame(minHeight: 52)
        .overlay(alignment: .bottom) { Divider() }
    }
}

private struct SettingButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 13))
            .frame(minWidth: 120, minHeight: 30)
            .background(Color.primary.opacity(configuration.isPressed ? 0.11 : 0.05), in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle()).opacity(enabled ? 1 : 0.45)
    }
}

private struct Choice<Value: Hashable>: View {
    let title: String
    let values: [Value]
    @Binding var selection: Value
    let label: (Value) -> String
    init(_ title: String, _ values: [Value], _ selection: Binding<Value>, label: @escaping (Value) -> String) {
        self.title = title
        self.values = values
        _selection = selection
        self.label = label
    }
    var body: some View {
        HStack {
            Text(label(selection)).lineLimit(1)
            Spacer(minLength: 3)
            Image(systemName: "chevron.up.chevron.down").font(.system(size: 10, weight: .medium))
                .foregroundStyle(Theme.accent)
        }
        .font(.system(size: 13)).padding(.horizontal, 10).frame(width: 120, height: 30)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.primary.opacity(0.16), lineWidth: 0.8))
        .background(Theme.surface)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .background { Popup(choice: self) }
    }

    // The native button owns the entire visible field, including the custom chevrons.
    private struct Popup: NSViewRepresentable {
        let choice: Choice

        func makeCoordinator() -> Coordinator { Coordinator(choice) }

        func makeNSView(context: Context) -> NSPopUpButton {
            let button = NSPopUpButton(frame: .zero, pullsDown: false)
            button.isBordered = false
            button.target = context.coordinator
            button.action = #selector(Coordinator.selectItem(_:))
            return button
        }

        func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSPopUpButton, context: Context) -> CGSize? {
            proposal.replacingUnspecifiedDimensions()
        }

        func updateNSView(_ button: NSPopUpButton, context: Context) {
            context.coordinator.choice = choice
            let titles = choice.values.map(choice.label)
            if button.itemTitles != titles {
                button.removeAllItems()
                button.addItems(withTitles: titles)
            }
            button.selectItem(at: choice.values.firstIndex(of: choice.selection) ?? -1)
            button.setAccessibilityLabel(choice.title)
            button.isEnabled = context.environment.isEnabled
        }

        @MainActor final class Coordinator: NSObject {
            var choice: Choice
            init(_ choice: Choice) { self.choice = choice }

            @objc func selectItem(_ sender: NSPopUpButton) {
                let index = sender.indexOfSelectedItem
                guard choice.values.indices.contains(index) else { return }
                choice.selection = choice.values[index]
            }
        }
    }
}

private struct PermissionRow: View {
    @ObservedObject var model: SettingsModel
    var body: some View {
        PreferenceHeading("权限").padding(.top, 24)
        PreferenceRow("辅助功能", model.listening ? "全局监听已启动。" : model.isTrusted
                      ? "已授权，但监听启动失败。请重试。" : "可先在此窗口录制按键。在其他应用中使用时需要开启。") {
            if !model.isTrusted {
                Button("前往开启") { model.accessibility.openSystemSettings() }.buttonStyle(SettingButton())
            } else if !model.listening {
                Button("重新启动监听", action: model.retryInput).buttonStyle(SettingButton())
            } else {
                Label("已开启", systemImage: "checkmark").foregroundStyle(Theme.accent)
            }
        }
    }
}

private struct TriggerSettingsView: View {
    @ObservedObject var model: SettingsModel
    private var buttons: [Int?] {
        let presets: [Int?] = [nil, 2, 3, 4]
        let current = model.config.trigger.mouseButton
        return presets.contains(current) ? presets : presets + [current]
    }

    var body: some View {
        VStack(spacing: 0) {
            PreferenceHeading("鼠标")
            PreferenceRow("呼出面板") {
                Choice("呼出面板的鼠标键", buttons, model.binding(\.trigger.mouseButton)) {
                    KeyCodeMap.mouseButtonLabel(for: $0)
                }
            }
            PreferenceRow(model.capturingMouse ? "在此窗口按下侧键或中键…" : "自定义鼠标键") {
                if model.capturingMouse {
                    Button("取消", action: model.cancelMouseCapture).keyboardShortcut(.cancelAction)
                } else {
                    Button("录制鼠标键", action: model.captureMouseButton)
                }
            }.buttonStyle(SettingButton())
            PreferenceRow("拦截原始功能", "避免呼出面板时触发浏览器后退。") {
                Toggle("拦截原始功能", isOn: model.binding(\.trigger.interceptMouse)).labelsHidden().controlSize(.small)
            }
            PreferenceHeading("键盘").padding(.top, 24)
            PreferenceRow("双击修饰键") {
                Choice("双击修饰键", DoubleTapModifier.allCases, model.binding(\.trigger.doubleTap)) {
                    $0.displayName.replacingOccurrences(of: "双击 ", with: "")
                }
            }
            shortcut("呼出面板", \.panelHotkey)
            shortcut("搜索动作", \.searchHotkey)
            if let conflict = model.shortcutConflict {
                Text("快捷键已被「\(conflict)」使用，原绑定已保留。").foregroundStyle(.orange).padding(.top, 5)
            }
            PermissionRow(model: model)
        }
        .onAppear { model.retryInput() }
        .environment(\.hotkeySuspender, { suspended in
            if suspended && model.capturingMouse { model.cancelMouseCapture() }
            model.input.suspendHotkeys(suspended)
        })
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
            if model.capturingMouse { model.cancelMouseCapture() }
        }
    }

    private func shortcut(_ title: String, _ field: WritableKeyPath<TriggerConfig, HotkeySpec?>) -> some View {
        PreferenceRow(title) {
            HotkeyRecorder(hotkey: Binding(get: { model.config.trigger[keyPath: field] },
                                           set: { model.assignShortcut($0, to: field) }),
                           placeholder: "录制快捷键", compact: true)
        }
    }
}

private extension SettingsModel {
    func binding<T>(_ path: WritableKeyPath<AppConfig, T>) -> Binding<T> {
        Binding(get: { self.config[keyPath: path] }, set: { value in self.update { $0[keyPath: path] = value } })
    }
}

struct SettingsView: View {
    static let size = CGSize(width: 820, height: 612)
    @ObservedObject var model: SettingsModel
    @State private var showAppPicker = false
    @State private var preview = false
    @State private var removing: ActionPage?
    @Environment(\.colorScheme) private var scheme
    @AppStorage("windowAppearance") private var appearance = PanelAppearance.system

    var body: some View {
        HStack(spacing: 0) {
            sidebar.frame(width: 192)
            detail.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(Theme.canvas(scheme))
        }
        .tint(Theme.jade).toggleStyle(.switch)
        .preferredColorScheme(appearance.colorScheme)
        .sheet(isPresented: $preview) {
            PanelPreview(config: model.config, page: currentPage)
                .preferredColorScheme(model.config.panel.appearance.colorScheme)
                .onAppear { model.input.suspendHotkeys(true) }
                .onDisappear { model.input.suspendHotkeys(false) }
        }
        .sheet(isPresented: $showAppPicker) {
            AppPickerView(requiresBundleID: true, onPick: { app in
                guard let bundleID = app.bundleID else { return }
                let scope = PageScope.app(bundleID: bundleID, name: app.name)
                guard model.store.update({ $0.ensurePage(scope) }) else { return }
                model.destination = .page(scope.key)
                showAppPicker = false
            }, onCancel: { showAppPicker = false })
        }
        .alert("删除专属页？", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing) { page in
            Button("取消", role: .cancel) {}
            Button("删除专属页", role: .destructive) { model.update { $0.removePage(page.scope) } }
        } message: { page in
            Text("将删除「\(page.scope.displayName)」及其 \(page.actions.count) 个动作。此应用以后会使用通用动作。")
        }
    }

    private var currentPage: ActionPage? {
        guard case .page(let id) = model.destination else { return nil }
        return model.config.pages.first { $0.id == id }
    }

    private func showPreview() {
        model.cancelMouseCapture()
        preview = true
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 34, height: 34)
                Text("Flick").font(.system(size: 18, weight: .semibold))
            }.padding(.leading, 20).padding(.top, 46).padding(.bottom, 18)
            nav(.page(currentPage?.id ?? PageScope.global.key), "动作库", "square.grid.2x2")
            nav(.general, "通用", "slider.horizontal.3")
            nav(.trigger, "触发方式", "computermouse")
            nav(.appearance, "面板外观", "macwindow")
            nav(.importing, "导入与配置", "square.and.arrow.down")
            nav(.about, "关于 Flick", "info.circle")
            Spacer()
            Divider().padding(.horizontal, 20)
            Button {
                showPreview()
            } label: {
                Label("预览面板", systemImage: "viewfinder").font(.system(size: 13))
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 24)
                    .frame(height: 48).contentShape(Rectangle())
            }.buttonStyle(.plain).padding(.bottom, 8)
        }
        .background(scheme == .dark ? Color(white: 0.12) : Color(red: 0.938, green: 0.942, blue: 0.95))
    }

    private func nav(_ destination: SettingsModel.Destination, _ title: String, _ symbol: String) -> some View {
        let selected = model.destination == destination
        return Button { model.destination = destination } label: {
            HStack(spacing: 13) {
                Image(systemName: symbol).font(.system(size: 16)).frame(width: 20)
                Text(title).font(.system(size: 14, weight: selected ? .medium : .regular))
            }
            .padding(.leading, 24).frame(maxWidth: .infinity, alignment: .leading).frame(height: 44)
            .foregroundStyle(selected ? Color.white : Color.primary)
            .background(selected ? Theme.jade : .clear).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder private var detail: some View {
        if let page = currentPage {
            library(page)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    switch model.destination {
                    case .general:
                        PreferenceHeading("启动")
                        PreferenceRow("登录时启动 Flick") {
                            Toggle("登录时启动 Flick", isOn: Binding(get: { model.launchAtLogin }, set: model.setLaunchAtLogin)).labelsHidden().controlSize(.small)
                        }
                        PreferenceHeading("外观").padding(.top, 24)
                        PreferenceRow("窗口外观") {
                            Choice("窗口外观", PanelAppearance.allCases, $appearance) { $0.displayName }
                        }
                        PermissionRow(model: model)
                    case .trigger: TriggerSettingsView(model: model)
                    case .appearance: panelPreferences
                    case .importing: ImportSettingsView(model: model)
                    case .about: AboutSettingsView(model: model)
                    case .page: EmptyView()
                    }
                }.padding(.horizontal, 42).padding(.top, 42).padding(.bottom, 20)
            }.scrollBounceBehavior(.basedOnSize).id(model.destination)
        }
    }

    @ViewBuilder private var panelPreferences: some View {
        PreferenceHeading("面板外观")
        PreferenceRow("外观模式") {
            Choice("外观模式", PanelAppearance.allCases, model.binding(\.panel.appearance)) { $0.displayName }
        }
        PreferenceRow("启用位置键", "按住 ⌥ 查看键位，直接按数字或字母执行。") {
            Toggle("启用位置键", isOn: model.binding(\.panel.showKeyTips)).labelsHidden().controlSize(.small)
        }
        PreferenceHeading("布局").padding(.top, 24)
        number("每行图标", \.panel.columns, PanelConfig.columnRange)
        number("全局动作预留行数", \.panel.globalRows, PanelConfig.rowRange)
        number("通用和专属动作预留行数", \.panel.contextRows, PanelConfig.rowRange)
        Text("动作放满后会自动加行。预留空行仍占用对应的位置键。")
            .font(.system(size: 12)).foregroundStyle(.secondary).padding(.top, 10)
        Button("预览面板", action: showPreview).buttonStyle(SettingButton())
            .frame(maxWidth: .infinity, alignment: .trailing).padding(.top, 24)
    }

    private func number(_ title: String, _ path: WritableKeyPath<AppConfig, Int>, _ range: ClosedRange<Int>) -> some View {
        PreferenceRow(title) { Choice(title, Array(range), model.binding(path)) { String($0) } }
    }

    private func library(_ page: ActionPage) -> some View {
        let columns = model.config.panel.columns
        let rows = GridMetrics.rows(actionCount: page.slots.count, columns: columns, minRows: 0)
        let tips = PanelModel.keyTips(config: model.config, forContext: page.scope != .global, rowCount: rows)
        return VStack(spacing: 0) {
            HStack {
                Text("动作库").font(.system(size: 15, weight: .semibold))
                Spacer()
                Button { model.editor.create(in: page.scope, at: page.slots.count) } label: {
                    Label("新建动作", systemImage: "plus")
                }.buttonStyle(SettingButton()).keyboardShortcut("n")
            }.padding(.top, 38).padding(.bottom, 10)
            Divider()
            HStack(spacing: 14) {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 22) {
                            ForEach(model.config.pages) { tab in
                                let selected = tab.id == page.id
                                Button { model.destination = .page(tab.id) } label: {
                                    Text(tab.scope.displayName).font(.system(size: 13, weight: selected ? .medium : .regular))
                                        .foregroundStyle(selected ? Theme.accent : Theme.secondary).frame(height: 44)
                                        .overlay(alignment: .bottom) {
                                            if selected { Rectangle().fill(Theme.jade).frame(height: 2) }
                                        }.contentShape(Rectangle())
                                }.buttonStyle(.plain).id(tab.id).accessibilityAddTraits(selected ? .isSelected : [])
                                .contextMenu {
                                    if tab.scope.bundleID != nil {
                                        Button("删除专属页…", role: .destructive) { removing = tab }
                                    }
                                }
                            }
                        }
                    }.onChange(of: page.id, initial: true) { _, id in proxy.scrollTo(id) }
                }
                if page.scope.bundleID != nil {
                    Menu {
                        Button("删除专属页…", role: .destructive) { removing = page }
                    } label: { Image(systemName: "ellipsis.circle") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("专属页选项")
                }
                Button { showAppPicker = true } label: {
                    Image(systemName: "plus").frame(width: 26, height: 30).contentShape(Rectangle())
                }.buttonStyle(.plain).help("新建应用专属页").accessibilityLabel("新建应用专属页")
            }.overlay(alignment: .bottom) { Divider() }
            GeometryReader { proxy in
                ScrollView {
                    if page.actions.isEmpty {
                        ContentUnavailableView("还没有动作", systemImage: "square.grid.2x2")
                    }
                    ActionGridView(scope: page.scope, slots: page.slots, columns: columns,
                                   keyTips: tips, isLibrary: true, handlers: model.gridHandlers())
                        .controlSize(proxy.size.height < 440 ? .small : .regular)
                }.scrollBounceBehavior(.basedOnSize).id(page.id)
            }
        }.padding(.horizontal, 42).padding(.bottom, 12)
    }
}

extension PanelAppearance {
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

struct PanelPreview: View {
    @StateObject private var panel: PanelModel
    @State private var modifierMonitor: Any?
    @Environment(\.dismiss) private var dismiss

    init(config: AppConfig, page: ActionPage?) {
        let model = PanelModel(config: config)
        if let page, let id = page.scope.bundleID {
            model.contextApp = .init(bundleID: id, name: page.scope.displayName)
        }
        model.heightLimit = 440
        _panel = StateObject(wrappedValue: model)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("搜索动作", text: Binding(get: { panel.query ?? "" }, set: { panel.query = $0.isEmpty ? nil : $0 }))
                    .textFieldStyle(.plain)
                Button { dismiss() } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain).keyboardShortcut(.cancelAction).accessibilityLabel("关闭预览")
            }.padding(.horizontal, 18).frame(height: Theme.Panel.headerHeight)
            Divider()
            ScrollView {
                if panel.isSearching {
                    if panel.searchResults.isEmpty { Text("没有找到动作").foregroundStyle(.secondary).padding() }
                    grid(panel.searchResults.map(Optional.some), tips: [])
                } else {
                    grid(panel.config.globalPage.slots, tips: panel.visibleTips(forContext: false))
                    Divider()
                    Text(panel.contextPage.scope.displayName).font(.system(size: 12)).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    grid(panel.contextPage.slots, tips: panel.visibleTips(forContext: true))
                }
            }.padding(.horizontal, Theme.Panel.padding).padding(.top, 6).scrollBounceBehavior(.basedOnSize)
        }
        .frame(width: panel.panelSize.width, height: previewHeight)
        .onAppear {
            guard modifierMonitor == nil else { return }
            panel.optionHeld = NSEvent.modifierFlags.contains(.option)
            modifierMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak preview = panel] event in
                preview?.optionHeld = event.modifierFlags.contains(.option)
                return event
            }
        }
        .onDisappear {
            if let modifierMonitor { NSEvent.removeMonitor(modifierMonitor) }
            modifierMonitor = nil
        }
        .background(Theme.surface)
    }

    private var previewHeight: CGFloat {
        func height(_ count: Int) -> CGFloat {
            return GridMetrics.height(count: max(1, count), columns: panel.columns)
        }
        let content = panel.isSearching ? height(panel.searchResults.count)
            : height(panel.config.globalPage.slots.count) + height(panel.contextPage.slots.count) + Theme.Panel.sectionLabelHeight
        return min(panel.heightLimit, Theme.Panel.headerHeight + content + Theme.Panel.padding * 2)
    }

    private func grid(_ actions: [QuickAction?], tips: [String]) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(Theme.Panel.tile), spacing: Theme.Panel.spacing),
                                 count: panel.columns), spacing: Theme.Panel.spacing) {
            ForEach(actions.indices, id: \.self) { index in
                if let action = actions[index] {
                    ActionTile(action: action, keyTip: index < tips.count ? tips[index] : "") { dismiss() }
                } else {
                    Color.clear.frame(height: Theme.Panel.tileHeight)
                }
            }
        }
    }
}
// MARK: - 导入

struct ImportSettingsView: View {
    @ObservedObject var model: SettingsModel
    @State private var confirmReset = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PreferenceHeading("导入")
            PreferenceRow("从 Quicker 导入", "保留原图标，跳过同名动作。不会修改 Quicker 的数据。") {
                Button(model.scanning ? "扫描中…" : "扫描动作") { Task { await model.scanForImport() } }
                    .disabled(model.scanning).buttonStyle(SettingButton())
            }
            VStack(alignment: .leading, spacing: 12) {
                if let error = model.scanError {
                    Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.system(size: 12))
                }
                if let plan = model.importPlan {
                    ForEach(Array(plan.pages.enumerated()), id: \.offset) { _, entry in
                        LabeledContent(entry.scope.displayName) {
                            Text(entry.actions.map(\.title).joined(separator: "、"))
                                .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2)
                        }
                    }
                    if !plan.skipped.isEmpty {
                        DisclosureGroup("\(plan.skipped.count) 个动作暂不能转换（依赖 Quicker 专有表达式或模块）") {
                            ForEach(Array(plan.skipped.enumerated()), id: \.offset) { _, item in
                                LabeledContent(item.title) {
                                    Text(item.reason).font(.system(size: 11)).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .font(.system(size: 12))
                    }
                    if !plan.unmatchedPages.isEmpty {
                        Text("未找到对应 App 的页面：\(plan.unmatchedPages.joined(separator: "、"))")
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    HStack {
                        if let importedCount = model.importedCount {
                            Label("已导入 \(importedCount) 个动作", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                        }
                        Spacer()
                        Button("导入 \(plan.actionCount) 个动作", action: model.importActions)
                        .buttonStyle(.borderedProminent)
                        .disabled(plan.actionCount == 0 || model.importedCount != nil)
                    }
                }
            }

            PreferenceHeading("配置").padding(.top, 24)
            PreferenceRow("配置文件", "config.json") {
                Button("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting([model.store.configURL]) }
            }
            PreferenceRow("编辑配置", "保存后会自动重新加载。") {
                Button("用文本编辑器打开") { NSWorkspace.shared.open(model.store.configURL) }
            }
            PreferenceRow("恢复默认动作", "保留触发方式和面板外观。") {
                Button("恢复默认…", role: .destructive) { confirmReset = true }
            }
        }
        .buttonStyle(SettingButton())
        .confirmationDialog("用默认动作替换现在所有页面？触发与外观设置会保留。", isPresented: $confirmReset) {
            Button("恢复默认", role: .destructive) {
                model.update { $0.pages = AppConfig.defaultConfig().pages }
            }
        }
    }

}

// MARK: - 关于

struct AboutSettingsView: View {
    @ObservedObject var model: SettingsModel
    @State private var memory = SettingsModel.memoryFootprintMB()
    private let timer = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    private var version: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "–") (\(info?["CFBundleVersion"] as? String ?? "–"))"
    }

    var body: some View {
        VStack(spacing: 0) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 92, height: 92).padding(.top, 28)
            Text("Flick").font(.system(size: 24, weight: .semibold))
            Text("版本 \(version)").font(.system(size: 12)).foregroundStyle(.secondary).padding(.top, 5)
            PreferenceHeading("快捷操作").padding(.top, 38)
            PreferenceRow("打开搜索") { Text("空格") }
            PreferenceRow("执行所选动作") { Text("回车") }
            PreferenceRow("返回或收起面板") { Text("Esc") }
            Text("\(model.config.pages.count) 个页面    ·    \(model.config.allActions.count) 个动作    ·    当前内存 \(String(format: "%.1f MB", memory))")
                .font(.system(size: 12)).monospacedDigit().foregroundStyle(.secondary).padding(.top, 24)
        }.onReceive(timer) { _ in memory = SettingsModel.memoryFootprintMB() }
    }
}
