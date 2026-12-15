import Foundation

/// Reads config.json written by QuickPad schema 1/2 (flat action list) and upgrades it to pages.
/// Remove once no schema<3 config.json remains on disk.
enum LegacyConfig {
    private struct V2: Decodable {
        struct Trigger: Decodable {
            var mouseButtonNumber: Int?
            var interceptOriginalEvent: Bool?
        }
        struct Panel: Decodable {
            var columns: Int?
            var appearance: PanelAppearance?
        }
        struct Kind: Decodable {
            var type: String
            var path: String?
            var url: String?
            var hotkey: HotkeySpec?
        }
        struct Action: Decodable {
            var id: UUID?
            var title: String
            var kind: Kind
            var symbolName: String?
            var badgeColor: BadgeColor?
            var customIconPath: String?
        }
        var schemaVersion: Int?
        var trigger: Trigger?
        var panel: Panel?
        var actions: [Action]
    }

    static func upgrade(from data: Data) -> AppConfig? {
        guard let legacy = try? JSONDecoder().decode(V2.self, from: data),
              (legacy.schemaVersion ?? 1) < AppConfig.currentSchema else {
            return nil
        }
        var config = AppConfig.defaultConfig()
        if let button = legacy.trigger?.mouseButtonNumber { config.trigger.mouseButton = button }
        if let intercept = legacy.trigger?.interceptOriginalEvent { config.trigger.interceptMouse = intercept }
        if let columns = legacy.panel?.columns { config.panel.columns = columns.clamped(to: PanelConfig.columnRange) }
        if let appearance = legacy.panel?.appearance { config.panel.appearance = appearance }

        let migrated: [QuickAction] = legacy.actions.compactMap { old in
            let step: StepKind
            switch old.kind.type {
            case "openApp": step = .open(path: old.kind.path ?? "")
            case "openURL": step = .openURL(url: old.kind.url ?? "")
            case "hotkey":
                guard let spec = old.kind.hotkey else { return nil }
                step = .hotkey(spec: spec)
            case "screenOCR": step = .screenOCR
            case "audioOutputSwitcher": step = .audioOutput
            default: return nil
            }
            let icon: ActionIcon
            if let path = old.customIconPath, !path.isEmpty {
                icon = .image(path: path)
            } else if let symbol = old.symbolName, !symbol.isEmpty {
                icon = .symbol(name: symbol, color: old.badgeColor ?? step.type.color)
            } else {
                icon = .auto
            }
            return QuickAction(id: old.id ?? UUID(), title: old.title, icon: icon, steps: [ActionStep(step)])
        }
        if !migrated.isEmpty, let g = config.pages.firstIndex(where: { $0.scope == .global }) {
            // Keep the user's own buttons first, then add new built-in defaults they don't have yet.
            let titles = Set(migrated.map(\.title))
            config.pages[g].actions = migrated + config.pages[g].actions.filter { !titles.contains($0.title) }
        }
        return config
    }
}
