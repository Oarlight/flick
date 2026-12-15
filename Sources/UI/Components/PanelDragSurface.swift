import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Use the native session callback even when Esc cancels or the drop is outside the panel.
struct PanelDragSurface: NSViewRepresentable {
    let action: QuickAction
    let handlers: ActionGridHandlers

    func makeNSView(context: Context) -> Surface { Surface() }
    func updateNSView(_ view: Surface, context: Context) { view.content = self }

    final class Surface: NSView, NSDraggingSource {
        var content: PanelDragSurface?
        private var start: NSPoint?
        private var finish: (() -> Void)?

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? {
            if NSApp.currentEvent?.type == .rightMouseDown || NSApp.currentEvent?.modifierFlags.contains(.control) == true { return nil }
            return super.hitTest(point)
        }
        override func mouseDown(with event: NSEvent) { start = event.locationInWindow }
        override func mouseUp(with event: NSEvent) {
            defer { start = nil }
            if start != nil, bounds.contains(convert(event.locationInWindow, from: nil)), let content {
                content.handlers.tap(content.action)
            }
        }
        override func mouseDragged(with event: NSEvent) {
            guard let start, let content,
                  hypot(event.locationInWindow.x - start.x, event.locationInWindow.y - start.y) >= 4 else { return }
            self.start = nil
            let item = NSDraggingItem(pasteboardWriter: content.action.id.uuidString as NSString)
            let renderer = ImageRenderer(content: ActionTileContent(action: content.action))
            renderer.scale = window?.backingScaleFactor ?? 2
            item.setDraggingFrame(bounds, contents: renderer.nsImage)
            finish = content.handlers.endDrag
            content.handlers.beginDrag?(content.action.id)
            let session = beginDraggingSession(with: [item], event: event, source: self)
            session.animatesToStartingPositionsOnCancelOrFail = false
        }
        func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
            context == .withinApplication ? .move : []
        }
        func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
            finish?()
            finish = nil
        }
    }
}

struct RowExpansion: View {
    let scope: PageScope
    let handlers: ActionGridHandlers
    @State private var hovering = false
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "plus")
            if scope == .global || hovering { Text(scope == .global ? "展开全局空行" : "展开当前页空行") }
        }
        .font(.system(size: 10, weight: .medium)).foregroundStyle(hovering ? Theme.accent : Theme.secondary)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onDrop(of: [.text], isTargeted: $hovering) { _ in false }
        .task(id: hovering) {
            guard hovering else { return }
            try? await Task.sleep(for: .milliseconds(300))
            if !Task.isCancelled { handlers.expand?(scope) }
        }
    }
}
