import AppKit
import Combine
import OSLog

@main
@MainActor
final class QuickPadAppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let logger = Logger(subsystem: "com.nidhogg.quickpad", category: "App")

    private var store: ConfigStore!
    private var accessibility: AccessibilityManager!
    private var input: InputMonitor!
    private var runner: ActionRunner!
    private var panel: FloatingPanelController!
    private var editor: ActionEditorController!
    private var settings: SettingsWindowController!

    private var statusItem: NSStatusItem?
    private var cancellables: Set<AnyCancellable> = []

    static func main() {
        let app = NSApplication.shared
        let delegate = QuickPadAppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }

    // AppKit can deliver a launch URL before didFinishLaunching. Wire its handlers first.
    func applicationWillFinishLaunching(_ notification: Notification) {
        // Unit tests use the app as host; keep it inert there.
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil { return }

        store = ConfigStore()
        accessibility = AccessibilityManager()
        input = InputMonitor()
        runner = ActionRunner()
        editor = ActionEditorController(store: store) { [weak self] suspended in
            self?.input.suspendHotkeys(suspended)
        }
        settings = SettingsWindowController(store: store, accessibility: accessibility, input: input, editor: editor)
        panel = FloatingPanelController(
            store: store,
            input: input,
            callbacks: .init(
                run: runner.run,
                openSettings: { [weak self] in self?.settings.show() },
                openTriggers: { [weak self] in self?.settings.show(triggers: true) },
                editAction: { [weak self] in self?.editor.edit($0) },
                newAction: { [weak self] scope, index in self?.editor.create(in: scope, at: index) }
            )
        )

        setupStatusItem()
        bind()
        startInput()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        editor?.mayCloseEditor() == false ? .terminateCancel : .terminateNow
    }

    func applicationWillTerminate(_ notification: Notification) {
        input?.stop()
        accessibility?.stopPolling()
    }

    /// Re-opening the app from Finder/Spotlight shows settings — the only way in for a menu-bar app.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        settings?.show()
        return false
    }

    /// flick://panel · flick://search · flick://settings · flick://run?name=截图
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where ["flick", "quickpad"].contains(url.scheme?.lowercased() ?? "") {
            let point = NSEvent.mouseLocation
            switch url.host() {
            case "panel": panel.show(at: point)
            case "search": showSearch()
            case "settings": settings.show()
            case "run":
                guard NSApp.modalWindow == nil else { return }
                guard let action = ExternalActionRequest.resolve(url, actions: store.config.allActions) else {
                    HUDToastController.shared.show(icon: "questionmark.circle", message: "链接无效、动作不存在或有重名，请在面板中选择")
                    return
                }
                let context = RunContext(targetApp: FrontAppTracker.shared.targetApp)
                if panel.isVisible { panel.dismiss() }
                input.suspendHotkeys(true)
                defer { input.suspendHotkeys(false) }
                NSApp.activate()
                guard ExternalActionRequest.authorize(action, present: { $0.runModal() }),
                      ExternalActionRequest.resolve(url, actions: store.config.allActions) == action else { return }
                runner.run(action, context: context)
                return
            default:
                logger.warning("Unknown Flick URL host")
            }
        }
    }

    // MARK: Wiring

    private func bind() {
        input.onMouseTrigger = { [weak self] point in self?.panel.toggle(at: point) }
        input.onDoubleTap = { [weak self] in self?.panel.toggle(at: NSEvent.mouseLocation) }

        store.$config
            .sink { [weak self] config in self?.applyTriggers(config) }
            .store(in: &cancellables)

        accessibility.onTrustChanged = { [weak self] trusted in
            guard let self else { return }
            if trusted { self.input.start() } else { self.input.stop() }
        }

        store.$lastError.compactMap { $0 }.sink { message in
            HUDToastController.shared.show(icon: "exclamationmark.triangle.fill", message: message, style: .error)
        }.store(in: &cancellables)
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        if accessibility != nil { startInput() }
    }

    private func applyTriggers(_ config: AppConfig) {
        input.mouseButton = config.trigger.mouseButton
        input.interceptMouse = config.trigger.interceptMouse
        input.doubleTapModifier = config.trigger.doubleTap

        var hotkeys: [HotkeySpec: () -> Void] = [:]
        for action in config.allActions {
            guard let hotkey = action.hotkey else { continue }
            let id = action.id
            hotkeys[hotkey] = { [weak self] in
                guard let self, let current = self.store.config.action(id: id) else { return }
                self.runner.run(current)
            }
        }
        if let key = config.trigger.panelHotkey {
            hotkeys[key] = { [weak self] in self?.panel.toggle(at: NSEvent.mouseLocation) }
        }
        if let key = config.trigger.searchHotkey {
            hotkeys[key] = { [weak self] in self?.panel.show(at: NSEvent.mouseLocation, searching: true) }
        }
        input.hotkeys = hotkeys

        var paths = Set<String>()
        for action in config.allActions {
            if case .open(let path)? = action.primaryStep { paths.insert(path) }
            if case .image(let path) = action.icon { paths.insert(path) }
        }
        AppIconCache.shared.prune(keepingPaths: paths)
    }

    @objc private func startInput() {
        if accessibility.refreshStatus() { input.start() }
    }

    // MARK: Status item

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item
        // Use the same silhouette at every permission state. macOS tints the template.
        let icon = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            let mark = NSBezierPath()
            mark.move(to: NSPoint(x: 12, y: 1.5))
            for point in [NSPoint(x: 9.5, y: 7.5), NSPoint(x: 15, y: 7.5),
                          NSPoint(x: 6, y: 16.5), NSPoint(x: 8.5, y: 10.5),
                          NSPoint(x: 3, y: 10.5)] {
                mark.line(to: point)
            }
            mark.close()
            NSColor.black.set()
            mark.fill()
            mark.lineJoinStyle = .round
            mark.lineWidth = 1
            mark.stroke()
            return true
        }
        icon.isTemplate = true
        icon.accessibilityDescription = "Flick"
        item.button?.image = icon
        item.button?.toolTip = "Flick"
    }

    /// Menu is rebuilt on open so it always reflects the current trigger and permission state.
    func menuNeedsUpdate(_ menu: NSMenu) {
        startInput()
        menu.removeAllItems()
        let config = store.config

        if !accessibility.isTrusted {
            menu.addItem(item("开启辅助功能权限…", symbol: "exclamationmark.shield", action: #selector(openAccessibility)))
            menu.addItem(.separator())
        } else if !input.isRunning {
            menu.addItem(item("监听未启动，点此重试", symbol: "arrow.clockwise", action: #selector(startInput)))
            menu.addItem(.separator())
        }

        let summary = NSMenuItem(title: "呼出：\(triggerSummary(config.trigger))", action: nil, keyEquivalent: "")
        summary.isEnabled = false
        menu.addItem(summary)
        menu.addItem(item("在光标处显示面板", symbol: "square.grid.2x2", action: #selector(showPanel)))
        menu.addItem(item("搜索动作", symbol: "magnifyingglass", action: #selector(showSearch)))
        menu.addItem(.separator())
        menu.addItem(item("新建动作…", symbol: "plus", action: #selector(newAction)))
        menu.addItem(item("设置…", symbol: "gearshape", action: #selector(openSettings), key: ","))
        if let error = store.lastError {
            let errorItem = NSMenuItem(title: "⚠︎ \(error)", action: #selector(openSettings), keyEquivalent: "")
            errorItem.target = self
            menu.addItem(errorItem)
        }
        menu.addItem(.separator())
        menu.addItem(item("退出 Flick", symbol: nil, action: #selector(quit), key: "q"))
    }

    private func triggerSummary(_ trigger: TriggerConfig) -> String {
        var parts: [String] = []
        if trigger.mouseButton != nil { parts.append(KeyCodeMap.mouseButtonLabel(for: trigger.mouseButton)) }
        if trigger.doubleTap != .off { parts.append(trigger.doubleTap.displayName) }
        if let key = trigger.panelHotkey { parts.append(key.displayText) }
        return parts.isEmpty ? "未设置" : parts.joined(separator: " / ")
    }

    private func item(_ title: String, symbol: String?, action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        if let symbol { item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
        return item
    }

    @objc private func openAccessibility() { accessibility.openSystemSettings() }
    @objc private func showPanel() { panel.show(at: NSEvent.mouseLocation) }
    @objc private func showSearch() {
        startInput()
        guard input.isRunning else {
            settings.show(triggers: true)
            return
        }
        panel.show(at: NSEvent.mouseLocation, searching: true)
    }
    @objc private func newAction() { editor.create(in: .global, at: store.config.globalPage.slots.count) }
    @objc private func openSettings() { settings.show() }
    @objc private func quit() { NSApp.terminate(nil) }
}
