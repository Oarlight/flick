import AppKit
import Foundation

/// Small bounded cache for crisp Retina icons to avoid repeated disk reads and memory growth.
@MainActor
public final class AppIconCache {
    public static let shared = AppIconCache()

    private var cache: [String: NSImage] = [:]
    private let maxEntries = 64

    private init() {}

    public func icon(forAppPath path: String) -> NSImage {
        let expanded = (path as NSString).expandingTildeInPath
        let key = "app:\(expanded)"
        if let cached = cache[key] {
            return cached
        }
        evictIfNeeded()

        let rawIcon = NSWorkspace.shared.icon(forFile: expanded)
        let image = renderCrispIcon(from: rawIcon, pointSize: 44)
        cache[key] = image
        return image
    }

    public func icon(forBundleID bundleID: String) -> NSImage? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        return icon(forAppPath: url.path)
    }

    public func customIcon(at path: String) -> NSImage? {
        let expanded = (path as NSString).expandingTildeInPath
        let key = "img:\(expanded)"
        if let cached = cache[key] {
            return cached
        }
        guard let raw = NSImage(contentsOfFile: expanded) else { return nil }
        evictIfNeeded()
        let image = renderCrispIcon(from: raw, pointSize: 44)
        cache[key] = image
        return image
    }

    /// Drops icons no longer referenced by the config (bundle-ID lookups resolve to app paths too).
    public func prune(keepingPaths paths: Set<String>) {
        let normalized = Set(paths.map { ($0 as NSString).expandingTildeInPath })
        cache = cache.filter { key, _ in normalized.contains(String(key.dropFirst(4))) }
    }

    /// Forget a custom image (e.g. after the user replaced the file).
    public func invalidate(path: String) {
        let expanded = (path as NSString).expandingTildeInPath
        cache.removeValue(forKey: "img:\(expanded)")
        cache.removeValue(forKey: "app:\(expanded)")
    }

    private func evictIfNeeded() {
        if cache.count >= maxEntries {
            cache.removeAll(keepingCapacity: false)
        }
    }

    /// Renders a sharp 2x Retina-ready representation at fixed point size without retaining multi-MB ICNS layers.
    private func renderCrispIcon(from source: NSImage, pointSize: CGFloat) -> NSImage {
        let pixelSize = Int(pointSize * 2)
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixelSize,
            pixelsHigh: pixelSize,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return source
        }
        rep.size = NSSize(width: pointSize, height: pointSize)

        NSGraphicsContext.saveGraphicsState()
        if let ctx = NSGraphicsContext(bitmapImageRep: rep) {
            NSGraphicsContext.current = ctx
            ctx.imageInterpolation = .high
            source.draw(
                in: NSRect(x: 0, y: 0, width: pointSize, height: pointSize),
                from: .zero,
                operation: .sourceOver,
                fraction: 1.0
            )
        }
        NSGraphicsContext.restoreGraphicsState()

        let result = NSImage(size: NSSize(width: pointSize, height: pointSize))
        result.addRepresentation(rep)
        return result
    }
}
