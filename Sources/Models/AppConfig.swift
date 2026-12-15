import Carbon.HIToolbox
import Foundation

public enum PanelAppearance: String, Codable, CaseIterable, Hashable, Sendable {
    case system, light, dark

    public var displayName: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "浅色"
        case .dark: return "深色"
        }
    }
}

public enum DoubleTapModifier: String, Codable, CaseIterable, Hashable, Sendable {
    case off, command, option, control

    public var displayName: String {
        switch self {
        case .off: return "关闭"
        case .command: return "双击 ⌘"
        case .option: return "双击 ⌥"
        case .control: return "双击 ⌃"
        }
    }
}

public struct TriggerConfig: Codable, Equatable, Sendable {
    /// CGEvent mouseEventButtonNumber: 2 = middle, 3 = side back, 4 = side forward. nil = disabled.
    public var mouseButton: Int?
    /// Swallow the trigger button so browsers don't navigate back.
    public var interceptMouse: Bool
    public var doubleTap: DoubleTapModifier
    public var panelHotkey: HotkeySpec?
    public var searchHotkey: HotkeySpec?

    public init(
        mouseButton: Int? = 3,
        interceptMouse: Bool = true,
        doubleTap: DoubleTapModifier = .off,
        panelHotkey: HotkeySpec? = nil,
        searchHotkey: HotkeySpec? = nil
    ) {
        self.mouseButton = mouseButton
        self.interceptMouse = interceptMouse
        self.doubleTap = doubleTap
        self.panelHotkey = panelHotkey
        self.searchHotkey = searchHotkey
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = TriggerConfig()
        mouseButton = try c.decodeIfPresent(Int.self, forKey: .mouseButton)
        interceptMouse = try c.decodeIfPresent(Bool.self, forKey: .interceptMouse) ?? d.interceptMouse
        doubleTap = try c.decodeIfPresent(DoubleTapModifier.self, forKey: .doubleTap) ?? d.doubleTap
        panelHotkey = try c.decodeIfPresent(HotkeySpec.self, forKey: .panelHotkey)
        searchHotkey = try c.decodeIfPresent(HotkeySpec.self, forKey: .searchHotkey)
    }
}

public struct PanelConfig: Codable, Equatable, Sendable {
    public static let columnRange = 3...8
    public static let rowRange = 1...6

    public var columns: Int
    public var globalRows: Int
    public var contextRows: Int
    public var appearance: PanelAppearance
    public var showKeyTips: Bool

    public init(
        columns: Int = 4,
        globalRows: Int = 2,
        contextRows: Int = 2,
        appearance: PanelAppearance = .system,
        showKeyTips: Bool = true
    ) {
        self.columns = columns.clamped(to: Self.columnRange)
        self.globalRows = globalRows.clamped(to: Self.rowRange)
        self.contextRows = contextRows.clamped(to: Self.rowRange)
        self.appearance = appearance
        self.showKeyTips = showKeyTips
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = PanelConfig()
        self.init(
            columns: try c.decodeIfPresent(Int.self, forKey: .columns) ?? d.columns,
            globalRows: try c.decodeIfPresent(Int.self, forKey: .globalRows) ?? d.globalRows,
            contextRows: try c.decodeIfPresent(Int.self, forKey: .contextRows) ?? d.contextRows,
            appearance: try c.decodeIfPresent(PanelAppearance.self, forKey: .appearance) ?? d.appearance,
            showKeyTips: try c.decodeIfPresent(Bool.self, forKey: .showKeyTips) ?? d.showKeyTips
        )
    }
}

public struct AppConfig: Codable, Equatable, Sendable {
    public static let currentSchema = 3

    public var schemaVersion: Int
    public var trigger: TriggerConfig
    public var panel: PanelConfig
    public var pages: [ActionPage]

    public init(
        trigger: TriggerConfig = TriggerConfig(),
        panel: PanelConfig = PanelConfig(),
        pages: [ActionPage] = []
    ) {
        self.schemaVersion = Self.currentSchema
        self.trigger = trigger
        self.panel = panel
        self.pages = pages
        normalizePages()
    }

    /// Global and common pages always exist exactly once, in that order, followed by app pages.
    public mutating func normalizePages() {
        var seen = Set<String>()
        var unique: [ActionPage] = []
        for page in pages where !seen.contains(page.id) {
            seen.insert(page.id)
            unique.append(page)
        }
        let global = unique.first { $0.scope == .global } ?? ActionPage(scope: .global)
        let common = unique.first { $0.scope == .common } ?? ActionPage(scope: .common)
        let apps = unique.filter { $0.scope.bundleID != nil }
        pages = [global, common] + apps
    }

    // MARK: Lookup

    public var globalPage: ActionPage { pages.first { $0.scope == .global } ?? ActionPage(scope: .global) }

    public func appPage(bundleID: String?) -> ActionPage? {
        guard let bundleID else { return nil }
        return pages.first { $0.scope.bundleID == bundleID }
    }

    /// The page shown in the lower half for the given frontmost app.
    public func contextPage(bundleID: String?) -> ActionPage {
        appPage(bundleID: bundleID) ?? pages.first { $0.scope == .common } ?? ActionPage(scope: .common)
    }

    public var allActions: [QuickAction] { pages.flatMap(\.actions) }

    public func location(of actionID: UUID) -> (page: Int, index: Int)? {
        for (p, page) in pages.enumerated() {
            if let i = page.actions.firstIndex(where: { $0.id == actionID }) {
                return (p, i)
            }
        }
        return nil
    }

    public func action(id: UUID) -> QuickAction? {
        location(of: id).map { pages[$0.page].actions[$0.index] }
    }

    // MARK: Mutation

    public mutating func upsert(_ action: QuickAction, into scope: PageScope, at index: Int? = nil) {
        if let loc = location(of: action.id) {
            pages[loc.page].actions[loc.index] = action
            return
        }
        let p = ensurePage(scope)
        pages[p].place(action, at: index ?? .max)
    }

    public mutating func remove(actionID: UUID) {
        guard let loc = location(of: actionID),
              let source = pages[loc.page].slotIndex(of: actionID) else { return }
        pages[loc.page].clearSlot(source)
    }

    /// A drop addresses the visible slot, including holes. Occupied slots exchange actions.
    public mutating func move(actionID: UUID, to scope: PageScope, at index: Int) {
        guard let loc = location(of: actionID),
              let source = pages[loc.page].slotIndex(of: actionID) else { return }
        let target = ensurePage(scope)
        let action = pages[loc.page].actions[loc.index]
        let destination = pages[target].slots
        let slot = index >= ActionPage.slotLimit ? destination.count : max(0, index)
        if target == loc.page && source == slot { return }
        if slot < destination.count, let other = destination[slot] {
            pages[loc.page].slots[source] = other
            pages[target].slots[slot] = action
        } else {
            pages[loc.page].clearSlot(source)
            pages[target].place(action, at: slot)
        }
    }

    @discardableResult
    public mutating func ensurePage(_ scope: PageScope) -> Int {
        if let i = pages.firstIndex(where: { $0.id == scope.key }) {
            return i
        }
        pages.append(ActionPage(scope: scope))
        return pages.count - 1
    }

    public mutating func removePage(_ scope: PageScope) {
        guard scope.bundleID != nil else { return }
        pages.removeAll { $0.id == scope.key }
    }
}

// MARK: - Defaults

public extension AppConfig {
    static func defaultConfig() -> AppConfig {
        let cmdShift: [ModifierKey] = [.command, .shift]
        let global: [QuickAction] = [
            QuickAction(title: "备忘录", .open(path: "/System/Applications/Notes.app")),
            QuickAction(title: "日历", .open(path: "/System/Applications/Calendar.app")),
            QuickAction(
                title: "截图",
                icon: .symbol(name: "camera.viewfinder", color: .blue),
                .hotkey(spec: HotkeySpec(keyCode: UInt16(kVK_ANSI_4), modifiers: cmdShift))
            ),
            QuickAction(title: "计算器", .open(path: "/System/Applications/Calculator.app")),
            QuickAction(title: "终端", .open(path: "/System/Applications/Utilities/Terminal.app")),
            QuickAction(title: "OCR 识字", .screenOCR),
            QuickAction(
                title: "Bing 搜索",
                icon: .symbol(name: "magnifyingglass", color: .teal),
                .askInput(prompt: "搜索什么？", defaultValue: "{selection}"),
                .openURL(url: "https://www.bing.com/search?q={input}")
            ),
            QuickAction(title: "切换音频", .audioOutput)
        ]
        let common: [QuickAction] = [
            QuickAction(
                title: "发送时间",
                icon: .symbol(name: "clock", color: .orange),
                .pasteText(text: "{datetime}", pressReturn: false)
            ),
            QuickAction(title: "识别二维码", .scanQRCode),
            QuickAction(
                title: "无格式粘贴",
                icon: .symbol(name: "doc.plaintext", color: .yellow),
                .pasteText(text: "{clipboard}", pressReturn: false)
            )
        ]
        let finder: [QuickAction] = [
            QuickAction(
                title: "复制路径",
                icon: .symbol(name: "point.topleft.down.to.point.bottomright.curvepath", color: .blue),
                .copyText(text: "{finderSelection}")
            ),
            QuickAction(
                title: "终端打开",
                icon: .symbol(name: "terminal", color: .graphite),
                .shell(script: "open -a Terminal \"$QP_FINDER_FOLDER\"")
            ),
            QuickAction(
                title: "新建文本",
                icon: .symbol(name: "doc.badge.plus", color: .green),
                .shell(script: "f=\"$QP_FINDER_FOLDER/未命名.txt\"; i=1; while [ -e \"$f\" ]; do f=\"$QP_FINDER_FOLDER/未命名 $i.txt\"; i=$((i+1)); done; touch \"$f\" && open -R \"$f\"")
            )
        ]
        return AppConfig(
            trigger: TriggerConfig(mouseButton: 3, interceptMouse: true, doubleTap: .off),
            panel: PanelConfig(),
            pages: [
                ActionPage(scope: .global, actions: global),
                ActionPage(scope: .common, actions: common),
                ActionPage(scope: .app(bundleID: "com.apple.finder", name: "访达"), actions: finder)
            ]
        )
    }
}

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
