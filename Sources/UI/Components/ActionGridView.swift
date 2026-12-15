import SwiftUI
import UniformTypeIdentifiers

/// Everything a grid can ask its owner to do. Panel and Settings both drive the same grid.
struct ActionGridHandlers {
    var tap: (QuickAction) -> Void
    var edit: (QuickAction) -> Void
    var add: (_ scope: PageScope, _ index: Int) -> Void
    var duplicate: (QuickAction) -> Void
    var delete: (QuickAction) -> Void
    var move: (_ actionID: UUID, _ scope: PageScope, _ index: Int) -> Void
    var dropItems: (_ providers: [NSItemProvider], _ scope: PageScope, _ index: Int) -> Void
    var beginDrag: ((UUID) -> Void)?
    var endDrag: (() -> Void)?
    var hoverSlot: ((PageScope, Int, Bool) -> Void)?
    var expand: ((PageScope) -> Void)?
    /// Destinations offered in the context menu's「移动到」submenu.
    var moveTargets: [PageScope] = []
}

enum GridMetrics {
    static func rows(actionCount: Int, columns: Int, minRows: Int) -> Int {
        max(minRows, Int(ceil(Double(actionCount) / Double(max(columns, 1)))))
    }

    static func width(columns: Int) -> CGFloat {
        CGFloat(columns) * Theme.Panel.tile + CGFloat(columns - 1) * Theme.Panel.spacing
    }

    static let dropHeight: CGFloat = 32

    static func height(count: Int, columns: Int) -> CGFloat {
        guard count > 0 else { return dropHeight }
        return CGFloat(rows(actionCount: count, columns: columns, minRows: 0)) * Theme.Panel.tileHeight
    }
}

struct ActionGridView: View {
    let scope: PageScope
    let slots: [QuickAction?]
    let columns: Int
    var visibleCount: Int? = nil
    /// Positional key tips, one per slot (empty string = none).
    var keyTips: [String] = []
    var isLibrary = false
    var draggingID: UUID?
    var displaced: QuickAction?
    var previewIndex: Int?
    private var highlighted: Int? { draggingID == nil ? dropTargetIndex : previewIndex }
    let handlers: ActionGridHandlers

    @State private var dropTargetIndex: Int?

    var body: some View {
        let occupied = GridMetrics.rows(actionCount: visibleCount ?? slots.count, columns: columns, minRows: 0)
        let gap: CGFloat = isLibrary ? 0 : Theme.Panel.spacing
        let grid = Array(repeating: GridItem(isLibrary ? .flexible() : .fixed(Theme.Panel.tile), spacing: gap), count: isLibrary ? 1 : columns)
        let count = isLibrary ? slots.count : occupied * columns
        VStack(spacing: gap) {
            if count > 0 { cells(grid: grid, slots: count, gap: gap) }
            if isLibrary || count == 0 { addTarget }
        }
        .onChange(of: draggingID) { _, _ in dropTargetIndex = nil }
        .frame(width: isLibrary ? nil : GridMetrics.width(columns: columns), alignment: .topLeading)
    }

    private func cells(grid: [GridItem], slots count: Int, gap: CGFloat) -> some View {
        LazyVGrid(columns: grid, spacing: gap) {
            ForEach(0..<count, id: \.self) { index in
                if !isLibrary || slots[index] != nil {
                    slot(at: index)
                        .overlay {
                            let empty = index >= slots.count || slots[index] == nil
                            if highlighted == index || (empty && draggingID != nil) {
                                let active = highlighted == index
                                RoundedRectangle(cornerRadius: 9)
                                    .strokeBorder(Theme.accent.opacity(active ? 0.9 : 0.28),
                                                  style: StrokeStyle(lineWidth: active ? 1.5 : 1, dash: active ? [] : [3, 3]))
                                    .padding(1).allowsHitTesting(false)
                            }
                        }
                        .onDrop(
                            of: [.text, .fileURL, .url],
                            delegate: SlotDropDelegate(
                                index: index,
                                scope: scope,
                                highlight: $dropTargetIndex,
                                slotIndex: index,
                                handlers: handlers
                            )
                        )
                }
            }
        }
    }

    private var addTarget: some View {
        let active = dropTargetIndex == -1
        let shape = RoundedRectangle(cornerRadius: isLibrary ? 13 : 10, style: .continuous)
        return Button { handlers.add(scope, slots.count) } label: {
            Label(isLibrary ? "添加动作，或拖入应用、文件和网址" : "添加或拖入动作", systemImage: "plus.circle")
                .font(.system(size: isLibrary ? 12.5 : 11.5, weight: .medium))
                .foregroundStyle(active ? Theme.accent : Theme.secondary)
                .frame(maxWidth: .infinity).frame(height: isLibrary ? 38 : GridMetrics.dropHeight)
                .background(active ? Theme.accent.opacity(0.10) : Color.primary.opacity(isLibrary ? 0 : 0.025), in: shape)
                .overlay(shape.strokeBorder(active ? Theme.accent : Color.primary.opacity(isLibrary ? 0 : 0.17), style: StrokeStyle(lineWidth: 0.8, dash: [4, 4])))
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .contextMenu { Button("新建动作…") { handlers.add(scope, slots.count) } }
        .onDrop(of: [.text, .fileURL, .url], delegate: SlotDropDelegate(index: slots.count, scope: scope, highlight: $dropTargetIndex, slotIndex: -1, handlers: handlers))
    }

    @ViewBuilder
    private func slot(at index: Int) -> some View {
        let tip = index < keyTips.count ? keyTips[index] : ""
        if index < slots.count, let action = slots[index] {
            Group {
                if isLibrary {
                    LibraryTile(action: action, keyTip: tip) { handlers.tap(action) }
                        .onDrag { NSItemProvider(object: action.id.uuidString as NSString) }
                } else {
                    let source = draggingID == action.id
                    ActionTile(action: source ? (displaced ?? action) : action, keyTip: tip) { handlers.tap(action) }
                        .opacity(source && displaced == nil ? 0.2 : (draggingID != nil && highlighted == index ? 0.22 : 1))
                        .overlay {
                            PanelDragSurface(action: action, handlers: handlers)
                                .accessibilityHidden(true)
                        }
                }
            }
            .contextMenu { tileMenu(for: action) }
        } else {
            EmptyTile { handlers.add(scope, index) }
                .contextMenu { Button("新建动作…") { handlers.add(scope, index) } }
        }
    }

    @ViewBuilder
    private func tileMenu(for action: QuickAction) -> some View {
        Button("编辑…") { handlers.edit(action) }
        Button("复制一份") { handlers.duplicate(action) }
        let targets = handlers.moveTargets.filter { $0 != scope }
        if !targets.isEmpty {
            Menu("移动到") {
                ForEach(targets, id: \.key) { target in
                    Button(target.displayName) { handlers.move(action.id, target, .max) }
                }
            }
        }
        Divider()
        Button("新建动作…") { handlers.add(scope, slots.count) }
        Divider()
        Button("删除", role: .destructive) { handlers.delete(action) }
    }
}

private struct SlotDropDelegate: DropDelegate {
    let index: Int
    let scope: PageScope
    @Binding var highlight: Int?
    let slotIndex: Int
    let handlers: ActionGridHandlers

    func dropEntered(info: DropInfo) { highlight = slotIndex; handlers.hoverSlot?(scope, index, true) }
    func dropExited(info: DropInfo) { if highlight == slotIndex { highlight = nil }; handlers.hoverSlot?(scope, index, false) }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }

    func performDrop(info: DropInfo) -> Bool {
        highlight = nil
        let providers = info.itemProviders(for: [.text, .fileURL, .url])
        guard !providers.isEmpty else { return false }
        handlers.dropItems(providers, scope, index)
        return true
    }
}

struct ActionTileContent: View {
    let action: QuickAction

    var body: some View {
        VStack(spacing: 5) {
            ActionIconView(action: action, scale: Theme.Panel.icon / Theme.Panel.badgeSize, panelIcon: true)
                .frame(width: Theme.Panel.icon, height: Theme.Panel.icon)
                .shadow(color: .black.opacity(0.13), radius: 0.9, y: 0.8)
            Text(action.title)
                .font(.system(size: 11, weight: .regular))
                .lineLimit(1).minimumScaleFactor(0.88).truncationMode(.tail)
                .padding(.horizontal, 2)
        }
        .frame(width: Theme.Panel.tile, height: Theme.Panel.tileHeight)
    }
}

struct ActionTile: View {
    let action: QuickAction
    var keyTip = ""
    let onTap: () -> Void
    @State private var hover = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Panel.tileRadius, style: .continuous)
        Button(action: onTap) {
            ActionTileContent(action: action)
            .background(Color.primary.opacity(hover ? 0.065 : 0), in: shape)
            .overlay(alignment: .topTrailing) {
                if !keyTip.isEmpty {
                    Text(keyTip).font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white).frame(width: 16, height: 16)
                        .background(Color(white: 0.16), in: RoundedRectangle(cornerRadius: 5))
                        .overlay(RoundedRectangle(cornerRadius: 5).stroke(.white, lineWidth: 1))
                        .padding(1)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .onHover { hover = $0 }
        .accessibilityLabel(action.title)
        .accessibilityValue(keyTip.isEmpty ? action.displayDetail : "\(action.displayDetail)，位置键 \(keyTip)")
        .help(action.hotkey.map { "\(action.title) · \(action.displayDetail)　\($0.displayText)" } ?? "\(action.title) · \(action.displayDetail)")
    }
}

private struct EmptyTile: View {
    @State private var hovering = false
    let onAdd: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: onAdd) {
            Image(systemName: "plus")
                .font(.system(size: 13, weight: .regular))
                .foregroundStyle(Theme.secondary)
                .opacity(hover ? 1 : 0)
                .frame(width: Theme.Panel.tile, height: Theme.Panel.tileHeight)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .onHover { inside in
            hovering = inside
            if !inside { hover = false }
        }
        .task(id: hovering) {
            guard hovering else { return }
            try? await Task.sleep(for: .milliseconds(350))
            if !Task.isCancelled { hover = true }
        }
        .accessibilityLabel("新建动作")
        .help("新建动作，或拖入应用、文件和网址")
    }
}

private struct LibraryTile: View {
    let action: QuickAction
    let keyTip: String
    let onTap: () -> Void
    @State private var hover = false
    @Environment(\.controlSize) private var controlSize

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 11) {
                ActionIconView(action: action, scale: 0.78)
                Text(action.title).font(.system(size: 14)).layoutPriority(1)
                Spacer(minLength: 8)
                if let hotkey = action.hotkey {
                    Text(hotkey.displayText).font(.system(size: 12)).foregroundStyle(Theme.secondary)
                }
                Text(action.displayDetail).font(.system(size: 12)).foregroundStyle(Theme.secondary)
                Image(systemName: "chevron.right").font(.system(size: 11)).foregroundStyle(.secondary)
            }
            .lineLimit(1).padding(.horizontal, 3).frame(height: controlSize == .small ? 40 : 50)
            .background(Theme.accent.opacity(hover ? 0.07 : 0))
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 0.5) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help("编辑「\(action.title)」 · \(action.displayDetail)")
        .accessibilityLabel("编辑\(action.title)")
        .accessibilityValue(keyTip.isEmpty ? action.displayDetail : "\(action.displayDetail)，位置键 \(keyTip)")
    }
}

struct PressableStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.08), value: configuration.isPressed)
    }
}
