import AppKit
import SwiftUI

/// The action library and preferences share one sidebar and one window lifetime.
@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private let store: ConfigStore
    private let accessibility: AccessibilityManager
    private let input: InputMonitor
    private let editor: ActionEditorController
    private var window: NSWindow?
    private weak var model: SettingsModel?

    init(store: ConfigStore, accessibility: AccessibilityManager, input: InputMonitor, editor: ActionEditorController) {
        self.store = store
        self.accessibility = accessibility
        self.input = input
        self.editor = editor
    }

    func show(triggers: Bool = false) {
        if window == nil { build() }
        if triggers { model?.destination = .trigger }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    private func build() {
        let model = SettingsModel(store: store, accessibility: accessibility, input: input, editor: editor)
        if !input.isRunning { model.destination = .trigger }
        self.model = model
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: SettingsView.size),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.title = "Flick 设置"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        let host = NSHostingController(rootView: SettingsView(model: model).ignoresSafeArea(.container, edges: .top))
        host.sizingOptions = []
        window.contentViewController = host
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentMinSize = NSSize(width: 768, height: 490)
        window.setContentSize(SettingsView.size)
        window.center()
        self.window = window
    }

    func windowWillClose(_ notification: Notification) {
        model?.cancelMouseCapture()
        let closing = window
        window?.contentViewController = nil
        window = nil
        NSApp.yieldFocusIfIdle(closing: closing)
    }
}

extension NSApplication {
    /// Flick is a menu-bar app: once its last window closes, hand focus back to the previous app.
    /// (Not `hide(nil)`: that would also hide a pinned panel.)
    @MainActor
    func yieldFocusIfIdle(closing: NSWindow?) {
        let stillOpen = windows.contains { $0 !== closing && $0.isVisible && $0.styleMask.contains(.titled) }
        if !stillOpen { FrontAppTracker.shared.returnFocus() }
    }
}
