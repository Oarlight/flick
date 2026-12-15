import AppKit
import SwiftUI

/// Lightweight ephemeral pill toast for OCR / audio switch feedback; releases its panel completely when hidden.
@MainActor
public final class HUDToastController {
    public static let shared = HUDToastController()

    static let deletion = HUDToastController()
    private var panel: NSPanel?
    private var dismissTask: Task<Void, Never>?

    private init() {}

    public enum Style { case info, success, error }

    public func show(icon: String, message: String, style: Style = .info, duration: TimeInterval = 1.8, undo: (() -> Void)? = nil) {
        dismissTask?.cancel()
        panel?.orderOut(nil)
        panel = nil

        let view = HUDToastView(icon: icon, message: message, style: style, undo: undo.map { action in
            { [weak self] in
                self?.dismissTask?.cancel()
                self?.panel?.orderOut(nil)
                self?.panel = nil
                action()
            }
        })
        let hosting = NSHostingController(rootView: view)
        let fittingSize = hosting.view.fittingSize
        let size = CGSize(width: max(fittingSize.width, 132), height: max(fittingSize.height, 36))

        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) }
            ?? NSScreen.main
            ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let origin = CGPoint(
            x: visible.midX - size.width / 2,
            y: visible.maxY - size.height - 28
        )

        let toastPanel = NSPanel(
            contentRect: CGRect(origin: origin, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        toastPanel.level = undo == nil ? .statusBar : .popUpMenu
        toastPanel.isOpaque = false
        toastPanel.backgroundColor = .clear
        toastPanel.hasShadow = true
        toastPanel.ignoresMouseEvents = undo == nil
        toastPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        toastPanel.contentViewController = hosting
        toastPanel.alphaValue = 0

        self.panel = toastPanel
        toastPanel.orderFrontRegardless()

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.14
            toastPanel.animator().alphaValue = 1
        }

        dismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(Int(duration * 1000)))
            guard !Task.isCancelled, let self, let current = self.panel else { return }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.20
                current.animator().alphaValue = 0
            }, completionHandler: { [weak self] in
                Task { @MainActor [weak self] in
                    current.orderOut(nil)
                    current.contentViewController = nil
                    if self?.panel === current { self?.panel = nil }
                }
            })
        }
    }
}

private struct HUDToastView: View {
    let icon: String
    let message: String
    let style: HUDToastController.Style
    let undo: (() -> Void)?

    private var tint: Color {
        switch style {
        case .info: return .accentColor
        case .success: return .green
        case .error: return .orange
        }
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(tint)
            Text(message)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(.primary)
                .lineLimit(2)
                .frame(maxWidth: 420)
            if let undo {
                Button("撤销", action: undo).buttonStyle(.plain)
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.accent)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(
            ZStack {
                VisualEffectBackground(material: .popover, blendingMode: .behindWindow)
                Capsule().fill(Color.primary.opacity(0.03))
            }
            .clipShape(Capsule())
        )
        .overlay(
            Capsule()
                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.7)
        )
    }
}

extension ConfigStore {
    @discardableResult
    func deleteWithUndo(_ id: UUID) -> Bool {
        guard let location = config.location(of: id), let action = config.action(id: id) else { return false }
        let page = config.pages[location.page]
        guard let index = page.slotIndex(of: id), update({ $0.remove(actionID: id) }) else { return false }
        let scope = page.scope
        HUDToastController.deletion.show(icon: "trash", message: "已删除「\(action.title)」", duration: 6, undo: { [weak self] in
            self?.restoreDeleted(action, scope: scope, index: index)
        })
        return true
    }

    func restoreDeleted(_ action: QuickAction, scope: PageScope, index: Int) {
        guard config.action(id: action.id) == nil else { return }
        update { config in
            let slots = config.pages.first { $0.scope == scope }?.slots ?? []
            let occupied = slots.indices.contains(index) && slots[index] != nil
            config.upsert(action, into: scope, at: occupied ? slots.count : index)
        }
    }
}
