import Foundation
import OSLog

@MainActor
public final class ConfigStore: ObservableObject {
    @Published public private(set) var config: AppConfig
    @Published public private(set) var lastError: String?

    public let configURL: URL

    private let logger = Logger(subsystem: "com.nidhogg.quickpad", category: "ConfigStore")
    private let fileManager: FileManager
    private var directoryDescriptor: Int32 = -1
    private var directorySource: DispatchSourceFileSystemObject?
    private var reloadWorkItem: DispatchWorkItem?

    public static var defaultConfigURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base
            .appendingPathComponent("QuickPad", isDirectory: true)
            .appendingPathComponent("config.json", isDirectory: false)
    }

    public init(configURL: URL = ConfigStore.defaultConfigURL, fileManager: FileManager = .default, watchFile: Bool = true) {
        self.configURL = configURL
        self.fileManager = fileManager
        self.config = AppConfig.defaultConfig()
        loadOrCreate()
        if watchFile {
            startWatchingDirectory()
        }
    }

    deinit {
        directorySource?.cancel()
        directorySource = nil
    }

    public func loadOrCreate() {
        let dirURL = configURL.deletingLastPathComponent()
        do {
            try fileManager.createDirectory(at: dirURL, withIntermediateDirectories: true)
        } catch {
            logger.error("Failed to create config directory: \(error.localizedDescription, privacy: .public)")
            lastError = "无法创建配置目录: \(error.localizedDescription)"
            return
        }

        if !fileManager.fileExists(atPath: configURL.path) {
            let defaults = AppConfig.defaultConfig()
            self.config = defaults
            save(defaults)
            return
        }

        reloadFromDisk()
    }

    public func reloadFromDisk() {
        do {
            let data = try Data(contentsOf: configURL)
            var decoded: AppConfig
            if let upgraded = LegacyConfig.upgrade(from: data) {
                logger.info("Upgraded legacy config.json to schema \(AppConfig.currentSchema)")
                decoded = upgraded
                guard save(upgraded) else { return }
            } else {
                decoded = try JSONDecoder().decode(AppConfig.self, from: data)
            }
            decoded.normalizePages()
            if decoded != config {
                config = decoded
            }
            lastError = nil
        } catch {
            logger.error("Failed to load config.json: \(error.localizedDescription, privacy: .public)")
            lastError = "配置文件解析失败：\(error.localizedDescription)"
        }
    }

    @discardableResult
    public func update(_ transform: (inout AppConfig) -> Void) -> Bool {
        var next = config
        transform(&next)
        next.normalizePages()
        next.panel = PanelConfig(
            columns: next.panel.columns,
            globalRows: next.panel.globalRows,
            contextRows: next.panel.contextRows,
            appearance: next.panel.appearance,
            showKeyTips: next.panel.showKeyTips
        )
        guard next != config else { return true }
        guard save(next) else { return false }
        config = next
        return true
    }

    /// Directory for user-picked / imported icon images.
    public var iconsDirectory: URL {
        configURL.deletingLastPathComponent().appendingPathComponent("icons", isDirectory: true)
    }

    @discardableResult
    public func save(_ newConfig: AppConfig) -> Bool {
        let dirURL = configURL.deletingLastPathComponent()
        do {
            try fileManager.createDirectory(at: dirURL, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            let data = try encoder.encode(newConfig)
            try data.write(to: configURL, options: .atomic)
            lastError = nil
            return true
        } catch {
            logger.error("Failed to save config.json: \(error.localizedDescription, privacy: .public)")
            lastError = "保存配置失败: \(error.localizedDescription)"
            return false
        }
    }

    /// Watches the parent directory so atomic writes by external editors still trigger reload.
    private func startWatchingDirectory() {
        let dirPath = configURL.deletingLastPathComponent().path
        let fd = open(dirPath, O_EVTONLY)
        guard fd >= 0 else {
            logger.warning("Unable to watch config directory: \(dirPath, privacy: .public)")
            return
        }
        directoryDescriptor = fd

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .rename, .delete, .extend],
            queue: .main
        )
        source.setEventHandler { [weak self] in
            self?.scheduleDebouncedReload()
        }
        source.setCancelHandler { [fd] in
            close(fd)
        }
        source.resume()
        directorySource = source
    }

    private func scheduleDebouncedReload() {
        reloadWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.reloadFromDisk()
        }
        reloadWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: item)
    }
}
