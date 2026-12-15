import SwiftUI

struct PanelView: View {
    @ObservedObject var model: PanelModel
    let handlers: ActionGridHandlers
    let onRunSearchResult: (QuickAction) -> Void
    let onTogglePin: () -> Void
    let onOpenSettings: () -> Void
    let onQueryChange: (String?) -> Void
    let onCreateAppPage: () -> Void
    /// Off-screen renders can't sample the desktop.
    var liveMaterial = true

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Panel.cornerRadius, style: .continuous)
        let size = model.panelSize
        VStack(spacing: 0) {
            header
                .padding(.horizontal, Theme.Panel.padding)
                .frame(height: Theme.Panel.headerHeight)
                .overlay(alignment: .bottom) { rule }
            if model.isSearching {
                searchBody
            } else if model.sectionsHeight + Theme.Panel.headerHeight + Theme.Panel.padding > size.height {
                ScrollView { sections }.id(model.contextPage.id)
            } else {
                sections
            }
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .background(backdrop)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color.white.opacity(scheme == .dark ? 0.19 : 0.78), lineWidth: 1).allowsHitTesting(false))
    }

    private var rule: some View {
        Rectangle().fill(Theme.hairline).frame(height: 0.5).padding(.horizontal, Theme.Panel.padding)
    }

    private var header: some View {
        HStack(spacing: 4) {
            if let query = model.query {
                HStack(spacing: 9) {
                    Image(systemName: "magnifyingglass").font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.accent)
                    PanelSearchField(query: query, change: onQueryChange,
                                     select: { model.selectResult(by: $0, wrap: $1) }) {
                        if model.searchResults.indices.contains(model.searchSelection) {
                            onRunSearchResult(model.searchResults[model.searchSelection])
                        }
                    }
                }.padding(.leading, 4).frame(maxWidth: .infinity)
            } else {
                Button { onQueryChange("") } label: {
                    HStack(spacing: 9) {
                        Image(systemName: "magnifyingglass").font(.system(size: 15, weight: .medium))
                        Text("搜索动作").font(.system(size: 14))
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(Theme.secondary).padding(.leading, 4)
                    .frame(height: 38).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            if let query = model.query, !query.isEmpty {
                HeaderButton(symbol: "xmark.circle.fill", help: "清空搜索") { onQueryChange("") }
            }
            HeaderButton(symbol: model.isPinned ? "pin.fill" : "pin", active: model.isPinned,
                         help: model.isPinned ? "取消固定" : "固定面板", action: onTogglePin)
            Menu {
                Button("新建全局动作…") { handlers.add(.global, model.config.globalPage.slots.count) }
                Button("新建当前页动作…") { handlers.add(model.contextPage.scope, model.contextPage.slots.count) }
                if !model.hasDedicatedPage && model.contextApp.bundleID != nil {
                    Button("为" + model.contextApp.name + "新建专属页…", action: onCreateAppPage)
                }
                Divider()
                Button("Flick 设置…", action: onOpenSettings)
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Theme.secondary).frame(width: 24, height: 30)
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel("更多操作")
        }
    }

    private var sections: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: Theme.Panel.sectionGap)
            ActionGridView(scope: .global, slots: model.config.globalPage.slots, columns: model.columns, visibleCount: model.visibleCount(model.config.globalPage),
                           keyTips: model.visibleTips(forContext: false), draggingID: model.draggingID, displaced: model.displaced,
                           previewIndex: model.destination?.scope == .global ? model.destination?.index : nil, handlers: handlers)
            Rectangle().fill(Theme.hairline).frame(height: 0.5).frame(height: Theme.Panel.sectionGap)
            if model.arranging {
                RowExpansion(scope: .global, handlers: handlers).frame(height: Theme.Panel.sectionLabelHeight)
            } else { contextLabel.frame(height: Theme.Panel.sectionLabelHeight) }
            ActionGridView(scope: model.contextPage.scope, slots: model.contextPage.slots, columns: model.columns, visibleCount: model.visibleCount(model.contextPage),
                           keyTips: model.visibleTips(forContext: true), draggingID: model.draggingID, displaced: model.displaced,
                           previewIndex: model.destination?.scope == model.contextPage.scope ? model.destination?.index : nil, handlers: handlers)
        }
        .font(.system(size: 13, weight: .semibold))
        .padding(.horizontal, Theme.Panel.padding)
        .padding(.bottom, Theme.Panel.padding)
        .overlay(alignment: .bottom) {
            if model.arranging {
                RowExpansion(scope: model.contextPage.scope, handlers: handlers).frame(height: Theme.Panel.padding + 5)
            }
        }
    }

    private var contextLabel: some View {
        Text(model.hasDedicatedPage ? model.contextPage.scope.displayName : "通用动作")
            .lineLimit(1).font(.system(size: 11.5, weight: .regular))
            .foregroundStyle(Theme.secondary)
            .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 5)
    }

    @ViewBuilder
    private var searchBody: some View {
        let results = model.searchResults
        if results.isEmpty {
            VStack(spacing: 6) {
                Image(systemName: "magnifyingglass").font(.system(size: 22)).foregroundStyle(Theme.secondary)
                Text("没有找到动作").font(.system(size: 14, weight: .semibold))
                Text("试试更短的名称或拼音首字母").font(.system(size: 12)).foregroundStyle(Theme.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(results.enumerated()), id: \.element.id) { index, action in
                            let location = model.config.location(of: action.id)
                            SearchRow(action: action, page: location.map { model.config.pages[$0.page].scope.displayName } ?? "",
                                      selected: index == model.searchSelection) { onRunSearchResult(action) }
                                .id(index)
                        }
                    }
                    .padding(.horizontal, 8)
                }
                .scrollBounceBehavior(.basedOnSize)
                .onChange(of: model.searchSelection) { _, index in proxy.scrollTo(index) }
                .onChange(of: model.query) { _, _ in proxy.scrollTo(0, anchor: .top) }
            }
        }
        HStack(spacing: 6) {
            Button { onQueryChange(nil) } label: {
                HStack(spacing: 5) { PositionKey(text: "esc"); Text("返回") }
                    .frame(height: 30).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Spacer(minLength: 0)
            if !results.isEmpty {
                Text("\(model.searchSelection + 1) / \(results.count)").monospacedDigit().padding(.trailing, 6)
                PositionKey(text: "↩")
                Text("执行")
            }
        }
        .font(.system(size: 11.5, weight: .medium)).foregroundStyle(Theme.secondary)
        .padding(.horizontal, Theme.Panel.padding)
        .frame(height: Theme.Panel.searchFooter)
        .overlay(alignment: .top) { rule }
    }

    private var backdrop: some View {
        let dark = scheme == .dark
        return ZStack {
            if liveMaterial && !reduceTransparency {
                VisualEffectBackground(material: .popover)
                LinearGradient(colors: dark
                    ? [Color(white: 0.19).opacity(0.38), Color(white: 0.09).opacity(0.46)]
                    : [.white.opacity(0.51), Color(red: 0.94, green: 0.99, blue: 0.99).opacity(0.26)],
                    startPoint: .topLeading, endPoint: .bottomTrailing)
            } else {
                Theme.canvas(scheme)
            }
        }
    }
}

private struct SearchRow: View {
    let action: QuickAction
    let page: String
    let selected: Bool
    let run: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: run) {
            HStack(spacing: 9) {
                ActionIconView(action: action, scale: 0.8)
                VStack(alignment: .leading, spacing: 2) {
                    Text(action.title).font(.system(size: 13, weight: .semibold))
                    Text(action.displayDetail).font(.system(size: 11.5)).foregroundStyle(Theme.secondary)
                }
                .layoutPriority(1)
                Spacer(minLength: 0)
                Text(page).font(.system(size: 11.5)).foregroundStyle(Theme.secondary).frame(maxWidth: 85, alignment: .trailing)
                if selected { Image(systemName: "return").foregroundStyle(Theme.accent) }
            }
            .lineLimit(1).padding(.horizontal, 10)
            .frame(height: Theme.Panel.searchRow - 4)
            .background(selected ? Theme.accent.opacity(0.13) : Color.primary.opacity(hover ? 0.06 : 0),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .padding(.vertical, 2).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help("\(action.title) · \(page) · \(action.displayDetail)")
    }
}

private struct HeaderButton: View {
    let symbol: String
    var active = false
    let help: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(active ? Theme.accent : (hover ? Color.primary : Theme.secondary))
                .frame(width: 24, height: 30)
                .background(active ? Theme.accent.opacity(0.14) : Color.primary.opacity(hover ? 0.07 : 0), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .accessibilityLabel(help).help(help)
    }
}
