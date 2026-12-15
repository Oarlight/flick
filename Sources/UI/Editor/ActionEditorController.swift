import AppKit
import SwiftUI

/// One editor window at a time; the window and its view tree are released when it closes.
@MainActor
final class ActionEditorController: NSObject, NSWindowDelegate {
    private let store: ConfigStore
    private let suspendHotkeys: (Bool) -> Void
    private var window: NSWindow?
    private(set) weak var activeModel: ActionEditorModel?

    func mayCloseEditor() -> Bool {
        guard let window else { return true }
        if window.attachedSheet != nil {
            window.makeKeyAndOrderFront(nil)
            return false
        }
        return windowShouldClose(window)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard sender === window, activeModel?.hasChanges == true else { return true }
        sender.makeKeyAndOrderFront(nil)
        let alert = NSAlert()
        alert.messageText = "放弃未保存的修改？"
        alert.informativeText = "继续编辑可以保留当前草稿。"
        alert.addButton(withTitle: "继续编辑")
        alert.addButton(withTitle: "放弃修改").hasDestructiveAction = true
        return alert.runModal() == .alertSecondButtonReturn
    }

    init(store: ConfigStore, suspendHotkeys: @escaping (Bool) -> Void) {
        self.store = store
        self.suspendHotkeys = suspendHotkeys
    }

    func edit(_ action: QuickAction) {
        guard let loc = store.config.location(of: action.id) else { return }
        open(draft: action, isNew: false, scope: store.config.pages[loc.page].scope, index: loc.index)
    }

    func create(in scope: PageScope, at index: Int) {
        open(draft: QuickAction(title: "", steps: []), isNew: true, scope: scope, index: index)
    }

    private func open(draft: QuickAction, isNew: Bool, scope: PageScope, index: Int) {
        if let window {
            guard mayCloseEditor() else { return }
            window.close()
        }
        let actionID = draft.id
        let model = ActionEditorModel(draft: draft, isNew: isNew, scope: scope) { [weak store] hotkey in
            guard let config = store?.config else { return nil }
            if config.trigger.panelHotkey == hotkey { return "呼出面板" }
            if config.trigger.searchHotkey == hotkey { return "搜索动作" }
            return config.allActions.first { $0.id != actionID && $0.hotkey == hotkey }?.title
        }
        activeModel = model
        let view = ActionEditorView(
            model: model,
            iconsDirectory: store.iconsDirectory,
            onSave: { [weak self, weak model] in
                guard let self, let model, model.canSave else { return }
                var action = model.draft
                action.title = action.title.trimmingCharacters(in: .whitespaces)
                guard self.store.update({ $0.upsert(action, into: scope, at: index) }) else { return }
                self.window?.close()
            },
            onCancel: { [weak self] in self?.window?.performClose(nil) },
            onDelete: { [weak self] in
                guard self?.store.deleteWithUndo(actionID) == true else { return }
                self?.window?.close()
            }
        )
        .environment(\.hotkeySuspender, { [weak self] in self?.suspendHotkeys($0) })

        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: ActionEditorView.size),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = isNew ? "新建动作" : "编辑动作"
        window.isReleasedWhenClosed = false
        let host = NSHostingController(rootView: view)
        host.sizingOptions = [.preferredContentSize, .minSize, .maxSize]
        window.contentViewController = host
        window.setContentSize(host.view.fittingSize)
        window.delegate = self
        window.center()
        self.window = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        guard let closing = notification.object as? NSWindow, closing === window else { return }
        closing.contentViewController = nil
        activeModel = nil
        window = nil
        NSApp.yieldFocusIfIdle(closing: closing)
    }
}
