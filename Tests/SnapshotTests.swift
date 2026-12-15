import AppKit
import SwiftUI
import XCTest
@testable import Flick

/// Renders real UI to PNG for visual review. Runs only when QUICKPAD_SNAPSHOT_DIR is set
/// (xcodebuild: TEST_RUNNER_QUICKPAD_SNAPSHOT_DIR=/path xcodebuild test …).
@MainActor
final class SnapshotTests: XCTestCase {
    override func setUpWithError() throws {
        guard let dir = ProcessInfo.processInfo.environment["QUICKPAD_SNAPSHOT_DIR"] else {
            throw XCTSkip("snapshot rendering disabled")
        }
        try FileManager.default.createDirectory(at: URL(fileURLWithPath: dir), withIntermediateDirectories: true)
    }

    private func snapshot<V: View>(_ view: V, size: CGSize, name: String, dark: Bool, wallpaper: Bool = false) throws {
        let outputDir = URL(fileURLWithPath: try XCTUnwrap(ProcessInfo.processInfo.environment["QUICKPAD_SNAPSHOT_DIR"]))
        let root = ZStack {
            if wallpaper {
                LinearGradient(
                    colors: dark
                        ? [Color(red: 0.10, green: 0.12, blue: 0.22), Color(red: 0.20, green: 0.10, blue: 0.28)]
                        : [Color(red: 0.74, green: 0.84, blue: 0.97), Color(red: 0.96, green: 0.86, blue: 0.86)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
            view
        }
        .frame(width: size.width, height: size.height)
        .environment(\.colorScheme, dark ? .dark : .light)

        let hosting = NSHostingView(rootView: root)
        hosting.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: hosting.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = hosting
        window.setFrameOrigin(CGPoint(x: -10_000, y: -10_000))
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))

        let rep = try XCTUnwrap(hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds))
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        let data = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        try data.write(to: outputDir.appendingPathComponent("\(name)-\(dark ? "dark" : "light").png"))
    }

    private func noopHandlers() -> ActionGridHandlers {
        ActionGridHandlers(
            tap: { _ in }, edit: { _ in }, add: { _, _ in }, duplicate: { _ in }, delete: { _ in },
            move: { _, _, _ in }, dropItems: { _, _, _ in }
        )
    }

    func testRenderPanel() throws {
        for dark in [false, true] {
            for (name, bundleID, appName, query) in [
                ("panel", "com.google.Chrome", "Google Chrome", nil as String?),
                ("panel-finder", "com.apple.finder", "访达", nil),
                ("panel-tips", "com.apple.finder", "访达", nil),
                ("panel-sparse", nil, "", nil),
                ("panel-drag", nil, "", nil),
                ("panel-search", "com.apple.finder", "访达", "jt"),
                ("panel-all", "com.apple.finder", "访达", ""),
                ("panel-empty", "com.apple.finder", "访达", "zzz"),
                ("panel-narrow", "com.example.long", "示例应用程序 Long Application Name", nil),
                ("panel-vacant", "com.apple.finder", "访达", nil)
            ] {
                var config = AppConfig.defaultConfig()
                let capture = config.globalPage.actions[2]
                config.move(actionID: capture.id, to: .global, at: 4)
                if name == "panel-sparse" { config.move(actionID: capture.id, to: .global, at: 10) }
                if name == "panel-narrow" { config.panel.columns = 3 }
                if name == "panel-vacant" { config.pages[2].actions.removeAll() }
                let model = PanelModel(config: config)
                model.contextApp = .init(bundleID: bundleID, name: appName)
                model.query = query
                model.optionHeld = name == "panel-tips"
                if name == "panel-drag" { model.beginDrag(config.globalPage.actions[0].id); model.destination = (.global, 2) }
                let view = PanelView(
                    model: model,
                    handlers: noopHandlers(),
                    onRunSearchResult: { _ in },
                    onTogglePin: {},
                    onOpenSettings: {},
                    onQueryChange: { _ in },
                    onCreateAppPage: {},
                    liveMaterial: false
                )
                let size = model.panelSize
                try snapshot(view.padding(30), size: CGSize(width: size.width + 60, height: size.height + 60), name: name, dark: dark, wallpaper: true)
            }
        }
    }

    func testRenderEditor() throws {
        let config = AppConfig.defaultConfig()
        let bing = try XCTUnwrap(config.globalPage.actions.first { $0.title == "Bing 搜索" })
        for dark in [false, true] {
            let model = ActionEditorModel(draft: bing, isNew: false, scope: .global) { _ in nil }
            let view = ActionEditorView(model: model, iconsDirectory: URL(fileURLWithPath: "/tmp"), onSave: {}, onCancel: {}, onDelete: {})
            try snapshot(view, size: ActionEditorView.size(for: bing), name: "editor", dark: dark)

            let fresh = ActionEditorModel(draft: QuickAction(title: "", steps: []), isNew: true, scope: .common) { _ in nil }
            let freshView = ActionEditorView(model: fresh, iconsDirectory: URL(fileURLWithPath: "/tmp"), onSave: {}, onCancel: {}, onDelete: {})
                .background(Color(nsColor: .windowBackgroundColor))
            try snapshot(freshView, size: ActionEditorView.size, name: "editor-new", dark: dark)
            for (title, file) in [("截图", "editor-shortcut"), ("日历", "editor-app")] {
                let action = try XCTUnwrap(config.globalPage.actions.first { $0.title == title })
                let edit = ActionEditorModel(draft: action, isNew: false, scope: .global) { _ in nil }
                let editor = ActionEditorView(model: edit, iconsDirectory: FileManager.default.temporaryDirectory,
                                              onSave: {}, onCancel: {}, onDelete: {})
                try snapshot(editor, size: ActionEditorView.size(for: action), name: file, dark: dark)
            }
        }
    }

    func testRenderAppPicker() throws {
        for dark in [false, true] {
            let view = AppPickerView(onPick: { _ in }, onCancel: {}).background(Color(nsColor: .windowBackgroundColor))
            try snapshot(view, size: CGSize(width: 560, height: 470), name: "app-picker", dark: dark)
        }
    }

    func testRenderSettings() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("qp-snap-\(UUID().uuidString)")
        addTeardownBlock { try FileManager.default.removeItem(at: dir) }
        let store = ConfigStore(configURL: dir.appendingPathComponent("config.json"), watchFile: false)
        let input = InputMonitor()
        let editor = ActionEditorController(store: store) { _ in }
        let model = SettingsModel(store: store, accessibility: AccessibilityManager(), input: input, editor: editor)
        let capture = try XCTUnwrap(model.config.globalPage.actions.first { $0.title == "截图" })
        model.update { $0.move(actionID: capture.id, to: .global, at: 4) }
        let destinations: [(String, SettingsModel.Destination)] = [
            ("pages", .page(PageScope.global.key)), ("finder", .page("app:com.apple.finder")),
            ("general", .general), ("appearance", .appearance), ("trigger", .trigger), ("import", .importing), ("about", .about)
        ]
        for dark in [false, true] {
            for (name, destination) in destinations {
                model.destination = destination
                try snapshot(SettingsView(model: model), size: SettingsView.size, name: "settings-\(name)", dark: dark)
            }
        }
        try snapshot(PanelPreview(config: model.config, page: nil), size: CGSize(width: 370, height: 450), name: "settings-preview", dark: false)
        model.destination = .page(PageScope.global.key)
        try snapshot(SettingsView(model: model), size: CGSize(width: 768, height: 490), name: "settings-small", dark: false)
        model.update { $0.pages[0].actions.removeAll() }
        try snapshot(SettingsView(model: model), size: SettingsView.size, name: "settings-empty", dark: false)
    }
}
