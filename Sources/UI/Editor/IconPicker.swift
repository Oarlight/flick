import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// 自动 / 符号 / 图片 — the three ways an action can look.
struct IconPicker: View {
    @Binding var icon: ActionIcon
    let iconsDirectory: URL
    /// Fallback symbol/color when switching from auto to symbol.
    let suggested: (String, BadgeColor)

    @State private var showSymbols = false

    private enum Mode: String, CaseIterable { case auto = "自动", symbol = "符号", image = "图片" }

    private var mode: Binding<Mode> {
        Binding(
            get: {
                switch icon {
                case .auto: return .auto
                case .symbol: return .symbol
                case .image: return .image
                }
            },
            set: { newMode in
                switch newMode {
                case .auto: icon = .auto
                case .symbol:
                    if case .symbol = icon { return }
                    icon = .symbol(name: suggested.0, color: suggested.1)
                case .image: pickImage()
                }
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("", selection: mode) {
                ForEach(Mode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()

            if case .symbol(let name, let color) = icon {
                HStack(spacing: 6) {
                    Button {
                        showSymbols.toggle()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: name)
                            Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)).foregroundStyle(.secondary)
                        }
                        .frame(width: 44, height: 22)
                    }
                    .popover(isPresented: $showSymbols, arrowEdge: .bottom) {
                        SymbolGrid(selected: name) { picked in
                            icon = .symbol(name: picked, color: color)
                            showSymbols = false
                        }
                    }
                    ForEach(BadgeColor.allCases, id: \.self) { c in
                        Button {
                            icon = .symbol(name: name, color: c)
                        } label: {
                            Circle()
                                .fill(LinearGradient(colors: c.gradient, startPoint: .top, endPoint: .bottom))
                                .frame(width: 16, height: 16)
                                .overlay(Circle().strokeBorder(Color.primary.opacity(c == color ? 0.8 : 0), lineWidth: 2).padding(-3))
                        }
                        .buttonStyle(.plain)
                        .help(c.displayName)
                    }
                }
            } else if case .image(let path) = icon {
                HStack(spacing: 6) {
                    Text((path as NSString).lastPathComponent)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Button("更换…", action: pickImage).controlSize(.small)
                }
            }
        }
    }

    private func pickImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .icns, .tiff, .heic, .svg]
        panel.allowsMultipleSelection = false
        panel.message = "选择一张图片作为按钮图标（建议正方形 PNG）"
        guard panel.runModal() == .OK, let source = panel.url else { return }
        do {
            try FileManager.default.createDirectory(at: iconsDirectory, withIntermediateDirectories: true)
            let dest = iconsDirectory.appendingPathComponent("\(UUID().uuidString).\(source.pathExtension.lowercased())")
            try FileManager.default.copyItem(at: source, to: dest)
            icon = .image(path: dest.path)
        } catch {
            NSSound.beep()
        }
    }
}

private struct SymbolGrid: View {
    let selected: String
    let onPick: (String) -> Void

    static let symbols: [String] = [
        "bolt.fill", "star.fill", "heart.fill", "flag.fill", "bookmark.fill", "tag.fill",
        "magnifyingglass", "globe", "safari", "link", "paperplane.fill", "envelope.fill",
        "message.fill", "phone.fill", "video.fill", "camera.viewfinder", "photo", "doc.text.fill",
        "doc.on.clipboard", "doc.plaintext", "folder.fill", "tray.full.fill", "archivebox.fill", "trash.fill",
        "terminal", "chevron.left.forwardslash.chevron.right", "curlybraces", "hammer.fill", "wrench.and.screwdriver.fill", "gearshape.fill",
        "command", "keyboard", "character.cursor.ibeam", "textformat", "text.viewfinder", "qrcode",
        "clock", "calendar", "timer", "alarm.fill", "hourglass", "stopwatch",
        "speaker.wave.2.fill", "hifispeaker.2", "headphones", "music.note", "mic.fill", "airplayaudio",
        "sun.max.fill", "moon.fill", "cloud.fill", "wifi", "network", "lock.fill",
        "cart.fill", "creditcard.fill", "chart.bar.fill", "map.fill", "house.fill", "person.fill",
        "cup.and.saucer.fill", "fork.knife", "gamecontroller.fill", "sparkles", "wand.and.stars", "lightbulb.fill"
    ]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(32), spacing: 4), count: 8), spacing: 4) {
                ForEach(Self.symbols, id: \.self) { symbol in
                    Button {
                        onPick(symbol)
                    } label: {
                        Image(systemName: symbol)
                            .font(.system(size: 14))
                            .frame(width: 32, height: 32)
                            .background(
                                RoundedRectangle(cornerRadius: 7)
                                    .fill(symbol == selected ? Color.accentColor.opacity(0.2) : Color.primary.opacity(0.04))
                            )
                    }
                    .buttonStyle(.plain)
                    .help(symbol)
                }
            }
            .padding(10)
        }
        .frame(width: 300, height: 300)
    }
}
