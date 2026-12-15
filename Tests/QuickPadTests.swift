import AppKit
import Carbon.HIToolbox
import SwiftUI
import XCTest
@testable import Flick

final class ModelTests: XCTestCase {
    func testDefaultConfigHasGlobalCommonAndFinderPages() {
        let config = AppConfig.defaultConfig()
        XCTAssertEqual(config.pages.map(\.scope.key), ["global", "common", "app:com.apple.finder"])
        XCTAssertEqual(config.globalPage.actions.count, 8)
        XCTAssertEqual(config.globalPage.actions.prefix(5).map(\.title), ["备忘录", "日历", "截图", "计算器", "终端"])
    }

    func testConfigRoundTripsThroughJSON() throws {
        var config = AppConfig.defaultConfig()
        config.trigger.panelHotkey = HotkeySpec(keyCode: UInt16(kVK_Space), modifiers: [.option])
        config.trigger.doubleTap = .command
        let data = try JSONEncoder().encode(config)
        var decoded = try JSONDecoder().decode(AppConfig.self, from: data)
        decoded.normalizePages()
        XCTAssertEqual(decoded, config)
    }

    func testMissingFieldsFallBackToDefaults() throws {
        let json = #"{"schemaVersion":3,"trigger":{},"panel":{"columns":99},"pages":[]}"#
        var decoded = try JSONDecoder().decode(AppConfig.self, from: Data(json.utf8))
        decoded.normalizePages()
        XCTAssertEqual(decoded.panel.columns, PanelConfig.columnRange.upperBound)
        XCTAssertTrue(decoded.trigger.interceptMouse)
        XCTAssertEqual(decoded.pages.map(\.scope.key), ["global", "common"])
    }

    func testLegacySchemaUpgradeKeepsUserActionsAndTrigger() throws {
        let legacy = """
        {"schemaVersion":1,"trigger":{"mouseButtonNumber":4,"interceptOriginalEvent":false},
         "panel":{"columns":5},
         "actions":[
           {"title":"Typora","kind":{"type":"openApp","path":"/Applications/Typora.app"}},
           {"title":"截图","kind":{"type":"hotkey","hotkey":{"keyCode":0,"modifiers":["command","shift"]}},"symbolName":"camera","badgeColor":"blue"}
         ]}
        """
        let config = try XCTUnwrap(LegacyConfig.upgrade(from: Data(legacy.utf8)))
        XCTAssertEqual(config.trigger.mouseButton, 4)
        XCTAssertFalse(config.trigger.interceptMouse)
        XCTAssertEqual(config.panel.columns, 5)
        let titles = config.globalPage.actions.map(\.title)
        XCTAssertEqual(Array(titles.prefix(2)), ["Typora", "截图"])
        XCTAssertEqual(titles.filter { $0 == "截图" }.count, 1, "defaults must not duplicate a migrated title")
        XCTAssertEqual(config.globalPage.actions[1].icon, .symbol(name: "camera", color: .blue))
        XCTAssertNil(LegacyConfig.upgrade(from: try JSONEncoder().encode(AppConfig.defaultConfig())))
    }

    func testMoveWithinAndAcrossPages() throws {
        var config = AppConfig.defaultConfig()
        let first = config.globalPage.actions[0]
        config.move(actionID: first.id, to: .global, at: 2)
        XCTAssertEqual(config.globalPage.actions[2].id, first.id)

        config.move(actionID: first.id, to: .common, at: .max)
        XCTAssertNil(config.globalPage.actions.first { $0.id == first.id })
        XCTAssertEqual(config.contextPage(bundleID: nil).actions.last?.id, first.id)
    }

    func testContextPagePrefersDedicatedAppPage() {
        let config = AppConfig.defaultConfig()
        XCTAssertEqual(config.contextPage(bundleID: "com.apple.finder").scope.bundleID, "com.apple.finder")
        XCTAssertEqual(config.contextPage(bundleID: "com.example.none").scope, .common)
    }

    func testUpsertReplacesExistingInPlace() {
        var config = AppConfig.defaultConfig()
        var action = config.globalPage.actions[3]
        action.title = "Renamed"
        config.upsert(action, into: .common)
        XCTAssertEqual(config.globalPage.actions[3].title, "Renamed")
    }

    func testRemovingBuiltInPagesIsIgnored() {
        var config = AppConfig.defaultConfig()
        config.removePage(.global)
        config.removePage(.app(bundleID: "com.apple.finder", name: "访达"))
        XCTAssertEqual(config.pages.map(\.scope.key), ["global", "common"])
    }
}

final class SearchAndTemplateTests: XCTestCase {
    func testPinyinSearch() {
        let actions = [
            QuickAction(title: "截图", .screenOCR),
            QuickAction(title: "OCR 识字", .screenOCR),
            QuickAction(title: "Typora", .open(path: "/Applications/Typora.app"))
        ]
        var cache: [String: ActionSearch.Keys] = [:]
        XCTAssertEqual(ActionSearch.filter(actions, query: "jt", cache: &cache).first?.title, "截图")
        XCTAssertEqual(ActionSearch.filter(actions, query: "jietu", cache: &cache).first?.title, "截图")
        XCTAssertEqual(ActionSearch.filter(actions, query: "sz", cache: &cache).first?.title, "OCR 识字")
        XCTAssertEqual(ActionSearch.filter(actions, query: "typ", cache: &cache).first?.title, "Typora")
        XCTAssertTrue(ActionSearch.filter(actions, query: "zzz", cache: &cache).isEmpty)
    }

    func testTemplateExpansionAndURLEncoding() {
        let values: [TemplateVariable: String] = [.input: "苹果 & 橙"]
        XCTAssertEqual(
            TemplateVariable.expand("https://www.bing.com/search?q={input}", values: values, urlEncode: true),
            "https://www.bing.com/search?q=%E8%8B%B9%E6%9E%9C%20%26%20%E6%A9%99"
        )
        XCTAssertEqual(TemplateVariable.expand("你好 {input}", values: values), "你好 苹果 & 橙")
    }

    func testReferencedVariablesUnderstandEnvNames() {
        XCTAssertEqual(TemplateVariable.finderFolder.envName, "QP_FINDER_FOLDER")
        let refs = TemplateVariable.referenced(in: "open -a Terminal \"$QP_FINDER_FOLDER\"")
        XCTAssertEqual(refs, [.finderFolder])
        XCTAssertEqual(TemplateVariable.referenced(in: "{selection} {clipboard}"), [.selection, .clipboard])
    }
}

final class QuickerImportTests: XCTestCase {
    private let apps = [InstalledApp(path: "/System/Library/CoreServices/Finder.app", name: "访达", bundleID: "com.apple.finder")]

    func testConvertsSimpleActionsAndSkipsExpressionFlows() {
        func action(_ name: String, _ steps: String) -> String {
            #"{"name":"\#(name)","icon":{"type":"url","value":"x"},"steps":\#(steps)}"#
        }
        let actions: [String: String] = [
            "a": action("截图", #"[{"stepName":"sys:comment","stepDetail":{"IN":{}}},{"stepName":"sys:keyInput","stepDetail":{"IN":{"keys":"{\"Keys\":[55,56,0]}"}}}]"#),
            "b": action("Typora", #"[{"stepName":"sys:run","stepDetail":{"IN":{"path":"/Applications/Typora.app"}}}]"#),
            "c": action("发送时间", #"[{"stepName":"sys:outputText","stepDetail":{"IN":{"content":"$= {文本值}"}}}]"#),
            "d": action("收到", #"[{"stepName":"sys:outputText","stepDetail":{"IN":{"content":"收到，谢谢！","appendReturn":true}}}]"#),
            "e": action("cloud run", #"[{"stepName":"sys:chromecontrol","stepDetail":{"IN":{"operation":"OpenUrl","url":"https://console.cloud.google.com"}}}]"#)
        ]
        let pages = [
            ("_global", #"[[["a","b",""],["c","",""]]]"#),
            ("访达", #"[[["d"]]]"#),
            ("Google Chrome", #"[[["e"]]]"#)
        ]
        let plan = QuickerImporter.plan(pages: pages, actions: actions, iconsDirectory: nil, apps: apps)

        XCTAssertEqual(plan.pages.count, 2)
        XCTAssertEqual(plan.pages[0].scope, .global)
        XCTAssertEqual(plan.pages[0].actions.map(\.title), ["截图", "Typora"])
        XCTAssertEqual(
            plan.pages[0].actions[0].steps.map(\.kind),
            [.hotkey(spec: HotkeySpec(keyCode: UInt16(kVK_ANSI_A), modifiers: [.command, .shift]))]
        )
        XCTAssertEqual(plan.pages[1].scope, .app(bundleID: "com.apple.finder", name: "访达"))
        XCTAssertEqual(plan.pages[1].actions[0].steps.map(\.kind), [.pasteText(text: "收到，谢谢！", pressReturn: true)])
        XCTAssertEqual(plan.skipped.map(\.title), ["发送时间"])
        XCTAssertEqual(plan.unmatchedPages, ["Google Chrome"])
    }

    func testNativeRecipesForCommunityTemplates() {
        func step(_ name: String, _ input: [String: Any] = [:]) -> [String: Any] {
            ["stepName": name, "stepDetail": ["IN": input]]
        }
        XCTAssertEqual(QuickerImporter.nativeRecipe(title: "识别二维码", steps: [step("sys:screenCapture"), step("sys:simpleIf")]), [.scanQRCode])
        XCTAssertEqual(QuickerImporter.nativeRecipe(title: "OCR", steps: [step("sys:screenCapture"), step("sys:simpleIf")]), [.screenOCR])
        XCTAssertEqual(QuickerImporter.nativeRecipe(title: "切换音频设备", steps: [step("sys:audioControl"), step("sys:select")]), [.audioOutput])
        XCTAssertEqual(
            QuickerImporter.nativeRecipe(title: "Bing一下", steps: [
                step("sys:userInput", ["prompt": "你要搜什么？"]),
                step("sys:stringProcess"),
                step("sys:openUrl", ["url": "$$https://www.bing.com/search?q={keyword}&ensearch=1"])
            ]),
            [.askInput(prompt: "你要搜什么？", defaultValue: "{selection}"), .openURL(url: "https://www.bing.com/search?q={input}&ensearch=1")]
        )
        XCTAssertNil(QuickerImporter.nativeRecipe(title: "反选", steps: [step("sys:getExplorerPath")]))
    }

    func testFinderHasChineseLocalizedName() {
        XCTAssertTrue(AppCatalog.localizedNames(forAppAt: "/System/Library/CoreServices/Finder.app").contains("访达"))
    }

    func testFlattenSkipsEmptySlots() {
        XCTAssertEqual(QuickerImporter.flattenPage(#"[[["a",""],["","b"]],[["c"]]]"#), ["a", "b", "c"])
    }
}

@MainActor
final class LayoutTests: XCTestCase {
    func testCompactPanelLayoutAndHints() {
        let model = PanelModel(config: .defaultConfig())
        XCTAssertEqual(model.panelSize, CGSize(width: 242, height: 294))
        XCTAssertEqual(Theme.Panel.tile - Theme.Panel.icon, 13)
        XCTAssertTrue(model.visibleTips(forContext: false).isEmpty)
        XCTAssertNotNil(model.action(forKeyTip: "1"))
        model.optionHeld = true
        XCTAssertEqual(Array(model.visibleTips(forContext: false).prefix(4)), ["1", "2", "3", "4"])
        XCTAssertEqual(model.visibleTips(forContext: true).first, "A")
        XCTAssertEqual(model.panelSize.width, 242)
    }

    func testCompressedRowsKeepPositionKeys() throws {
        var config = AppConfig.defaultConfig()
        let capture = try XCTUnwrap(config.globalPage.actions.first { $0.title == "截图" })
        config.move(actionID: capture.id, to: .global, at: 4)
        let model = PanelModel(config: config)
        XCTAssertEqual(model.action(forKeyTip: "q")?.id, capture.id)
        XCTAssertEqual(model.action(forKeyTip: "a")?.title, "发送时间")
        config.pages[0].actions = Array(config.globalPage.actions.prefix(3))
        model.apply(config)
        let withOneVacantRow = model.panelSize
        XCTAssertNil(model.action(forKeyTip: "Q"))
        XCTAssertEqual(model.action(forKeyTip: "A")?.title, "发送时间")
        config.panel.globalRows = 3
        model.apply(config)
        XCTAssertEqual(model.panelSize, withOneVacantRow)
        XCTAssertEqual(model.action(forKeyTip: "Z")?.title, "发送时间")
        config.panel.showKeyTips = false
        model.apply(config)
        XCTAssertNil(model.action(forKeyTip: "Z"))
    }

    func testSearchScrollsBeyondGridCapacityAndResetsSelection() {
        var config = AppConfig.defaultConfig()
        config.panel.columns = 3
        config.pages[0].actions += (0..<40).map { QuickAction(title: "示例\($0)", .delay(milliseconds: 1)) }
        let model = PanelModel(config: config)
        model.heightLimit = 540
        XCTAssertEqual(model.panelSize.height, 540)
        XCTAssertNil(model.action(forKeyTip: ""))
        XCTAssertEqual(model.panelSize.width, GridMetrics.width(columns: 3) + 2 * Theme.Panel.padding)
        model.query = ""
        XCTAssertEqual(model.searchResults.count, config.allActions.count)
        let last = config.allActions.count - 1
        model.selectResult(by: -1)
        XCTAssertEqual(model.searchSelection, 0)
        model.selectResult(by: -1, wrap: true)
        XCTAssertEqual(model.searchSelection, last)
        model.selectResult(by: 1)
        XCTAssertEqual(model.searchSelection, last)
        model.selectResult(by: 1, wrap: true)
        XCTAssertEqual(model.searchSelection, 0)
        model.selectResult(by: 1)
        XCTAssertEqual(model.searchSelection, 1)
        model.query = "jt"
        XCTAssertEqual(model.searchSelection, 0)
        XCTAssertEqual(model.searchResults.map(\.title), ["截图"])
        let chrome = Theme.Panel.headerHeight + Theme.Panel.searchFooter
        XCTAssertEqual(model.panelSize.height, chrome + Theme.Panel.searchRow)
        model.query = "zzzz"
        model.selectResult(by: 1, wrap: true)
        XCTAssertTrue(model.searchResults.isEmpty)
        XCTAssertEqual(model.panelSize.height, chrome + Theme.Panel.emptySearch)
        model.query = nil
        XCTAssertEqual(model.panelSize.height, 540)
    }

    func testSearchKeepsSelectedActionWhenPreferencesOrOrderChange() throws {
        var config = AppConfig.defaultConfig()
        let model = PanelModel(config: config)
        model.query = ""
        model.selectResult(by: 1)
        let selected = model.searchResults[1]
        config.panel.appearance = .dark
        model.apply(config)
        XCTAssertEqual(model.searchSelection, 1)
        config.move(actionID: selected.id, to: .common, at: 1)
        model.apply(config)
        XCTAssertEqual(model.searchResults[model.searchSelection].id, selected.id)
        config.remove(actionID: selected.id)
        model.apply(config)
        XCTAssertEqual(model.searchSelection, 0)
    }

    func testListDetailDoesNotExposeActionContents() {
        for kind in [StepKind.shell(script: "private"), .openURL(url: "https://private"), .pasteText(text: "private", pressReturn: false)] {
            XCTAssertFalse(QuickAction(title: "示例", kind).displayDetail.contains("private"))
            XCTAssertFalse(QuickAction(title: "示例", .delay(milliseconds: 50), kind).displayDetail.contains("private"))
        }
    }

    func testPanelGrowsRowsWhenActionsOverflow() {
        var config = AppConfig.defaultConfig()
        let model = PanelModel(config: config)
        XCTAssertEqual(model.globalRows, 2)

        config.pages[0].actions += (0..<3).map { QuickAction(title: "x\($0)", .delay(milliseconds: 1)) }
        model.apply(config)
        XCTAssertEqual(model.globalRows, 3)
    }

    func testKeyTipsFollowQuickerRows() {
        let model = PanelModel(config: AppConfig.defaultConfig())
        XCTAssertEqual(model.keyTips(forContext: false), ["1", "2", "3", "4", "Q", "W", "E", "R"])
        XCTAssertEqual(model.keyTips(forContext: true), ["A", "S", "D", "F", "Z", "X", "C", "V"])
        XCTAssertEqual(model.action(forKeyTip: "w")?.title, "OCR 识字")
        XCTAssertEqual(model.action(forKeyTip: "a")?.title, "发送时间")
        XCTAssertNil(model.action(forKeyTip: "v"))
    }

    func testPanelPlacementClampsInsideScreen() {
        let frame = PanelPlacement.frame(
            size: CGSize(width: 320, height: 400),
            anchor: CGPoint(x: 5, y: 5),
            visibleFrame: CGRect(x: 0, y: 0, width: 1440, height: 900)
        )
        XCTAssertEqual(frame.origin, CGPoint(x: 8, y: 8))
    }

    func testHotkeyCanonicalModifierOrder() {
        let spec = HotkeySpec(keyCode: UInt16(kVK_ANSI_A), modifiers: [.command, .shift, .control])
        XCTAssertEqual(spec.displayText, "⌃⇧⌘A")
        XCTAssertEqual(spec, HotkeySpec(keyCode: UInt16(kVK_ANSI_A), modifiers: [.shift, .control, .command]))
    }
}

@MainActor
final class InteractionTests: XCTestCase {
    private func temporaryStore() -> ConfigStore {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("qp-interaction-\(UUID())")
        addTeardownBlock { try FileManager.default.removeItem(at: dir) }
        return ConfigStore(configURL: dir.appendingPathComponent("config.json"), watchFile: false)
    }

    func testSparseDropPersistsAndUsesPhysicalKeys() async throws {
        let store = temporaryStore()
        let original = store.config.globalPage.actions
        let source = original[1]
        ActionFactory.handleDrop([NSItemProvider(object: source.id.uuidString as NSString)],
                                 scope: .global, index: 11, store: store)
        for _ in 0..<50 where store.config.globalPage.slots.count != 12 {
            try await Task.sleep(for: .milliseconds(20))
        }
        let config = ConfigStore(configURL: store.configURL, watchFile: false).config
        let expected: [QuickAction?] = [original[0], nil] + original.dropFirst(2).map(Optional.some) + [nil, nil, nil, source]
        XCTAssertEqual(config.globalPage.slots, expected)
        let panel = PanelModel(config: config)
        XCTAssertNil(panel.action(forKeyTip: "2"))
        XCTAssertEqual(panel.action(forKeyTip: "F"), source)
        XCTAssertEqual(panel.action(forKeyTip: "Z"), config.contextPage(bundleID: nil).actions.first)
        panel.query = ""
        XCTAssertEqual(panel.searchResults.count, store.config.allActions.count)
        XCTAssertEqual(panel.searchResults.filter { $0.id == source.id }.count, 1)
    }

    func testFixedSlotExchangeDeleteAndRefill() throws {
        var config = AppConfig.defaultConfig()
        let initial = config.globalPage.actions
        let other = config.contextPage(bundleID: nil).actions[0]
        config.move(actionID: initial[1].id, to: .global, at: 6)
        var expected = initial.map(Optional.some)
        expected.swapAt(1, 6)
        XCTAssertEqual(config.globalPage.slots, expected)
        config.move(actionID: initial[1].id, to: .common, at: 0)
        expected[6] = other
        XCTAssertEqual(config.globalPage.slots, expected)
        XCTAssertEqual(config.contextPage(bundleID: nil).slots.first, initial[1])
        config.remove(actionID: initial[2].id)
        expected[2] = nil
        XCTAssertEqual(config.globalPage.slots, expected)
        config.upsert(initial[2], into: .global, at: 2)
        expected[2] = initial[2]
        XCTAssertEqual(config.globalPage.slots, expected)
        XCTAssertEqual(Set(config.allActions.map(\.id)).count, config.allActions.count)
    }

    func testVacatedLastRowCanBeRefilledAfterRestart() throws {
        var config = AppConfig.defaultConfig()
        let action = config.globalPage.actions[7]
        config.move(actionID: action.id, to: .global, at: 15)
        config.remove(actionID: action.id)
        let saved = try JSONDecoder().decode(AppConfig.self, from: JSONEncoder().encode(config))
        let model = PanelModel(config: saved)
        model.arranging = true
        model.expandedScope = .global
        XCTAssertGreaterThanOrEqual(model.visibleCount(saved.globalPage), 16)
        config.upsert(action, into: .global, at: 15)
        XCTAssertEqual(config.globalPage.slots.last, action)
        XCTAssertEqual(config.globalPage.actions.count, 8)
    }

    func testDragRevealsSpareRowsAndReturnsToCompactSize() {
        let config = AppConfig.defaultConfig()
        let model = PanelModel(config: config)
        let compact = model.panelSize
        model.arranging = true
        model.expandedScope = .global
        XCTAssertGreaterThan(model.visibleCount(config.globalPage), 8)
        model.expandedScope = .common
        XCTAssertGreaterThanOrEqual(model.visibleCount(model.contextPage), 8)
        XCTAssertGreaterThan(model.panelSize.height, compact.height)
        model.arranging = false
        XCTAssertEqual(model.panelSize, compact)
    }

    func testPreviewWithoutMutationAndCancelledDrag() {
        let config = AppConfig.defaultConfig()
        let model = PanelModel(config: config)
        let original = model.panelSize
        model.beginDrag(config.globalPage.actions[0].id)
        XCTAssertEqual(model.panelSize, original)
        model.destination = (.global, 2)
        XCTAssertEqual(model.displaced, config.globalPage.actions[2])
        model.destination = (.common, 1)
        XCTAssertEqual(model.displaced, model.contextPage.actions[1])
        model.destination = (.common, 3)
        XCTAssertNil(model.displaced)
        model.expandedScope = .common
        XCTAssertEqual(model.visibleCount(config.globalPage), 8)
        model.endDrag()
        XCTAssertNil(model.draggingID)
        XCTAssertNil(model.destination)
        XCTAssertEqual(model.config, config)
        XCTAssertEqual(model.panelSize, original)
    }

    func testUndoPreservesInterveningEdits() {
        let store = temporaryStore()
        let first = store.config.globalPage.actions[0]
        let next = store.config.globalPage.actions[1]
        store.update { $0.remove(actionID: first.id) }
        store.restoreDeleted(first, scope: .global, index: 0)
        XCTAssertEqual(store.config.globalPage.slots[0], first)
        store.update {
            $0.remove(actionID: first.id)
            $0.move(actionID: next.id, to: .global, at: 0)
        }
        store.restoreDeleted(first, scope: .global, index: 0)
        XCTAssertEqual(store.config.globalPage.slots[0], next)
        XCTAssertEqual(store.config.globalPage.slots.last, first)
        XCTAssertEqual(store.config.globalPage.actions.count, 8)
    }

    func testDraftProtectionOnSwitchAndQuit() throws {
        let store = temporaryStore()
        let controller = ActionEditorController(store: store) { _ in }
        let first = store.config.globalPage.actions[0]
        controller.edit(first)
        let window = try XCTUnwrap(NSApp.windows.first { $0.isVisible && $0.title == "编辑动作" })
        defer { window.close() }
        XCTAssertTrue(controller.mayCloseEditor())
        let draft = try XCTUnwrap(controller.activeModel)
        draft.draft.title = "未保存的名称"
        XCTAssertTrue(draft.hasChanges)
        func keepEditing() {
            let timer = Timer(timeInterval: 0.15, repeats: false) { _ in
                MainActor.assumeIsolated { NSApp.stopModal(withCode: .alertFirstButtonReturn) }
            }
            RunLoop.main.add(timer, forMode: .modalPanel)
        }
        keepEditing()
        controller.edit(store.config.globalPage.actions[1])
        XCTAssertTrue(controller.activeModel === draft)
        keepEditing()
        XCTAssertFalse(controller.mayCloseEditor())
        XCTAssertEqual(controller.activeModel?.draft.title, "未保存的名称")
        XCTAssertEqual(store.config.globalPage.actions[0], first)
    }

    func testNativeSearchFieldSelectionAndReturnToGrid() async throws {
        let store = temporaryStore()
        let input = InputMonitor()
        let controller = FloatingPanelController(store: store, input: input,
            callbacks: .init(run: { _, _ in XCTFail() }, openSettings: { XCTFail() }, openTriggers: { XCTFail() }, editAction: { _ in XCTFail() }, newAction: { _, _ in XCTFail() }))
        let screen = try XCTUnwrap(NSScreen.main).visibleFrame
        controller.show(at: CGPoint(x: screen.midX, y: screen.midY), searching: true)
        defer { controller.dismiss() }
        let panel = try XCTUnwrap(NSApp.windows.first { $0.isVisible && $0.level == .popUpMenu })
        for _ in 0..<30 where !(panel.firstResponder is NSTextView) { try await Task.sleep(for: .milliseconds(20)) }
        let editor = try XCTUnwrap(panel.firstResponder as? NSTextView, "key=\(panel.isKeyWindow) responder=\(String(describing: panel.firstResponder)) visible=\(panel.isVisible)")
        XCTAssertTrue(panel.isKeyWindow)
        editor.insertText("jx", replacementRange: NSRange(location: 0, length: 0))
        editor.setSelectedRange(NSRange(location: 1, length: 1))
        editor.insertText("t", replacementRange: editor.selectedRange())
        XCTAssertEqual(editor.string, "jt")
        XCTAssertEqual(panel.frame.height, Theme.Panel.headerHeight + Theme.Panel.searchRow + Theme.Panel.searchFooter)
        editor.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        XCTAssertFalse(panel.canBecomeKey)
        XCTAssertFalse(panel.isKeyWindow)
        XCTAssertTrue(controller.isVisible)
    }

    func testPanelDragExchangeAndEscape() async throws {
        let store = temporaryStore()
        let input = InputMonitor()
        let controller = FloatingPanelController(store: store, input: input,
            callbacks: .init(run: { _, _ in XCTFail("click instead of drag") }, openSettings: { XCTFail() }, openTriggers: { XCTFail() }, editAction: { _ in XCTFail() }, newAction: { _, _ in XCTFail() }))
        let screen = try XCTUnwrap(NSScreen.main).visibleFrame
        controller.show(at: CGPoint(x: screen.midX, y: screen.minY + 80))
        defer { controller.dismiss() }
        try await Task.sleep(for: .milliseconds(300))
        let panel = try XCTUnwrap(NSApp.windows.first { $0.isVisible && $0.level == .popUpMenu })
        let original = panel.frame
        let first = store.config.globalPage.actions[0]
        let second = store.config.globalPage.actions[1]
        let base = NSPoint(x: 38, y: original.height - 78)
        let hit = panel.contentView?.hitTest(base)
        XCTAssertTrue(hit is PanelDragSurface.Surface)
        let wid = panel.windowNumber
        for cancel in [true, false] {
            for (type, dx) in [(NSEvent.EventType.leftMouseDown, 0), (.leftMouseDragged, 7),
                               (.leftMouseDragged, 22), (.leftMouseDragged, 50), (.leftMouseDragged, 55)] {
                let point = CGPoint(x: base.x + CGFloat(dx), y: base.y)
                let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: wid, context: nil,
                    eventNumber: 1, clickCount: 1, pressure: 1))
                NSApp.postEvent(event, atStart: false)
                try await Task.sleep(for: .milliseconds(95))
            }
            XCTAssertEqual(panel.frame, original)
            XCTAssertTrue(controller.model.arranging)
            XCTAssertEqual(controller.model.displaced?.id, second.id)
            XCTAssertEqual(store.config.globalPage.actions[0].id, first.id)
            if cancel {
                // Dwell over the section boundary at the bottom of the screen.
                for x in [90, 100] {
                    let edge = try XCTUnwrap(NSEvent.mouseEvent(with: .leftMouseDragged,
                        location: CGPoint(x: CGFloat(x), y: original.height - 202), modifierFlags: [],
                        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: wid,
                        context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
                    NSApp.postEvent(edge, atStart: false)
                    try await Task.sleep(for: .milliseconds(100))
                }
                try await Task.sleep(for: .milliseconds(400))
                XCTAssertEqual(controller.model.expandedScope, .global)
                XCTAssertGreaterThan(panel.frame.height, original.height)
                let escape = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: base, modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: wid, context: nil,
                    characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53))
                NSApp.postEvent(escape, atStart: false)
                try await Task.sleep(for: .milliseconds(90))
            }
            let up = try XCTUnwrap(NSEvent.mouseEvent(with: .leftMouseUp, location: CGPoint(x: base.x + 55, y: base.y),
                modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: wid,
                context: nil, eventNumber: 1, clickCount: 1, pressure: 0))
            NSApp.postEvent(up, atStart: false)
            try await Task.sleep(for: .milliseconds(350))
            XCTAssertEqual(panel.frame, original)
            XCTAssertFalse(controller.model.arranging, "cancel=\(cancel)")
            XCTAssertEqual(store.config.globalPage.actions[0].id, cancel ? first.id : second.id)
            XCTAssertEqual(store.config.globalPage.actions[1].id, cancel ? second.id : first.id)
        }
    }

    func testPanelKeyboardSearchAndDismiss() throws {
        let store = temporaryStore()
        let input = InputMonitor()
        let controller = FloatingPanelController(store: store, input: input,
            callbacks: .init(run: { _, _ in XCTFail() }, openSettings: { XCTFail() }, openTriggers: { XCTFail() }, editAction: { _ in XCTFail() }, newAction: { _, _ in XCTFail() }))
        let screen = try XCTUnwrap(NSScreen.main).visibleFrame
        controller.show(at: CGPoint(x: screen.midX, y: screen.midY))
        defer { controller.dismiss() }
        let panel = try XCTUnwrap(NSApp.windows.first { $0.isVisible && $0.level == .popUpMenu })
        let original = panel.frame
        XCTAssertEqual(original.width, 242)
        XCTAssertNotNil(input.onOptionChanged)
        let flags = try XCTUnwrap(CGEvent(source: nil))
        for value: CGEventFlags in [.maskAlternate, []] {
            flags.flags = value
            XCTAssertFalse(input.handle(type: .flagsChanged, event: flags))
            XCTAssertEqual(panel.frame, original)
        }
        let intercept = try XCTUnwrap(input.keyInterceptor)
        func press(_ key: Int, _ text: String = "") {
            XCTAssertTrue(intercept(.init(keyCode: UInt16(key), modifiers: [], characters: text, isRepeat: false)))
        }
        press(kVK_Space, " ")
        let listHeight = panel.frame.height
        press(kVK_ANSI_J, "j")
        press(kVK_ANSI_T, "t")
        XCTAssertLessThan(panel.frame.height, listHeight)
        XCTAssertEqual(panel.frame.height, Theme.Panel.headerHeight + Theme.Panel.searchRow + Theme.Panel.searchFooter)
        XCTAssertEqual(panel.frame.maxY, original.maxY, accuracy: 1)
        press(kVK_Escape)
        XCTAssertEqual(panel.frame, original)
        press(kVK_Escape)
        XCTAssertFalse(controller.isVisible)
        XCTAssertNil(input.keyInterceptor)
        XCTAssertNil(input.onOptionChanged)
    }

    func testPositionKeyAndImmediateSearchReturnRunSameAction() async throws {
        let store = temporaryStore()
        let capture = try XCTUnwrap(store.config.globalPage.actions.first { $0.title == "截图" })
        store.update { $0.move(actionID: capture.id, to: .global, at: 4) }
        let input = InputMonitor()
        var executed: [QuickAction] = []
        let controller = FloatingPanelController(store: store, input: input, callbacks: .init(
            run: { action, _ in executed.append(action) }, openSettings: { XCTFail() }, openTriggers: { XCTFail() },
            editAction: { _ in XCTFail() }, newAction: { _, _ in XCTFail() }))
        defer { controller.dismiss() }
        let frame = try XCTUnwrap(NSScreen.main).visibleFrame
        let sequences = [[(kVK_ANSI_Q, "q")], [(kVK_Space, " "), (kVK_ANSI_J, "j"), (kVK_ANSI_T, "t"), (kVK_Return, "\r")]]
        for (index, sequence) in (sequences + [[(kVK_ANSI_Q, "q")]]).enumerated() {
            controller.show(at: CGPoint(x: frame.midX, y: frame.midY))
            let intercept = try XCTUnwrap(input.keyInterceptor)
            for (code, text) in sequence {
                XCTAssertTrue(intercept(.init(keyCode: UInt16(code), modifiers: index == sequences.count ? [.option] : [], characters: text, isRepeat: false)))
            }
            XCTAssertFalse(controller.isVisible)
            XCTAssertNil(input.keyInterceptor)
            for _ in 0..<50 where executed.count <= index { try await Task.sleep(for: .milliseconds(20)) }
            XCTAssertEqual(executed.count, index + 1)
            XCTAssertEqual(executed.last?.id, capture.id)
            XCTAssertEqual(executed.last?.primaryStep, .hotkey(spec: HotkeySpec(keyCode: UInt16(kVK_ANSI_4), modifiers: [.shift, .command])))
        }
    }

    func testEditorDraftOrderingValidationAndPersistence() throws {
        let store = temporaryStore()
        let original = try Data(contentsOf: store.configURL)
        let draft = QuickAction(title: "", steps: [])
        let model = ActionEditorModel(draft: draft, isNew: true, scope: .common) { _ in nil }
        XCTAssertFalse(model.canSave)
        let finder = InstalledApp(path: "/System/Library/CoreServices/Finder.app", name: "访达", bundleID: "com.apple.finder")
        model.chooseApp(finder, replacing: nil)
        XCTAssertEqual(model.draft.title, "访达")
        model.draft.title = "处理内容"
        let firstID = try XCTUnwrap(model.draft.steps.first?.id)
        let app = InstalledApp(path: "/System/Applications/Notes.app", name: "备忘录", bundleID: "com.apple.Notes")
        model.chooseApp(app, replacing: firstID)
        XCTAssertEqual(model.draft.title, "处理内容")
        XCTAssertEqual(model.draft.steps.first?.id, firstID)
        XCTAssertEqual(model.draft.primaryStep, .open(path: app.path))
        for kind in [StepKind.openURL(url: "https://"), .open(path: ""), .shell(script: " "), .runShortcut(name: ""),
                     .pasteText(text: "", pressReturn: true), .copyText(text: "")] {
            model.append(kind, suggestedName: "不覆盖标题")
            XCTAssertFalse(model.canSave)
            model.draft.steps.removeLast()
        }
        model.append(.delay(milliseconds: 100), suggestedName: "延时")
        model.move(firstID, by: 1)
        XCTAssertEqual(model.draft.steps.map(\.kind), [.delay(milliseconds: 100), .open(path: app.path)])
        XCTAssertTrue(model.canSave)
        XCTAssertEqual(try Data(contentsOf: store.configURL), original)
        store.update { $0.upsert(model.draft, into: model.scope, at: 0) }
        let saved = try Data(contentsOf: store.configURL)
        model.draft.title = "未保存的修改"
        let reloaded = ConfigStore(configURL: store.configURL, watchFile: false)
        XCTAssertEqual(reloaded.config.contextPage(bundleID: nil).actions.first?.title, "处理内容")
        XCTAssertEqual(try Data(contentsOf: store.configURL), saved)
    }

    func testMouseCaptureConsumesMatchingPairWithoutOpeningPanel() async throws {
        let input = InputMonitor()
        input.mouseButton = 4
        input.interceptMouse = false
        var captured: [Int] = []
        var triggers = 0
        input.onMouseTrigger = { _ in triggers += 1 }
        input.captureNextMouseButton { captured.append($0) }
        let button = try XCTUnwrap(CGMouseButton(rawValue: 4))
        let event = try XCTUnwrap(CGEvent(mouseEventSource: nil, mouseType: .otherMouseDown,
                                          mouseCursorPosition: .zero, mouseButton: button))
        XCTAssertEqual(event.getIntegerValueField(.mouseEventButtonNumber), 4)
        XCTAssertTrue(input.handle(type: .otherMouseDown, event: event))
        XCTAssertTrue(input.handle(type: .otherMouseUp, event: event))
        await Task.yield()
        try await Task.sleep(for: .milliseconds(30))
        XCTAssertEqual(captured, [4])
        XCTAssertEqual(triggers, 0)
        XCTAssertFalse(input.handle(type: .otherMouseDown, event: event))
        XCTAssertFalse(input.handle(type: .otherMouseUp, event: event))
        try await Task.sleep(for: .milliseconds(30))
        XCTAssertEqual(triggers, 1)
    }

    func testTriggerConflictsAndDisabledButtonSurviveReload() {
        let store = temporaryStore()
        let model = SettingsModel(store: store, accessibility: AccessibilityManager(), input: InputMonitor(),
                                  editor: ActionEditorController(store: store) { _ in })
        let key = HotkeySpec(keyCode: 35, modifiers: [.command, .option])
        model.assignShortcut(key, to: \.panelHotkey)
        model.assignShortcut(key, to: \.searchHotkey)
        XCTAssertEqual(model.shortcutConflict, "呼出面板")
        XCTAssertNil(store.config.trigger.searchHotkey)
        model.update { $0.trigger.mouseButton = nil }
        let saved = ConfigStore(configURL: store.configURL, watchFile: false)
        XCTAssertEqual(saved.config.trigger.panelHotkey, key)
        XCTAssertNil(saved.config.trigger.mouseButton)
        model.assignShortcut(nil, to: \.panelHotkey)
        model.assignShortcut(key, to: \.searchHotkey)
        XCTAssertNil(model.shortcutConflict)
        XCTAssertEqual(store.config.trigger.searchHotkey, key)
        var draft = store.config.globalPage.actions[0]
        draft.hotkey = key
        let editor = ActionEditorModel(draft: draft, isNew: false, scope: .global) { _ in "搜索动作" }
        XCTAssertFalse(editor.canSave)
    }

    func testWriteFailureDoesNotPublishUnsavedTrigger() throws {
        let store = temporaryStore()
        let previous = store.config
        try FileManager.default.moveItem(at: store.configURL, to: store.configURL.appendingPathExtension("original"))
        try FileManager.default.createDirectory(at: store.configURL, withIntermediateDirectories: false)
        XCTAssertFalse(store.update { $0.trigger.mouseButton = 12 })
        XCTAssertNotNil(store.lastError)
        XCTAssertEqual(store.config, previous)
    }

    func testExternalChangeImmediatelyAfterLocalSave() async throws {
        let temp = temporaryStore()
        let store = ConfigStore(configURL: temp.configURL)
        store.update { $0.trigger.mouseButton = 8 }
        var external = store.config
        external.trigger.mouseButton = 9
        try JSONEncoder().encode(external).write(to: store.configURL, options: .atomic)
        for _ in 0..<30 where store.config.trigger.mouseButton != 9 {
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertEqual(store.config.trigger.mouseButton, 9)
    }

    func testWindowRecordingWithoutGlobalListener() throws {
        let store = temporaryStore()
        let model = SettingsModel(store: store, accessibility: AccessibilityManager(), input: InputMonitor(),
                                  editor: ActionEditorController(store: store) { _ in })
        model.destination = .trigger
        let button = try XCTUnwrap(CGMouseButton(rawValue: 5))
        let cg = try XCTUnwrap(CGEvent(mouseEventSource: nil, mouseType: .otherMouseDown,
                                      mouseCursorPosition: .zero, mouseButton: button))
        let event = try XCTUnwrap(NSEvent(cgEvent: cg))
        XCTAssertFalse(model.consumeLocalMouse(event))
        model.captureMouseButton()
        XCTAssertTrue(model.consumeLocalMouse(event))
        XCTAssertFalse(model.capturingMouse)
        XCTAssertFalse(model.consumeLocalMouse(event))
        XCTAssertEqual(ConfigStore(configURL: store.configURL, watchFile: false).config.trigger.mouseButton, 5)
        model.captureMouseButton()
        model.destination = .general
        XCTAssertFalse(model.consumeLocalMouse(event))
    }

    func testClickInSettingsDismissesPanel() throws {
        let input = InputMonitor()
        let controller = FloatingPanelController(store: temporaryStore(), input: input,
            callbacks: .init(run: { _, _ in XCTFail() }, openSettings: { XCTFail() }, openTriggers: { XCTFail() },
                             editAction: { _ in XCTFail() }, newAction: { _, _ in XCTFail() }))
        let window = NSWindow(contentRect: NSRect(x: 40, y: 40, width: 300, height: 200),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.orderFront(nil)
        defer { window.orderOut(nil); controller.dismiss() }
        controller.show(at: CGPoint(x: 500, y: 400))
        XCTAssertTrue(controller.isVisible)
        let click = try XCTUnwrap(NSEvent.mouseEvent(with: .leftMouseDown, location: CGPoint(x: 40, y: 40),
            modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
            eventNumber: 1, clickCount: 1, pressure: 1))
        NSApp.sendEvent(click)
        XCTAssertFalse(controller.isVisible)
        XCTAssertNil(input.keyInterceptor)
    }

    func testMouseMenuHitAreaAndManualSelection() throws {
        let store = temporaryStore()
        store.update { $0.trigger.mouseButton = 7 }
        let model = SettingsModel(store: store, accessibility: AccessibilityManager(), input: InputMonitor(),
                                  editor: ActionEditorController(store: store) { _ in })
        model.destination = .trigger
        let host = NSHostingView(rootView: SettingsView(model: model))
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: SettingsView.size),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        window.setFrameOrigin(CGPoint(x: -10_000, y: -10_000))
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.15))

        func mouseMenu(in view: NSView) -> NSPopUpButton? {
            if let button = view as? NSPopUpButton, button.itemTitles.contains("鼠标中键") { return button }
            return view.subviews.lazy.compactMap { mouseMenu(in: $0) }.first
        }
        let button = try XCTUnwrap(mouseMenu(in: host))
        XCTAssertEqual(button.itemTitles, ["未启用", "鼠标中键", "侧键 · 后退", "侧键 · 前进", "鼠标按键 7"])
        XCTAssertEqual(button.indexOfSelectedItem, 4)
        let field = button.convert(button.alignmentRect(forFrame: button.frame), from: button.superview)
        XCTAssertEqual(field.size, CGSize(width: 120, height: 30))
        for x: CGFloat in [1, 30, 85, 105, 119] {
            for y: CGFloat in [1, 15, 29] {
                let point = button.convert(CGPoint(x: field.minX + x, y: field.minY + y), to: host.superview)
                XCTAssertTrue(host.hitTest(point) === button, "point \(point), hit \(String(describing: host.hitTest(point)))")
            }
        }
        for (index, value) in ([nil, 2, 3, 4] as [Int?]).enumerated() {
            button.selectItem(at: index)
            XCTAssertTrue(button.sendAction(button.action, to: button.target))
            XCTAssertEqual(model.config.trigger.mouseButton, value)
            XCTAssertFalse(model.capturingMouse)
            let reloaded = ConfigStore(configURL: store.configURL, watchFile: false)
            XCTAssertEqual(reloaded.config.trigger.mouseButton, value)
        }
    }

    func testLeavingTriggerSettingsCancelsCapture() {
        let store = temporaryStore()
        let input = InputMonitor()
        let editor = ActionEditorController(store: store) { _ in }
        let model = SettingsModel(store: store, accessibility: AccessibilityManager(), input: input, editor: editor)
        model.destination = .trigger
        model.captureMouseButton()
        XCTAssertTrue(model.capturingMouse)
        model.destination = .general
        XCTAssertFalse(model.capturingMouse)
    }

    func testRecorderReleasesHotkeysOnEscapeWindowChangeAndClose() async throws {
        let previousApp = NSWorkspace.shared.frontmostApplication
        let input = InputMonitor()
        var captured: HotkeySpec?
        var cancelled = false
        let view = HotkeyRecorder(hotkey: Binding(get: { captured }, set: { captured = $0 }),
                                  allowsClear: false, requiresModifier: false, recordOnAppear: true,
                                  onCancelRecording: { cancelled = true })
            .environment(\.hotkeySuspender, { input.suspendHotkeys($0) })
        let frame = try XCTUnwrap(NSScreen.main).visibleFrame
        let rect = CGRect(x: frame.minX + 10, y: frame.minY + 10, width: 300, height: 80)
        // A recorder lives in an active editor or settings window. Only the launcher is nonactivating.
        let window = NSWindow(contentRect: rect, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        let other = NSWindow(contentRect: rect, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "Flick 录制测试"
        other.title = "Flick 输入测试"
        let field = NSTextField(frame: CGRect(x: 10, y: 20, width: 260, height: 24))
        other.contentView?.addSubview(field)
        defer {
            window.orderOut(nil)
            other.orderOut(nil)
            if NSApp.isActive { previousApp?.activate() }
        }
        window.contentViewController = NSHostingController(rootView: view)
        NSApp.activate(ignoringOtherApps: true)
        func focus(_ target: NSWindow) async throws {
            target.makeKeyAndOrderFront(nil)
            for _ in 0..<50 where !target.isKeyWindow {
                try await Task.sleep(for: .milliseconds(20))
            }
            try await Task.sleep(for: .milliseconds(60))
            XCTAssertTrue(target.isKeyWindow, "active=\(NSApp.isActive), visible=\(target.isVisible), canBecomeKey=\(target.canBecomeKey), keyWindow=\(NSApp.keyWindow === target)")
            XCTAssertTrue(NSApp.keyWindow === target)
        }
        func send(_ target: NSWindow, _ keyCode: Int, _ characters: String) throws {
            let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: target.windowNumber, context: nil, characters: characters, charactersIgnoringModifiers: characters,
                isARepeat: false, keyCode: UInt16(keyCode)))
            NSApp.sendEvent(event)
        }
        try await focus(window)
        XCTAssertTrue(input.hotkeysSuspended)
        try send(window, kVK_Escape, "\u{1b}")
        XCTAssertTrue(cancelled)
        XCTAssertFalse(input.hotkeysSuspended)
        XCTAssertNil(captured)
        try await focus(other)
        try await focus(window)
        XCTAssertTrue(input.hotkeysSuspended)
        try await focus(other)
        XCTAssertFalse(input.hotkeysSuspended)
        XCTAssertTrue(other.makeFirstResponder(field))
        try send(other, kVK_ANSI_X, "x")
        XCTAssertEqual(field.stringValue, "x")
        XCTAssertNil(captured)
        try await focus(window)
        try send(window, kVK_F5, "\u{f708}")
        XCTAssertEqual(captured, HotkeySpec(keyCode: UInt16(kVK_F5), modifiers: []))
        XCTAssertFalse(input.hotkeysSuspended)
        try await focus(other)
        try await focus(window)
        XCTAssertTrue(input.hotkeysSuspended)
        window.contentViewController = nil
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertFalse(input.hotkeysSuspended)
    }

    func testEditorWindowFollowsContentAndKeepsTop() throws {
        let store = temporaryStore()
        let model = ActionEditorModel(draft: QuickAction(title: "", steps: []), isNew: true, scope: .global) { _ in nil }
        let view = ActionEditorView(model: model, iconsDirectory: store.iconsDirectory, onSave: {}, onCancel: {}, onDelete: {})
        let host = NSHostingController(rootView: view)
        host.sizingOptions = [.preferredContentSize, .minSize, .maxSize]
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: ActionEditorView.size), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.contentViewController = host
        window.setContentSize(host.view.fittingSize)
        window.setFrameOrigin(CGPoint(x: -10_000, y: -10_000))
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        let top = window.frame.maxY
        func checkSize() {
            RunLoop.main.run(until: Date().addingTimeInterval(0.15))
            XCTAssertEqual(window.contentLayoutRect.size, ActionEditorView.size(for: model.draft))
            XCTAssertEqual(window.frame.maxY, top, accuracy: 1)
        }
        checkSize()
        model.append(.screenOCR, suggestedName: "识字")
        checkSize()
        model.append(.delay(milliseconds: 50), suggestedName: "等候")
        checkSize()
        model.draft.steps.removeAll()
        checkSize()
    }
}
