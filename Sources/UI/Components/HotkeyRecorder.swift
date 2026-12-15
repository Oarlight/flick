import AppKit
import Carbon.HIToolbox
import SwiftUI

private struct HotkeySuspenderKey: EnvironmentKey {
    static let defaultValue: @MainActor (Bool) -> Void = { _ in }
}

extension EnvironmentValues {
    /// Pauses QuickPad's own global hotkeys while a recorder is listening, so the combo reaches the field.
    var hotkeySuspender: @MainActor (Bool) -> Void {
        get { self[HotkeySuspenderKey.self] }
        set { self[HotkeySuspenderKey.self] = newValue }
    }
}

/// Click, press a shortcut, done. Esc cancels, ⌫ clears (when optional).
struct HotkeyRecorder: View {
    @Binding var hotkey: HotkeySpec?
    var placeholder = "点击录制快捷键"
    var compact = false
    var allowsClear = true
    /// Global triggers need a modifier; keystrokes sent to apps may be bare keys (e.g. F5, ↩).
    var requiresModifier = true
    var recordOnAppear = false
    var onCancelRecording: (() -> Void)?

    @State private var recording = false
    @State private var needsModifier = false
    @State private var monitor: Any?
    @Environment(\.hotkeySuspender) private var suspend
    @Environment(\.controlActiveState) private var activeState

    var body: some View {
        HStack(spacing: 6) {
            Button(action: start) {
                HStack(spacing: 6) {
                    if recording {
                        Circle().fill(Color.red).frame(width: 6, height: 6)
                        Text(needsModifier ? "请加上 ⌘、⌥、⌃ 或 ⇧" : "请按下快捷键…").foregroundStyle(Theme.secondary)
                    } else if let hotkey {
                        if compact { Text(hotkey.displayText) } else { KeyCapsView(caps: hotkey.keyCaps) }
                    } else {
                        if !compact { Image(systemName: "keyboard").foregroundStyle(Theme.secondary) }
                        Text(placeholder).foregroundStyle(Theme.secondary)
                    }
                    if !compact || recording { Spacer(minLength: 0) }
                    if recording { PositionKey(text: "esc") }
                }
                .font(.system(size: 12))
                .padding(.horizontal, 8)
                .frame(minWidth: compact && !recording ? (hotkey == nil ? 120 : 100) : 150,
                       maxWidth: compact && !recording ? nil : 216, minHeight: compact ? 30 : 33)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color(nsColor: .textBackgroundColor))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(recording ? Theme.accent : Color.primary.opacity(0.14), lineWidth: recording ? 1.5 : 0.5)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(recording ? "正在录制，按 Esc 取消" : "录制快捷键")
            .accessibilityValue(hotkey?.displayText ?? "未设置")

            if allowsClear, hotkey != nil, !recording {
                Button {
                    hotkey = nil
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .help("清除")
            }
        }
        .onChange(of: activeState, initial: true) { _, state in
            if state != .key { stop() }
            else if recordOnAppear { start() }
        }
        .onDisappear(perform: stop)
    }

    private func start() {
        guard !recording, let window = NSApp.keyWindow else { return }
        recording = true
        needsModifier = false
        suspend(true)
        // Stop before another recorder, text field, or window receives the next event.
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown]) { [weak window] event in
            guard event.type == .keyDown, let window, window.isKeyWindow, event.window === window else {
                stop()
                return event
            }
            handle(event)
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if recording { suspend(false) }
        recording = false
    }

    private func handle(_ event: NSEvent) {
        let modifiers = ModifierKey.from(nsFlags: event.modifierFlags)
        let code = event.keyCode
        if modifiers.isEmpty {
            if code == UInt16(kVK_Escape) { stop(); onCancelRecording?(); return }
            if code == UInt16(kVK_Delete), allowsClear { hotkey = nil; stop(); return }
            if requiresModifier { needsModifier = true; return }
        }
        stop()
        hotkey = HotkeySpec(keyCode: code, modifiers: modifiers)
    }
}
