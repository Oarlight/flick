import AppKit
import ApplicationServices
import Carbon.HIToolbox
import OSLog

/// Synthesized keyboard input + clipboard round-trips (paste text, read selection) for the frontmost app.
@MainActor
public enum KeyboardBridge {
    /// Tag on every synthesized event so InputMonitor never re-triggers on our own keystrokes.
    public nonisolated static let syntheticEventTag: Int64 = 0x5150_4144 // "QPAD"

    private static let logger = Logger(subsystem: "com.nidhogg.quickpad", category: "KeyboardBridge")

    public static func send(_ spec: HotkeySpec) {
        send(keyCode: CGKeyCode(spec.keyCode), flags: ModifierKey.cgEventFlags(for: spec.modifiers))
    }

    public static func send(keyCode: CGKeyCode, flags: CGEventFlags = []) {
        guard let source = CGEventSource(stateID: .hidSystemState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false) else {
            logger.error("Failed to synthesize key event \(keyCode)")
            return
        }
        down.flags = flags
        up.flags = flags
        down.setIntegerValueField(.eventSourceUserData, value: syntheticEventTag)
        up.setIntegerValueField(.eventSourceUserData, value: syntheticEventTag)
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }

    /// Pastes `text` via the clipboard, then restores the user's previous clipboard contents.
    public static func paste(_ text: String, pressReturn: Bool) async {
        let pasteboard = NSPasteboard.general
        let snapshot = PasteboardSnapshot(pasteboard)
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        send(keyCode: CGKeyCode(kVK_ANSI_V), flags: .maskCommand)
        if pressReturn {
            try? await Task.sleep(for: .milliseconds(60))
            send(keyCode: CGKeyCode(kVK_Return))
        }
        // Target apps read the pasteboard asynchronously; give them time before restoring.
        try? await Task.sleep(for: .milliseconds(350))
        snapshot.restore(to: pasteboard)
    }

    /// Selected text in the frontmost app: Accessibility first (no side effects), ⌘C fallback.
    public static func selectedText() async -> String {
        if let text = selectedTextViaAccessibility(), !text.isEmpty {
            return text
        }
        let pasteboard = NSPasteboard.general
        let snapshot = PasteboardSnapshot(pasteboard)
        let before = pasteboard.changeCount
        send(keyCode: CGKeyCode(kVK_ANSI_C), flags: .maskCommand)
        for _ in 0..<12 {
            try? await Task.sleep(for: .milliseconds(25))
            if pasteboard.changeCount != before { break }
        }
        guard pasteboard.changeCount != before else { return "" }
        let text = pasteboard.string(forType: .string) ?? ""
        snapshot.restore(to: pasteboard)
        return text
    }

    private static func selectedTextViaAccessibility() -> String? {
        let system = AXUIElementCreateSystemWide()
        // Runs on the main thread next to the event tap: never wait on a hung app for long.
        AXUIElementSetMessagingTimeout(system, 0.25)
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(system, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let element = focused, CFGetTypeID(element) == AXUIElementGetTypeID() else {
            return nil
        }
        var value: CFTypeRef?
        // swiftlint:disable:next force_cast
        let focusedElement = element as! AXUIElement
        AXUIElementSetMessagingTimeout(focusedElement, 0.25)
        guard AXUIElementCopyAttributeValue(focusedElement, kAXSelectedTextAttribute as CFString, &value) == .success else {
            return nil
        }
        return value as? String
    }
}

/// Full copy of every pasteboard item/type so the user's clipboard survives our temporary writes.
@MainActor
struct PasteboardSnapshot {
    private let items: [[NSPasteboard.PasteboardType: Data]]

    init(_ pasteboard: NSPasteboard) {
        items = (pasteboard.pasteboardItems ?? []).map { item in
            var dict: [NSPasteboard.PasteboardType: Data] = [:]
            for type in item.types {
                if let data = item.data(forType: type) { dict[type] = data }
            }
            return dict
        }
    }

    func restore(to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        guard !items.isEmpty else { return }
        let restored: [NSPasteboardItem] = items.map { dict in
            let item = NSPasteboardItem()
            for (type, data) in dict { item.setData(data, forType: type) }
            return item
        }
        pasteboard.writeObjects(restored)
    }
}
