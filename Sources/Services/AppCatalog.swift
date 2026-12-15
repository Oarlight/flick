import AppKit

public struct InstalledApp: Identifiable, Hashable, Sendable {
    public let path: String
    public let name: String
    public let bundleID: String?
    public var id: String { path }
}

/// Installed-app index for the app picker and Quicker import. Built on demand, never cached globally.
public enum AppCatalog {
    private static let roots: [String] = [
        "/Applications",
        "/Applications/Utilities",
        "/System/Applications",
        "/System/Applications/Utilities",
        NSHomeDirectory() + "/Applications"
    ]
    private static let extras = ["/System/Library/CoreServices/Finder.app"]

    public static func scan() async -> [InstalledApp] {
        await Task.detached(priority: .userInitiated) { scanSync() }.value
    }

    public static func scanSync() -> [InstalledApp] {
        let fm = FileManager.default
        var paths = Set(extras)
        for root in roots {
            guard let items = try? fm.contentsOfDirectory(atPath: root) else { continue }
            for item in items where item.hasSuffix(".app") {
                paths.insert((root as NSString).appendingPathComponent(item))
            }
        }
        return paths.compactMap { path -> InstalledApp? in
            let bundle = Bundle(path: path)
            let name = (fm.displayName(atPath: path) as NSString).deletingPathExtension
            guard !name.isEmpty else { return nil }
            return InstalledApp(path: path, name: name, bundleID: bundle?.bundleIdentifier)
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Chinese names an app ships in its bundle (e.g. Finder → 访达), independent of this process's language.
    public static func localizedNames(forAppAt path: String) -> [String] {
        let resources = URL(fileURLWithPath: path).appendingPathComponent("Contents/Resources")
        let locales = ["zh-Hans", "zh_CN", "zh-Hant", "zh_TW", "zh_HK", "zh-HK"]
        let keys = ["CFBundleDisplayName", "CFBundleName"]
        var names: [String] = []

        // Modern system apps: one InfoPlist.loctable plist keyed by locale.
        if let table = NSDictionary(contentsOf: resources.appendingPathComponent("InfoPlist.loctable")) as? [String: [String: Any]] {
            for locale in locales {
                for key in keys { if let name = table[locale]?[key] as? String { names.append(name) } }
            }
        }
        // Classic bundles: <locale>.lproj/InfoPlist.strings.
        for locale in locales {
            let url = resources.appendingPathComponent("\(locale).lproj/InfoPlist.strings")
            if let strings = NSDictionary(contentsOf: url) as? [String: Any] {
                for key in keys { if let name = strings[key] as? String { names.append(name) } }
            }
        }
        if let info = Bundle(path: path)?.infoDictionary {
            for key in keys { if let name = info[key] as? String { names.append(name) } }
        }
        return names
    }

    public static func displayName(forAppAt path: String) -> String {
        (FileManager.default.displayName(atPath: path) as NSString).deletingPathExtension
    }
}
