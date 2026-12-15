import AppKit

/// A URL may select an existing action, but never supply steps or authorize a run.
@MainActor
enum ExternalActionRequest {
    static func resolve(_ url: URL, actions: [QuickAction]) -> QuickAction? {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              ["flick", "quickpad"].contains(parts.scheme?.lowercased() ?? ""),
              parts.host == "run", parts.user == nil, parts.password == nil, parts.port == nil,
              parts.path.isEmpty || parts.path == "/",
              let items = parts.queryItems, items.count == 1, items[0].name == "name",
              let name = items[0].value, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return nil }
        let matches = actions.filter { $0.title == name }
        return matches.count == 1 ? matches.first : nil
    }

    static func prompt(for action: QuickAction) -> NSAlert {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "允许外部链接运行「\(action.title)」吗？"
        let steps = action.steps.map { $0.kind.type.title }.joined(separator: " → ")
        alert.informativeText = "仅在你主动打开链接并信任此动作时运行。\n\n\(steps)"
        alert.addButton(withTitle: "取消").keyEquivalent = "\r"
        alert.addButton(withTitle: "仅运行一次").keyEquivalent = ""
        return alert
    }

    static func authorize(_ action: QuickAction, present: (NSAlert) -> NSApplication.ModalResponse) -> Bool {
        let alert = prompt(for: action)
        // A typing user must never accept an unexpected URL prompt by pressing Return.
        let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.window === alert.window, [36, 76, 53].contains(event.keyCode) else { return event }
            alert.buttons[0].performClick(nil)
            return nil
        }
        defer { if let monitor { NSEvent.removeMonitor(monitor) } }
        return present(alert) == .alertSecondButtonReturn
    }
}
