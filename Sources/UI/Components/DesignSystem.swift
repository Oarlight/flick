import AppKit
import SwiftUI

/// Shared visual language for panel, settings and editor so every surface looks like one product.
enum Theme {
    enum Panel {
        static let tile: CGFloat = 55
        static let tileHeight: CGFloat = 68
        static let icon: CGFloat = 42
        static let spacing: CGFloat = 0
        static let padding: CGFloat = 11
        static let headerHeight: CGFloat = 43
        static let sectionLabelHeight: CGFloat = 24
        static let sectionGap: CGFloat = 6
        static let cornerRadius: CGFloat = 21
        static let tileRadius: CGFloat = 9
        static let appIconSize: CGFloat = 44
        static let badgeSize: CGFloat = 36
        static let searchRow: CGFloat = 52
        static let searchFooter: CGFloat = 38
        static let emptySearch: CGFloat = 116
        static let visibleResults = 6
    }

    static let jade = Color(red: 0, green: 0.61, blue: 0.51)
    static let accent = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.29, green: 0.84, blue: 0.74, alpha: 1)
            : NSColor(srgbRed: 0, green: 0.52, blue: 0.43, alpha: 1)
    })
    static let hairline = Color.primary.opacity(0.10)
    static let secondary = Color.primary.opacity(0.64)
    static let surface = Color(nsColor: .controlBackgroundColor)

    static func canvas(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(white: 0.15) : Color(white: 0.993)
    }
}

extension BadgeColor {
    var gradient: [Color] {
        switch self {
        case .blue: return [Color(red: 0.30, green: 0.66, blue: 1.00), Color(red: 0.04, green: 0.42, blue: 0.96)]
        case .indigo: return [Color(red: 0.47, green: 0.50, blue: 1.00), Color(red: 0.29, green: 0.27, blue: 0.88)]
        case .purple: return [Color(red: 0.76, green: 0.48, blue: 1.00), Color(red: 0.52, green: 0.26, blue: 0.90)]
        case .pink: return [Color(red: 1.00, green: 0.45, blue: 0.66), Color(red: 0.90, green: 0.20, blue: 0.47)]
        case .red: return [Color(red: 1.00, green: 0.42, blue: 0.38), Color(red: 0.90, green: 0.18, blue: 0.18)]
        case .orange: return [Color(red: 1.00, green: 0.68, blue: 0.26), Color(red: 0.96, green: 0.45, blue: 0.08)]
        case .yellow: return [Color(red: 1.00, green: 0.84, blue: 0.30), Color(red: 0.96, green: 0.66, blue: 0.04)]
        case .green: return [Color(red: 0.33, green: 0.86, blue: 0.50), Color(red: 0.12, green: 0.64, blue: 0.33)]
        case .teal: return [Color(red: 0.26, green: 0.84, blue: 0.82), Color(red: 0.04, green: 0.60, blue: 0.66)]
        case .graphite: return [Color(red: 0.56, green: 0.59, blue: 0.64), Color(red: 0.33, green: 0.36, blue: 0.41)]
        }
    }

    var solid: Color { gradient[1] }
}

struct VisualEffectBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .popover
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
    }
}

/// Tinted symbols keep the same optical footprint as application icons.
struct SquircleBadge: View {
    let symbol: String
    let color: BadgeColor
    var size: CGFloat = Theme.Panel.badgeSize
    var vivid = false
    @Environment(\.colorScheme) private var scheme

    // Keep the stored teal choice while separating recognition and search in the launcher.
    private var panelGradient: [Color] {
        switch (color, symbol) {
        case (.teal, "text.viewfinder"):
            return [Color(red: 0.22, green: 0.86, blue: 0.79), Color(red: 0, green: 0.60, blue: 0.54)]
        case (.teal, "magnifyingglass"):
            return [Color(red: 0.27, green: 0.80, blue: 0.86), Color(red: 0, green: 0.49, blue: 0.65)]
        default:
            return color.gradient
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
        ZStack {
            if vivid {
                shape.fill(LinearGradient(colors: panelGradient, startPoint: .topLeading, endPoint: .bottomTrailing))
                shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.38), .black.opacity(0.06)],
                                                  startPoint: .top, endPoint: .bottom), lineWidth: 0.5)
            } else {
                shape.fill(color.solid.opacity(0.12))
            }
            Image(systemName: symbol)
                .font(.system(size: size * 0.5, weight: .medium))
                .foregroundStyle(vivid ? .white : (scheme == .dark ? color.gradient[0] : color.solid))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Resolves an action's icon: explicit symbol / image, or derived from its first step.
struct ActionIconView: View {
    let action: QuickAction
    var scale: CGFloat = 1
    var panelIcon = false

    var body: some View {
        switch action.icon {
        case .symbol(let name, let color):
            SquircleBadge(symbol: name, color: color, size: Theme.Panel.badgeSize * scale, vivid: panelIcon)
                .frame(width: Theme.Panel.appIconSize * scale, height: Theme.Panel.appIconSize * scale)
        case .image(let path):
            if let image = AppIconCache.shared.customIcon(at: path) {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: Theme.Panel.badgeSize * scale, height: Theme.Panel.badgeSize * scale)
                    .clipShape(RoundedRectangle(cornerRadius: 8 * scale, style: .continuous))
                    .frame(width: Theme.Panel.appIconSize * scale, height: Theme.Panel.appIconSize * scale)
            } else {
                derived
            }
        case .auto:
            derived
        }
    }

    @ViewBuilder
    private var derived: some View {
        if case .open(let path)? = action.primaryStep, !path.isEmpty {
            // Keep the transparent margins of system icons outside the visible panel artwork.
            Image(nsImage: AppIconCache.shared.icon(forAppPath: path))
                .resizable()
                .interpolation(.high)
                .frame(width: Theme.Panel.appIconSize * scale, height: Theme.Panel.appIconSize * scale)
                .frame(width: panelIcon ? Theme.Panel.icon : nil, height: panelIcon ? Theme.Panel.icon : nil)
                .clipShape(RoundedRectangle(cornerRadius: panelIcon ? 10 : 0, style: .continuous))
        } else {
            let type = action.primaryStep?.type
            SquircleBadge(symbol: type?.symbol ?? "bolt.fill", color: type?.color ?? .blue, size: Theme.Panel.badgeSize * scale, vivid: panelIcon)
                .frame(width: Theme.Panel.appIconSize * scale, height: Theme.Panel.appIconSize * scale)
        }
    }
}

extension QuickAction {
    /// Describe what runs without displaying the user's script, URL or pasted text in a list.
    var displayDetail: String {
        guard let first = primaryStep else { return "没有步骤" }
        if steps.count > 1 {
            return steps.prefix(2).map(\.kind.type.title).joined(separator: " → ")
                + (steps.count > 2 ? " 等 \(steps.count) 步" : "")
        }
        switch first {
        case .open(let path): return path.lowercased().hasSuffix(".app") ? "打开应用" : "打开文件或文件夹"
        case .hotkey(let spec): return "发送 \(spec.displayText)"
        default: return first.type.title
        }
    }
}

/// A position on the keyboard, distinct from a recorded global shortcut.
struct PositionKey: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .medium, design: .rounded))
            .foregroundStyle(Theme.secondary)
            .padding(.horizontal, text.count > 1 ? 6 : 0)
            .frame(minWidth: 16, minHeight: 16)
            .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.hairline, lineWidth: 0.5))
            .fixedSize()
    }
}

/// ⌘ ⇧ A rendered as individual key caps.
struct KeyCapsView: View {
    let caps: [String]
    var compact = false

    var body: some View {
        HStack(spacing: compact ? 2 : 4) {
            ForEach(Array(caps.enumerated()), id: \.offset) { _, cap in
                Text(cap)
                    .font(.system(size: compact ? 10 : 12, weight: .semibold, design: .rounded))
                    .frame(minWidth: compact ? 15 : 22, minHeight: compact ? 15 : 22)
                    .padding(.horizontal, cap.count > 1 ? (compact ? 3 : 5) : 0)
                    .background(
                        RoundedRectangle(cornerRadius: compact ? 4 : 5, style: .continuous)
                            .fill(Color(nsColor: .controlBackgroundColor))
                            .shadow(color: .black.opacity(0.18), radius: 0, y: compact ? 0.5 : 1)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: compact ? 4 : 5, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5)
                    )
            }
        }
    }
}

/// Section caption used in settings/editor ("步骤", "外观"…).
struct SectionCaption: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Theme.secondary)
            .textCase(nil)
    }
}
