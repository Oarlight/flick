import SwiftUI

/// Searchable grid of installed apps. Icons are loaded per visible cell and freed with the sheet.
struct AppPickerView: View {
    var requiresBundleID = false
    let onPick: (InstalledApp) -> Void
    let onCancel: () -> Void

    @State private var apps: [InstalledApp] = []
    @State private var keys: [String: ActionSearch.Keys] = [:]
    @State private var query = ""
    @State private var loading = true
    @FocusState private var searchFocused: Bool
    @Environment(\.colorScheme) private var scheme

    private var filtered: [InstalledApp] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return apps }
        let matches: [(InstalledApp, Int)] = apps.compactMap { app in
            guard let k = keys[app.path], let score = ActionSearch.score(query: q, keys: k) else { return nil }
            return (app, score)
        }
        return matches.sorted { $0.1 > $1.1 }.map(\.0)
    }

    var body: some View {
        let results = filtered
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.accent)
                TextField("搜索应用名称或拼音首字母", text: $query)
                    .textFieldStyle(.plain).font(.system(size: 14)).focused($searchFocused)
                    .onSubmit { if let first = results.first { onPick(first) } }
                if !query.isEmpty {
                    Button { query = ""; searchFocused = true } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.secondary)
                    }
                    .buttonStyle(.plain).accessibilityLabel("清空搜索")
                }
            }
            .padding(.horizontal, 20).frame(height: 54)

            Divider()

            Group {
                if loading {
                    ProgressView().controlSize(.small)
                } else if results.isEmpty {
                    ContentUnavailableView("没有找到应用", systemImage: "magnifyingglass", description: Text("试试其他名称或拼音首字母。"))
                } else {
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVGrid(columns: Array(repeating: GridItem(.fixed(84), spacing: 4), count: 6), spacing: 8) {
                                ForEach(results) { app in
                                    AppCell(app: app, selected: app.id == results.first?.id) { onPick(app) }
                                }
                            }
                            .padding(.vertical, 12)
                        }
                        .scrollBounceBehavior(.basedOnSize)
                        .onChange(of: query) { _, _ in
                            if let first = results.first { proxy.scrollTo(first.id, anchor: .top) }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.canvas(scheme))

            Divider()
            HStack(spacing: 6) {
                if let first = results.first {
                    PositionKey(text: "↩")
                    Text("选择 \(first.name)").lineLimit(1)
                }
                Spacer()
                if !loading { Text("\(results.count) 个应用").monospacedDigit().padding(.trailing, 8) }
                Button("取消", action: onCancel).keyboardShortcut(.cancelAction).controlSize(.large)
            }
            .font(.system(size: 12)).foregroundStyle(Theme.secondary)
            .padding(.horizontal, 18).frame(height: 54)
        }
        .frame(width: 560, height: 470)
        .task {
            searchFocused = true
            let scanned = await AppCatalog.scan().filter { !requiresBundleID || $0.bundleID?.isEmpty == false }
            guard !Task.isCancelled else { return }
            var built: [String: ActionSearch.Keys] = [:]
            for app in scanned { built[app.path] = ActionSearch.keys(for: app.name) }
            apps = scanned
            keys = built
            loading = false
        }
    }
}

private struct AppCell: View {
    let app: InstalledApp
    let selected: Bool
    let onPick: () -> Void
    @State private var hover = false
    @State private var icon: NSImage?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        Button(action: onPick) {
            VStack(spacing: 4) {
                Group {
                    if let icon {
                        Image(nsImage: icon).resizable().interpolation(.high)
                    } else {
                        RoundedRectangle(cornerRadius: 9).fill(Color.primary.opacity(0.06))
                    }
                }
                .frame(width: 44, height: 44)
                Text(app.name)
                    .font(.system(size: 11.5, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? Theme.accent : Color.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .frame(width: 84, height: 76)
            .background(selected ? Theme.accent.opacity(0.12) : Color.primary.opacity(hover ? 0.06 : 0), in: shape)
            .overlay(shape.strokeBorder(Theme.accent.opacity(selected ? 0.50 : 0), lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .onHover { hover = $0 }
        .help(app.path)
        .onAppear {
            // Not cached in AppIconCache: the picker shows hundreds of apps the panel never needs.
            if icon == nil { icon = NSWorkspace.shared.icon(forFile: app.path) }
        }
        .onDisappear { icon = nil }
    }
}
