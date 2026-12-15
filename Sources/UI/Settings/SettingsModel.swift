import AppKit
import Combine
import ServiceManagement

/// Shared state for all settings tabs. Lives only while the settings window is open.
@MainActor
final class SettingsModel: ObservableObject {
    let store: ConfigStore
    let accessibility: AccessibilityManager
    let input: InputMonitor
    let editor: ActionEditorController

    @Published var config: AppConfig
    @Published var isTrusted: Bool
    @Published private(set) var listening: Bool
    @Published var shortcutConflict: String?
    private var localMouseMonitor: Any?
    @Published var capturingMouse = false
    @Published var launchAtLogin: Bool
    enum Destination: Hashable {
        case page(String), general, trigger, appearance, importing, about
    }

    @Published var destination: Destination = .page(PageScope.global.key) {
        didSet {
            if destination != .trigger && capturingMouse { cancelMouseCapture() }
        }
    }
    @Published private(set) var importPlan: QuickerImporter.Plan?
    @Published private(set) var scanError: String?
    @Published private(set) var scanning = false
    @Published private(set) var importedCount: Int?

    private var cancellables: Set<AnyCancellable> = []

    init(store: ConfigStore, accessibility: AccessibilityManager, input: InputMonitor, editor: ActionEditorController) {
        self.store = store
        self.accessibility = accessibility
        self.input = input
        self.editor = editor
        self.config = store.config
        self.isTrusted = accessibility.isTrusted
        self.listening = input.isRunning
        self.launchAtLogin = SMAppService.mainApp.status == .enabled

        store.$config.sink { [weak self] config in
            guard let self else { return }
            self.config = config
            if case .page(let key) = self.destination, !config.pages.contains(where: { $0.id == key }) {
                self.destination = .page(PageScope.global.key)
            }
        }.store(in: &cancellables)
        input.$isRunning.removeDuplicates().sink { [weak self] running in
            guard let self else { return }
            if self.capturingMouse { self.cancelMouseCapture() }
            self.listening = running
        }.store(in: &cancellables)
        accessibility.$isTrusted.sink { [weak self] in self?.isTrusted = $0 }.store(in: &cancellables)
    }

    func update(_ transform: (inout AppConfig) -> Void) {
        store.update(transform)
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            HUDToastController.shared.show(icon: "exclamationmark.triangle.fill", message: "开机启动设置失败：\(error.localizedDescription)", style: .error)
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    func retryInput() {
        if accessibility.refreshStatus() { input.start() }
    }

    func assignShortcut(_ key: HotkeySpec?, to field: WritableKeyPath<TriggerConfig, HotkeySpec?>) {
        shortcutConflict = nil
        guard key != config.trigger[keyPath: field] else { return }
        if let key {
            if config.trigger.panelHotkey == key { shortcutConflict = "呼出面板" }
            else if config.trigger.searchHotkey == key { shortcutConflict = "搜索动作" }
            else { shortcutConflict = config.allActions.first { $0.hotkey == key }?.title }
            if shortcutConflict != nil { return }
        }
        update { $0.trigger[keyPath: field] = key }
    }

    func captureMouseButton() {
        guard !capturingMouse else { return }
        capturingMouse = true
        if listening {
            input.captureNextMouseButton { [weak self] in self?.finishCapture($0) }
        } else {
            // AppKit can record inside our own window before system-wide access is granted.
            localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: .otherMouseDown) { [weak self] event in
                guard let self, event.window?.isKeyWindow == true else { return event }
                return self.consumeLocalMouse(event) ? nil : event
            }
        }
    }

    func consumeLocalMouse(_ event: NSEvent) -> Bool {
        guard localMouseMonitor != nil, event.type == .otherMouseDown, event.buttonNumber >= 2 else { return false }
        finishCapture(event.buttonNumber)
        return true
    }

    private func finishCapture(_ button: Int) {
        guard capturingMouse else { return }
        cancelMouseCapture()
        update { $0.trigger.mouseButton = button }
    }

    func cancelMouseCapture() {
        if let localMouseMonitor { NSEvent.removeMonitor(localMouseMonitor) }
        localMouseMonitor = nil
        capturingMouse = false
        input.cancelMouseCapture()
    }

    // A scan belongs to this settings window, including while the user checks another page.
    func scanForImport() async {
        guard !scanning else { return }
        scanning = true
        defer { scanning = false }
        scanError = nil
        importPlan = nil
        importedCount = nil
        let apps = await AppCatalog.scan()
        let iconsDirectory = store.iconsDirectory
        do {
            importPlan = try await Task.detached(priority: .userInitiated) {
                try QuickerImporter.makePlan(iconsDirectory: iconsDirectory, apps: apps)
            }.value
        } catch {
            scanError = error.localizedDescription
        }
    }

    func importActions() {
        guard let importPlan, importedCount == nil else { return }
        let count = QuickerImporter.apply(importPlan, to: store)
        if store.lastError == nil { importedCount = count }
    }

    func gridHandlers() -> ActionGridHandlers {
        ActionGridHandlers(
            tap: { [weak self] in self?.editor.edit($0) },
            edit: { [weak self] in self?.editor.edit($0) },
            add: { [weak self] scope, index in self?.editor.create(in: scope, at: index) },
            duplicate: { [weak self] action in
                guard let self, let loc = self.config.location(of: action.id) else { return }
                let scope = self.config.pages[loc.page].scope
                self.update { $0.upsert(action.duplicated(), into: scope) }
            },
            delete: { [weak self] action in self?.store.deleteWithUndo(action.id) },
            move: { [weak self] id, scope, index in self?.update { $0.move(actionID: id, to: scope, at: index) } },
            dropItems: { [weak self] providers, scope, index in
                guard let self else { return }
                ActionFactory.handleDrop(providers, scope: scope, index: index, store: self.store)
            },
            moveTargets: config.pages.map(\.scope)
        )
    }

    /// Physical memory footprint, the number Activity Monitor shows as "Memory".
    static func memoryFootprintMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }
        return Double(info.phys_footprint) / 1_048_576
    }
}
