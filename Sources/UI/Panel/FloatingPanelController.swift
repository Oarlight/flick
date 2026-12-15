import AppKit
import Carbon.HIToolbox
import Combine
import SwiftUI

public enum PanelPlacement {
    /// Centers the panel on `anchor`, clamped inside `visibleFrame` (global AppKit coordinates).
    public static func frame(size: CGSize, anchor: CGPoint, visibleFrame: CGRect, margin: CGFloat = 8) -> CGRect {
        let minX = visibleFrame.minX + margin
        let maxX = max(minX, visibleFrame.maxX - size.width - margin)
        let minY = visibleFrame.minY + margin
        let maxY = max(minY, visibleFrame.maxY - size.height - margin)
        let x = min(max(anchor.x - size.width / 2, minX), maxX)
        let y = min(max(anchor.y - size.height / 2, minY), maxY)
        return CGRect(origin: CGPoint(x: x, y: y), size: size)
    }
}

/// Search temporarily takes key status without activating Flick.
private final class QuickPadPanel: NSPanel {
    var searching = false
    override var canBecomeKey: Bool { searching }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if let editor = firstResponder as? NSTextView,
           event.modifierFlags.intersection([.command, .option, .control, .shift]) == .command {
            switch event.charactersIgnoringModifiers {
            case "a": editor.selectAll(nil)
            case "c": editor.copy(nil)
            case "x": editor.cut(nil)
            case "v": editor.pasteAsPlainText(nil)
            default: return super.performKeyEquivalent(with: event)
            }
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class FloatingPanelController {
    struct Callbacks {
        var run: @MainActor (QuickAction, RunContext) -> Void
        var openSettings: () -> Void
        var openTriggers: () -> Void
        var editAction: (QuickAction) -> Void
        var newAction: (_ scope: PageScope, _ index: Int) -> Void
    }

    private let store: ConfigStore
    private let input: InputMonitor
    private let callbacks: Callbacks
    let model: PanelModel

    private var panel: QuickPadPanel?
    private var dragFrame: NSRect?
    private var targetApp: NSRunningApplication?
    private var outsideClickMonitor: Any?
    private var localClickMonitor: Any?
    private var cancellables: Set<AnyCancellable> = []

    var isVisible: Bool { panel?.isVisible ?? false }

    init(store: ConfigStore, input: InputMonitor, callbacks: Callbacks) {
        self.store = store
        self.input = input
        self.callbacks = callbacks
        self.model = PanelModel(config: store.config)

        store.$config
            .dropFirst()
            .sink { [weak self] config in
                guard let self else { return }
                self.model.apply(config)
                self.applyAppearance()
                self.resizeKeepingTop()
            }
            .store(in: &cancellables)

        // A pinned panel (or ⌘Tab while open) follows the app the user switches to.
        FrontAppTracker.shared.$lastExternalApp
            .dropFirst()
            .sink { [weak self] app in
                guard let self, self.isVisible, let app else { return }
                self.setTarget(app)
            }
            .store(in: &cancellables)
    }

    private func setTarget(_ app: NSRunningApplication?) {
        targetApp = app
        model.contextApp = PanelModel.ContextApp(bundleID: app?.bundleIdentifier, name: app?.localizedName ?? "")
        resizeKeepingTop()
    }

    // MARK: Show / hide

    func toggle(at point: CGPoint) {
        isVisible ? dismiss() : show(at: point)
    }

    func show(at point: CGPoint, searching: Bool = false) {
        if isVisible {
            if searching { setQuery("") }
            return
        }
        setTarget(FrontAppTracker.shared.targetApp)
        model.query = searching ? "" : nil
        let screen = NSScreen.screens.first { $0.frame.contains(point) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        model.heightLimit = visible.height - 16

        let panel = ensurePanel()
        panel.searching = searching
        applyAppearance()
        let frame = PanelPlacement.frame(
            size: model.panelSize,
            anchor: point,
            visibleFrame: visible
        )
        panel.setFrame(frame, display: true)
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        panel.alphaValue = reduceMotion ? 1 : 0
        if NSApp.isHidden { NSApp.unhideWithoutActivation() }
        if searching { panel.makeKeyAndOrderFront(nil) } else { panel.orderFrontRegardless() }
        if !reduceMotion {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.10
                panel.animator().alphaValue = 1
            }
        }
        installMonitors()
    }

    func dismiss() {
        removeMonitors()
        finishDrag()
        model.isPinned = false
        model.query = nil
        panel?.orderOut(nil)
        panel?.searching = false
    }

    // MARK: Panel construction

    private func ensurePanel() -> QuickPadPanel {
        if let panel { return panel }
        let panel = QuickPadPanel(
            contentRect: CGRect(origin: .zero, size: model.panelSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        panel.isFloatingPanel = true
        panel.level = .popUpMenu
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]

        let root = PanelView(
            model: model,
            handlers: gridHandlers(),
            onRunSearchResult: { [weak self] in self?.run($0) },
            onTogglePin: { [weak self] in self?.model.isPinned.toggle() },
            onOpenSettings: { [weak self] in
                self?.dismiss()
                self?.callbacks.openSettings()
            },
            onQueryChange: { [weak self] query in
                guard let self else { return }
                if query != nil, !self.model.isSearching, !self.input.isRunning {
                    self.dismiss()
                    self.callbacks.openTriggers()
                } else {
                    self.setQuery(query)
                }
            },
            onCreateAppPage: { [weak self] in self?.createPageForContextApp() }
        )
        let hosting = NSHostingView(rootView: root)
        hosting.sizingOptions = []
        panel.contentView = hosting
        self.panel = panel
        return panel
    }

    private func gridHandlers() -> ActionGridHandlers {
        ActionGridHandlers(
            tap: { [weak self] in self?.run($0) },
            edit: { [weak self] action in
                self?.dismissUnlessPinned()
                self?.callbacks.editAction(action)
            },
            add: { [weak self] scope, index in
                self?.dismissUnlessPinned()
                self?.callbacks.newAction(scope, index)
            },
            duplicate: { [weak self] action in
                guard let self, let loc = self.store.config.location(of: action.id) else { return }
                let scope = self.store.config.pages[loc.page].scope
                self.store.update { $0.upsert(action.duplicated(), into: scope) }
            },
            delete: { [weak self] action in
                self?.store.deleteWithUndo(action.id)
            },
            move: { [weak self] id, scope, index in
                self?.store.update { $0.move(actionID: id, to: scope, at: index) }
            },
            dropItems: { [weak self] providers, scope, index in
                guard let self else { return }
                ActionFactory.handleDrop(providers, scope: scope, index: index, store: self.store)
            },
            beginDrag: { [weak self] id in
                guard let self else { return }
                self.dragFrame = self.panel?.frame
                self.model.beginDrag(id)
            },
            endDrag: { [weak self] in self?.finishDrag() },
            hoverSlot: { [weak self] scope, index, entered in
                guard let model = self?.model, model.arranging else { return }
                if entered { model.destination = (scope, index) }
                else if model.destination?.scope == scope && model.destination?.index == index { model.destination = nil }
            },
            expand: { [weak self] scope in
                guard let self, self.model.arranging else { return }
                self.model.expandedScope = scope
                self.resizeKeepingTop()
            },
            moveTargets: [.global, .common]
        )
    }

    private func finishDrag() {
        guard model.arranging else { return }
        model.endDrag()
        resizeKeepingTop()
        dragFrame = nil
    }

    private func applyAppearance() {
        switch model.config.panel.appearance {
        case .system: panel?.appearance = nil
        case .light: panel?.appearance = NSAppearance(named: .aqua)
        case .dark: panel?.appearance = NSAppearance(named: .darkAqua)
        }
    }

    private func resizeKeepingTop() {
        guard let panel, panel.isVisible else { return }
        let visible = panel.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? panel.frame.insetBy(dx: -8, dy: -8)
        if model.heightLimit != visible.height - 16 { model.heightLimit = visible.height - 16 }
        let size = model.panelSize
        let origin = dragFrame ?? panel.frame
        guard panel.frame.size != size || origin.maxY != panel.frame.maxY else { return }
        let anchor = CGPoint(x: origin.minX + size.width / 2, y: origin.maxY - size.height / 2)
        let frame = PanelPlacement.frame(size: size, anchor: anchor, visibleFrame: visible)
        panel.setFrame(frame, display: true)
    }

    // MARK: Running

    private func run(_ action: QuickAction) {
        let context = RunContext(anchor: NSEvent.mouseLocation, targetApp: targetApp)
        let needsDelay = action.primaryStep?.needsPanelHiddenFirst ?? false
        dismissUnlessPinned()
        if needsDelay {
            // Let the panel leave the screen before screenshots / synthesized keys.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) { [execute = callbacks.run] in
                execute(action, context)
            }
        } else {
            callbacks.run(action, context)
        }
    }

    private func dismissUnlessPinned() {
        if model.isPinned {
            setQuery(nil)
        } else {
            dismiss()
        }
    }

    private func createPageForContextApp() {
        guard let bundleID = model.contextApp.bundleID else { return }
        let scope = PageScope.app(bundleID: bundleID, name: model.contextApp.name)
        store.update { $0.ensurePage(scope) }
    }

    // MARK: Keyboard (via event tap) and outside clicks

    private func setQuery(_ query: String?) {
        if query == nil, let panel, panel.isKeyWindow {
            panel.makeFirstResponder(nil)
            panel.resignKey()
        }
        panel?.searching = query != nil
        model.query = query
        resizeKeepingTop()
    }

    private func installMonitors() {
        removeMonitors()
        model.optionHeld = NSEvent.modifierFlags.contains(.option)
        input.onOptionChanged = { [weak self] held in
            guard let self, self.model.optionHeld != held else { return }
            self.model.optionHeld = held
        }
        input.keyInterceptor = { [weak self] press in
            self?.handleKey(press) ?? false
        }
        localClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            if let self, !self.model.isPinned, let window = event.window,
               window !== self.panel, window.styleMask.contains(.titled) { self.dismiss() }
            return event
        }
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseUp, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, !self.model.isPinned, let panel = self.panel, panel.isVisible else { return }
                if !panel.frame.contains(NSEvent.mouseLocation) {
                    self.dismiss()
                }
            }
        }
    }

    private func removeMonitors() {
        input.onOptionChanged = nil
        model.optionHeld = false
        input.keyInterceptor = nil
        if let localClickMonitor { NSEvent.removeMonitor(localClickMonitor) }
        localClickMonitor = nil
        if let monitor = outsideClickMonitor {
            NSEvent.removeMonitor(monitor)
            outsideClickMonitor = nil
        }
    }

    /// Returns true when the key was consumed by the panel.
    private func handleKey(_ press: InputMonitor.KeyPress) -> Bool {
        if model.arranging { return false }
        // Before AppKit installs the field editor, keep immediate Space → text → Return working.
        if model.isSearching, panel?.isKeyWindow == true, panel?.firstResponder is NSTextView { return false }
        // Our own windows (editor, input prompt) are focused: let them have the keyboard.
        if NSApp.isActive, NSApp.keyWindow != nil { return false }
        // Leave ⌘/⌃ shortcuts and any registered global hotkey to the system / InputMonitor.
        if press.modifiers.contains(.command) || press.modifiers.contains(.control) { return false }
        if input.hotkeys[HotkeySpec(keyCode: press.keyCode, modifiers: press.modifiers)] != nil { return false }

        switch Int(press.keyCode) {
        case kVK_Escape:
            if model.isSearching {
                setQuery(nil)
            } else {
                dismiss()
            }
            return true
        default:
            break
        }

        if model.isSearching {
            return handleSearchKey(press)
        }

        if press.keyCode == UInt16(kVK_Space) || press.characters == "/" {
            setQuery("")
            return true
        }
        if model.config.panel.showKeyTips {
            guard press.modifiers.isEmpty || press.modifiers == [.option] else { return false }
            if let action = model.action(forKeyTip: press.characters) {
                if !press.isRepeat { run(action) }
                return true
            }
            return false
        }
        // Without key tips, typing starts a search right away.
        if let scalar = press.characters.unicodeScalars.first, CharacterSet.alphanumerics.contains(scalar) {
            setQuery(press.characters.lowercased())
            return true
        }
        return false
    }

    private func handleSearchKey(_ press: InputMonitor.KeyPress) -> Bool {
        let results = model.searchResults
        switch Int(press.keyCode) {
        case kVK_Return, kVK_ANSI_KeypadEnter:
            if model.searchSelection < results.count {
                run(results[model.searchSelection])
            }
        case kVK_Delete:
            if var query = model.query, !query.isEmpty {
                query.removeLast()
                setQuery(query)
            } else {
                setQuery(nil)
            }
        case kVK_LeftArrow, kVK_UpArrow:
            model.selectResult(by: -1)
        case kVK_RightArrow, kVK_DownArrow:
            model.selectResult(by: 1)
        case kVK_Tab:
            model.selectResult(by: press.modifiers.contains(.shift) ? -1 : 1, wrap: true)
        default:
            let text = press.characters
            guard !text.isEmpty, let scalar = text.unicodeScalars.first,
                  !CharacterSet.controlCharacters.contains(scalar) else {
                return true
            }
            setQuery((model.query ?? "") + text.lowercased())
        }
        return true
    }
}
