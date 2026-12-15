import AppKit
import Combine

/// Observable state of the floating panel. The NSPanel and its SwiftUI tree are created once and reused.
@MainActor
final class PanelModel: ObservableObject {
    struct ContextApp: Equatable {
        let bundleID: String?
        let name: String
    }

    @Published private(set) var config: AppConfig
    @Published var contextApp: ContextApp = ContextApp(bundleID: nil, name: "")
    @Published var arranging = false
    @Published var draggingID: UUID?
    @Published var destination: (scope: PageScope, index: Int)?
    @Published var expandedScope: PageScope?

    func beginDrag(_ id: UUID) {
        draggingID = id
        destination = nil
        expandedScope = nil
        arranging = true
    }

    func endDrag() {
        destination = nil
        draggingID = nil
        expandedScope = nil
        arranging = false
    }

    var displaced: QuickAction? {
        guard let destination, let page = config.pages.first(where: { $0.scope == destination.scope }),
              page.slots.indices.contains(destination.index),
              let action = page.slots[destination.index], action.id != draggingID else { return nil }
        return action
    }

    func visibleCount(_ page: ActionPage) -> Int {
        let count = page.slots.count
        guard arranging, expandedScope == page.scope else { return count }
        let reserved = page.scope == .global ? globalRows : contextRows
        let occupied = GridMetrics.rows(actionCount: count, columns: columns, minRows: 0)
        return max(max(reserved, occupied + 1) * columns, page.dragExtent)
    }

    @Published var isPinned = false
    @Published var optionHeld = false

    func visibleTips(forContext: Bool) -> [String] {
        optionHeld ? keyTips(forContext: forContext) : []
    }
    /// nil = normal grid; non-nil = search mode (possibly empty while typing starts).
    @Published var query: String? {
        didSet { refreshSearch() }
    }
    @Published var searchSelection = 0
    private(set) var searchResults: [QuickAction] = []
    @Published var heightLimit: CGFloat = .greatestFiniteMagnitude

    private var searchKeyCache: [String: ActionSearch.Keys] = [:]

    init(config: AppConfig) {
        self.config = config
        indexTitles()
    }

    func apply(_ config: AppConfig) {
        let pagesChanged = self.config.pages != config.pages
        self.config = config
        guard pagesChanged else { return }
        let selected = searchResults.indices.contains(searchSelection) ? searchResults[searchSelection].id : nil
        indexTitles()
        refreshSearch(keeping: selected)
    }

    // Transliteration is expensive on first use. Keep it out of the event tap and reuse unchanged titles.
    private func indexTitles() {
        let titles = Set(config.allActions.map(\.title))
        searchKeyCache = searchKeyCache.filter { titles.contains($0.key) }
        for title in titles where searchKeyCache[title] == nil {
            searchKeyCache[title] = ActionSearch.keys(for: title)
        }
    }

    var columns: Int { config.panel.columns }

    var contextPage: ActionPage { config.contextPage(bundleID: contextApp.bundleID) }

    var hasDedicatedPage: Bool { config.appPage(bundleID: contextApp.bundleID) != nil }

    var globalRows: Int {
        GridMetrics.rows(actionCount: config.globalPage.slots.count, columns: columns, minRows: config.panel.globalRows)
    }

    var contextRows: Int {
        GridMetrics.rows(actionCount: contextPage.slots.count, columns: columns, minRows: config.panel.contextRows)
    }

    var isSearching: Bool { query != nil }

    private func refreshSearch(keeping selected: UUID? = nil) {
        guard let query else {
            searchResults = []
            searchSelection = 0
            return
        }
        let pool = config.allActions
        searchResults = query.isEmpty ? pool : ActionSearch.filter(pool, query: query, cache: &searchKeyCache)
        searchSelection = selected.flatMap { id in searchResults.firstIndex { $0.id == id } } ?? 0
    }

    func selectResult(by delta: Int, wrap: Bool = false) {
        guard !searchResults.isEmpty else { return }
        let next = searchSelection + delta
        let count = searchResults.count
        searchSelection = wrap ? (next + count) % count : next.clamped(to: 0...(count - 1))
    }

    /// Key tip for every slot, global rows first, then context rows (Quicker's 1234/QWER/ASDF/ZXCV).
    func keyTips(forContext: Bool) -> [String] {
        Self.keyTips(config: config, forContext: forContext, rowCount: forContext ? contextRows : globalRows)
    }

    static func keyTips(config: AppConfig, forContext: Bool, rowCount: Int) -> [String] {
        guard config.panel.showKeyTips else { return [] }
        let columns = config.panel.columns
        let startRow = forContext ? GridMetrics.rows(actionCount: config.globalPage.slots.count, columns: columns, minRows: config.panel.globalRows) : 0
        var tips: [String] = []
        for r in startRow..<(startRow + rowCount) {
            for c in 0..<columns {
                let row = r < KeyCodeMap.keyTipRows.count ? KeyCodeMap.keyTipRows[r] : []
                tips.append(c < row.count ? row[c] : "")
            }
        }
        return tips
    }

    /// Action bound to the typed positional key, if any.
    func action(forKeyTip key: String) -> QuickAction? {
        guard !key.isEmpty else { return nil }
        let upper = key.uppercased()
        let global = config.globalPage.slots
        if let i = keyTips(forContext: false).firstIndex(of: upper), i < global.count {
            return global[i]
        }
        let context = contextPage.slots
        if let i = keyTips(forContext: true).firstIndex(of: upper), i < context.count {
            return context[i]
        }
        return nil
    }

    var sectionsHeight: CGFloat {
        Theme.Panel.sectionLabelHeight + Theme.Panel.sectionGap
            + GridMetrics.height(count: visibleCount(config.globalPage), columns: columns)
            + GridMetrics.height(count: visibleCount(contextPage), columns: columns)
            + Theme.Panel.sectionGap
    }

    var panelSize: CGSize {
        let width = GridMetrics.width(columns: columns) + Theme.Panel.padding * 2
        let height: CGFloat
        if isSearching {
            let visible = min(searchResults.count, Theme.Panel.visibleResults)
            let list = visible == 0 ? Theme.Panel.emptySearch : CGFloat(visible) * Theme.Panel.searchRow
            height = Theme.Panel.headerHeight + list + Theme.Panel.searchFooter
        } else {
            height = Theme.Panel.headerHeight + sectionsHeight + Theme.Panel.padding
        }
        return CGSize(width: width, height: min(height, heightLimit))
    }
}
