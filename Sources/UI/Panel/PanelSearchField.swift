import SwiftUI

/// Only the search field takes keyboard focus. The grid stays nonactivating.
struct PanelSearchField: NSViewRepresentable {
    let query: String
    let change: (String?) -> Void
    let select: (Int, Bool) -> Void
    let submit: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> NSTextField {
        let field = SearchInput()
        field.placeholderString = "名称或拼音"
        field.setAccessibilityLabel("搜索动作")
        field.font = .systemFont(ofSize: 14)
        field.isBordered = false
        field.focusRingType = .none
        field.drawsBackground = false
        field.usesSingleLineMode = true
        field.lineBreakMode = .byClipping
        field.cell?.isScrollable = true
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.delegate = context.coordinator
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.parent = self
        if field.stringValue != query, (field.currentEditor() as? NSTextView)?.hasMarkedText() != true {
            field.stringValue = query
        }
    }

    private final class SearchInput: NSTextField {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let panel = window else { return }
            DispatchQueue.main.async { [weak self, weak panel] in
                guard let self, let panel, self.window === panel, panel.isVisible, panel.canBecomeKey else { return }
                panel.makeKeyAndOrderFront(nil)
                panel.makeFirstResponder(self)
                self.currentEditor()?.selectedRange = NSRange(location: self.stringValue.utf16.count, length: 0)
            }
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: PanelSearchField
        init(_ parent: PanelSearchField) { self.parent = parent }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            parent.change(field.stringValue)
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
            guard !textView.hasMarkedText() else { return false }
            switch command {
            case #selector(NSResponder.cancelOperation(_:)): parent.change(nil)
            case #selector(NSResponder.insertNewline(_:)): parent.submit()
            case #selector(NSResponder.moveUp(_:)): parent.select(-1, false)
            case #selector(NSResponder.moveDown(_:)): parent.select(1, false)
            case #selector(NSResponder.insertTab(_:)): parent.select(1, true)
            case #selector(NSResponder.insertBacktab(_:)): parent.select(-1, true)
            case #selector(NSResponder.deleteBackward(_:)) where textView.string.isEmpty: parent.change(nil)
            default: return false
            }
            return true
        }
    }
}
