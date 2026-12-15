import AppKit
import SwiftUI

/// Small Spotlight-like input field near the cursor for「询问输入」steps. Released after each use.
@MainActor
enum InputPromptController {
    private final class PromptPanel: NSPanel {
        override var canBecomeKey: Bool { true }
    }

    private static var current: (panel: NSPanel, finish: (String?) -> Void)?
    private static var resignObserver: NSObjectProtocol?

    static func ask(prompt: String, initial: String, near anchor: CGPoint) async -> String? {
        current?.finish(nil)
        return await withCheckedContinuation { continuation in
            let panel = PromptPanel(
                contentRect: NSRect(x: 0, y: 0, width: 420, height: 92),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            var finished = false
            let finish: (String?) -> Void = { value in
                guard !finished else { return }
                finished = true
                if let observer = resignObserver {
                    NotificationCenter.default.removeObserver(observer)
                    resignObserver = nil
                }
                panel.orderOut(nil)
                panel.contentViewController = nil
                current = nil
                continuation.resume(returning: value)
            }
            let view = InputPromptView(prompt: prompt, text: initial, onSubmit: { finish($0) }, onCancel: { finish(nil) })
            panel.contentViewController = NSHostingController(rootView: view)
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = true
            panel.level = .modalPanel
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            panel.hidesOnDeactivate = false

            let screen = NSScreen.screens.first { $0.frame.contains(anchor) } ?? NSScreen.main
            let visible = screen?.visibleFrame ?? .zero
            let size = panel.frame.size
            let origin = CGPoint(
                x: min(max(anchor.x - size.width / 2, visible.minX + 12), visible.maxX - size.width - 12),
                y: min(max(anchor.y - size.height / 2, visible.minY + 12), visible.maxY - size.height - 12)
            )
            panel.setFrameOrigin(origin)
            current = (panel, finish)
            // Clicking elsewhere cancels, so the action never hangs on a forgotten prompt.
            resignObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didResignKeyNotification, object: panel, queue: .main
            ) { _ in
                MainActor.assumeIsolated { current?.finish(nil) }
            }
            NSApp.activate(ignoringOtherApps: true)
            panel.makeKeyAndOrderFront(nil)
        }
    }
}

private struct InputPromptView: View {
    let prompt: String
    @State var text: String
    let onSubmit: (String) -> Void
    let onCancel: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(prompt)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
            HStack(spacing: 8) {
                Image(systemName: "text.cursor")
                    .foregroundStyle(.secondary)
                TextField("", text: $text)
                    .textFieldStyle(.plain)
                    .font(.system(size: 17))
                    .focused($focused)
                    .onSubmit { onSubmit(text) }
                Text("↩")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(width: 420, height: 92)
        .background(VisualEffectBackground(material: .popover))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5))
        .onExitCommand(perform: onCancel)
        .onAppear { focused = true }
    }
}
