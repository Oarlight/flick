import Foundation

// MARK: - Visual primitives

public enum BadgeColor: String, Codable, CaseIterable, Hashable, Sendable {
    case blue, indigo, purple, pink, red, orange, yellow, green, teal, graphite

    public var displayName: String {
        switch self {
        case .blue: return "蓝"
        case .indigo: return "靛"
        case .purple: return "紫"
        case .pink: return "粉"
        case .red: return "红"
        case .orange: return "橙"
        case .yellow: return "黄"
        case .green: return "绿"
        case .teal: return "青"
        case .graphite: return "灰"
        }
    }
}

/// How a tile draws its icon. `.auto` derives the icon from the first step (app icon, step symbol…).
public enum ActionIcon: Codable, Equatable, Hashable, Sendable {
    case auto
    case symbol(name: String, color: BadgeColor)
    case image(path: String)
}

public struct HotkeySpec: Codable, Equatable, Hashable, Sendable {
    public var keyCode: UInt16
    public var modifiers: [ModifierKey]

    public init(keyCode: UInt16, modifiers: [ModifierKey]) {
        self.keyCode = keyCode
        self.modifiers = ModifierKey.canonicalOrder.filter { Set(modifiers).contains($0) }
    }

    public var displayText: String {
        KeyCodeMap.format(keyCode: keyCode, modifiers: modifiers)
    }

    /// Modifier symbols + key name as separate caps, for key-cap style rendering.
    public var keyCaps: [String] {
        modifiers.map(\.symbol) + [KeyCodeMap.displayName(for: keyCode)]
    }
}

// MARK: - Steps (an action is a sequence of steps, like Quicker's action editor)

public enum StepKind: Codable, Equatable, Hashable, Sendable {
    /// Opens/activates an app, or opens any file/folder with its default app.
    case open(path: String)
    case openURL(url: String)
    case hotkey(spec: HotkeySpec)
    case pasteText(text: String, pressReturn: Bool)
    case copyText(text: String)
    case askInput(prompt: String, defaultValue: String)
    case shell(script: String)
    case appleScript(script: String)
    case runShortcut(name: String)
    case screenOCR
    case scanQRCode
    case audioOutput
    case showToast(text: String)
    case delay(milliseconds: Int)
}

public struct ActionStep: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var kind: StepKind

    public init(id: UUID = UUID(), _ kind: StepKind) {
        self.id = id
        self.kind = kind
    }
}

public struct QuickAction: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var title: String
    public var icon: ActionIcon
    public var steps: [ActionStep]
    /// Optional global hotkey that runs this action directly without opening the panel.
    public var hotkey: HotkeySpec?

    public init(
        id: UUID = UUID(),
        title: String,
        icon: ActionIcon = .auto,
        steps: [ActionStep],
        hotkey: HotkeySpec? = nil
    ) {
        self.id = id
        self.title = title
        self.icon = icon
        self.steps = steps
        self.hotkey = hotkey
    }

    public init(title: String, icon: ActionIcon = .auto, _ kinds: StepKind..., hotkey: HotkeySpec? = nil) {
        self.init(title: title, icon: icon, steps: kinds.map { ActionStep($0) }, hotkey: hotkey)
    }

    public var primaryStep: StepKind? { steps.first?.kind }

    /// One-line human description shown as tooltip and in search results.
    public var summary: String {
        guard let first = steps.first?.kind else { return "空动作" }
        let base = first.summary
        return steps.count > 1 ? "\(base) 等 \(steps.count) 步" : base
    }

    /// Copy with fresh identifiers (used by "复制一份").
    public func duplicated() -> QuickAction {
        QuickAction(
            title: title + " 副本",
            icon: icon,
            steps: steps.map { ActionStep($0.kind) },
            hotkey: nil
        )
    }
}

// MARK: - Pages

public enum PageScope: Codable, Equatable, Hashable, Sendable {
    /// Always shown in the upper half of the panel.
    case global
    /// Lower half when the frontmost app has no dedicated page.
    case common
    /// Lower half when this app is frontmost.
    case app(bundleID: String, name: String)

    public var key: String {
        switch self {
        case .global: return "global"
        case .common: return "common"
        case .app(let bundleID, _): return "app:\(bundleID)"
        }
    }

    public var displayName: String {
        switch self {
        case .global: return "全局"
        case .common: return "通用"
        case .app(_, let name): return name
        }
    }

    public var bundleID: String? {
        if case .app(let id, _) = self { return id }
        return nil
    }
}

public struct ActionPage: Codable, Identifiable, Equatable, Sendable {
    public var scope: PageScope
    public var actions: [QuickAction]
    // Only sparse pages need additional metadata. Legacy pages use array order.
    private var positions: [Int]?
    // Trailing vacancies are hidden at rest, but must be reachable on the next drag.
    private var lastVacancy: Int?
    var dragExtent: Int {
        guard let lastVacancy, (0..<Self.slotLimit).contains(lastVacancy) else { return 0 }
        return lastVacancy + 1
    }

    mutating func clearSlot(_ index: Int) {
        lastVacancy = max(lastVacancy ?? 0, index)
        slots[index] = nil
    }

    // Bound allocation when reading a manually edited layout.
    static let slotLimit = 65_536

    var slots: [QuickAction?] {
        get {
            guard let positions, positions.count == actions.count,
                  let first = positions.first, first >= 0, let last = positions.last, last < Self.slotLimit,
                  zip(positions, positions.dropFirst()).allSatisfy({ $0 < $1 })
            else { return actions.map(Optional.some) }
            var result = [QuickAction?](repeating: nil, count: last + 1)
            for (position, action) in zip(positions, actions) { result[position] = action }
            return result
        }
        set {
            let occupied = newValue.indices.filter { newValue[$0] != nil }
            if let lastVacancy, let last = occupied.last, last >= lastVacancy { self.lastVacancy = nil }
            actions = newValue.compactMap { $0 }
            positions = occupied.elementsEqual(actions.indices) ? nil : occupied
        }
    }

    func slotIndex(of id: UUID) -> Int? { slots.firstIndex { $0?.id == id } }

    mutating func place(_ action: QuickAction, at index: Int) {
        var grid = slots
        let target = index >= Self.slotLimit ? grid.count : max(0, index)
        if target >= grid.count {
            grid.append(contentsOf: repeatElement(nil, count: target - grid.count + 1))
        } else if let displaced = grid[target] {
            // New files have no source slot to exchange. Preserve the previous occupant.
            grid.append(displaced)
        }
        grid[target] = action
        slots = grid
    }

    public var id: String { scope.key }

    public init(scope: PageScope, actions: [QuickAction] = []) {
        self.scope = scope
        self.actions = actions
    }
}
