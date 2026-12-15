import Foundation
import SQLite3

/// One-way, read-only import from Quicker (Community Edition for macOS) `userdata.sqlite3`.
/// Only actions whose steps map 1:1 to QuickPad steps are converted; flows built on
/// Quicker-specific expressions/scripts are listed as skipped instead of half-working.
public enum QuickerImporter {
    public struct Plan: Sendable {
        public var pages: [(scope: PageScope, actions: [QuickAction])]
        public var skipped: [(title: String, reason: String)]
        public var unmatchedPages: [String]

        public var actionCount: Int { pages.reduce(0) { $0 + $1.actions.count } }
    }

    public enum ImportError: LocalizedError {
        case notFound(String)
        case unreadable(String)

        public var errorDescription: String? {
            switch self {
            case .notFound(let path): return "没有找到 Quicker 数据：\(path)"
            case .unreadable(let reason): return "无法读取 Quicker 数据：\(reason)"
            }
        }
    }

    public static var defaultDatabaseURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/QuickerCommunityEdition/userdata.sqlite3")
    }

    // MARK: Plan

    public static func makePlan(databaseURL: URL = defaultDatabaseURL, iconsDirectory: URL, apps: [InstalledApp]) throws -> Plan {
        guard FileManager.default.fileExists(atPath: databaseURL.path) else {
            throw ImportError.notFound(databaseURL.path)
        }
        let rows = try readTables(databaseURL)
        return plan(pages: rows.pages, actions: rows.actions, iconsDirectory: iconsDirectory, apps: apps)
    }

    /// Pure conversion, separated from SQLite for testing.
    static func plan(
        pages: [(String, String)],
        actions rawActions: [String: String],
        iconsDirectory: URL?,
        apps: [InstalledApp]
    ) -> Plan {
        var result = Plan(pages: [], skipped: [], unmatchedPages: [])
        var skippedTitles = Set<String>()

        for (pageKey, pageJSON) in pages {
            guard let scope = scope(for: pageKey, apps: apps) else {
                result.unmatchedPages.append(pageKey)
                continue
            }
            let uids = flattenPage(pageJSON)
            var converted: [QuickAction] = []
            for uid in uids {
                guard let json = rawActions[uid],
                      let data = json.data(using: .utf8),
                      let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
                let title = (object["name"] as? String) ?? "未命名"
                switch convert(object, uid: uid, iconsDirectory: iconsDirectory) {
                case .success(let action):
                    converted.append(action)
                case .failure(let reason):
                    if skippedTitles.insert(title).inserted {
                        result.skipped.append((title, reason.message))
                    }
                }
            }
            if !converted.isEmpty {
                result.pages.append((scope, converted))
            }
        }
        return result
    }

    /// Appends converted actions; a page never receives two actions with the same title.
    @MainActor
    public static func apply(_ plan: Plan, to store: ConfigStore) -> Int {
        var added = 0
        let saved = store.update { config in
            for (scope, actions) in plan.pages {
                let index = config.ensurePage(scope)
                let existing = Set(config.pages[index].actions.map { $0.title.lowercased() })
                let fresh = actions.filter { !existing.contains($0.title.lowercased()) }
                config.pages[index].slots += fresh.map(Optional.some)
                added += fresh.count
            }
        }
        return saved ? added : 0
    }

    // MARK: Conversion

    struct SkipReason: Error {
        let message: String
    }

    private static let ignoredSteps: Set<String> = ["sys:comment", "sys:notify"]

    static func convert(_ object: [String: Any], uid: String, iconsDirectory: URL?) -> Result<QuickAction, SkipReason> {
        let title = (object["name"] as? String) ?? "未命名"
        let rawSteps = ((object["steps"] as? [[String: Any]]) ?? []).filter { raw in
            let meta = (raw["stepDetail"] as? [String: Any])?["META"] as? [String: Any]
            return (meta?["disabled"] as? Bool) != true && !ignoredSteps.contains(raw["stepName"] as? String ?? "")
        }
        let icon = importIcon(object["icon"], uid: uid, iconsDirectory: iconsDirectory)

        if let recipe = nativeRecipe(title: title, steps: rawSteps) {
            return .success(QuickAction(title: title, icon: icon, steps: recipe.map { ActionStep($0) }))
        }

        var steps: [ActionStep] = []
        for raw in rawSteps {
            let name = raw["stepName"] as? String ?? ""
            let input = (raw["stepDetail"] as? [String: Any])?["IN"] as? [String: Any] ?? [:]
            guard let step = convertStep(name, input: input) else {
                return .failure(SkipReason(message: "包含暂不支持的步骤 \(name.replacingOccurrences(of: "sys:", with: ""))"))
            }
            steps.append(ActionStep(step))
        }
        guard !steps.isEmpty else {
            return .failure(SkipReason(message: "没有可转换的步骤"))
        }
        return .success(QuickAction(title: title, icon: icon, steps: steps))
    }

    /// Quicker community templates whose whole flow equals one of QuickPad's native capabilities.
    static func nativeRecipe(title: String, steps: [[String: Any]]) -> [StepKind]? {
        let names = steps.compactMap { $0["stepName"] as? String }
        func input(_ stepName: String) -> [String: Any]? {
            let step = steps.first { ($0["stepName"] as? String) == stepName }
            return (step?["stepDetail"] as? [String: Any])?["IN"] as? [String: Any]
        }

        if names.contains("sys:audioControl") {
            return [.audioOutput]
        }
        if names.first == "sys:screenCapture" {
            if title.contains("二维码") || title.lowercased().contains("qr") { return [.scanQRCode] }
            if title.contains("搜索") { return [.screenOCR, .openURL(url: "https://www.bing.com/search?q={result}")] }
            return [.screenOCR]
        }
        if names.contains("sys:getCurrentTime"), names.last == "sys:outputText" {
            return [.pasteText(text: "{datetime}", pressReturn: false)]
        }
        // Ask → (url-encode) → open URL: QuickPad url-encodes {input} itself.
        let askFlow: Set<String> = ["sys:userInput", "sys:stringProcess", "sys:openUrl"]
        if names.first == "sys:userInput", names.last == "sys:openUrl", Set(names).isSubset(of: askFlow),
           let prompt = input("sys:userInput")?["prompt"] as? String,
           var url = input("sys:openUrl")?["url"] as? String {
            if url.hasPrefix("$$") { url.removeFirst(2) }
            let withInput = url.replacingOccurrences(of: #"\{[^}]+\}"#, with: "{input}", options: .regularExpression)
            return [.askInput(prompt: prompt, defaultValue: "{selection}"), .openURL(url: withInput)]
        }
        return nil
    }

    private static func convertStep(_ name: String, input: [String: Any]) -> StepKind? {
        func literal(_ key: String) -> String? {
            guard var value = input[key] as? String else { return nil }
            // "$=" marks a Quicker expression; "$$" a string with Quicker variable interpolation.
            if value.hasPrefix("$=") { return nil }
            if value.hasPrefix("$$") {
                value.removeFirst(2)
                if value.range(of: #"\{[^}]+\}"#, options: .regularExpression) != nil { return nil }
            }
            return value
        }

        switch name {
        case "sys:run":
            guard let path = literal("path"), !path.isEmpty else { return nil }
            return path.hasPrefix("http") ? .openURL(url: path) : .open(path: path)
        case "sys:openUrl":
            guard let url = literal("url"), !url.isEmpty else { return nil }
            return .openURL(url: url)
        case "sys:chromecontrol":
            guard (input["operation"] as? String) == "OpenUrl", let url = literal("url"), !url.isEmpty else { return nil }
            return .openURL(url: url)
        case "sys:keyInput":
            guard let keysJSON = input["keys"] as? String,
                  let data = keysJSON.data(using: .utf8),
                  let parsed = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let keys = parsed["Keys"] as? [Int] else { return nil }
            return hotkey(fromMacKeyCodes: keys).map { .hotkey(spec: $0) }
        case "sys:outputText":
            guard let content = literal("content"), !content.isEmpty else { return nil }
            let pressReturn = (input["appendReturn"] as? Bool) ?? ((input["appendReturn"] as? String) == "true")
            return .pasteText(text: content, pressReturn: pressReturn)
        case "sys:delay":
            let ms = (input["delayMs"] as? Int) ?? Int(input["delayMs"] as? String ?? "") ?? 300
            return .delay(milliseconds: ms)
        default:
            return nil
        }
    }

    /// Quicker for Mac stores macOS virtual key codes, modifiers first.
    static func hotkey(fromMacKeyCodes codes: [Int]) -> HotkeySpec? {
        let modifierMap: [Int: ModifierKey] = [
            55: .command, 54: .command, 56: .shift, 60: .shift,
            58: .option, 61: .option, 59: .control, 62: .control
        ]
        var modifiers: [ModifierKey] = []
        var key: UInt16?
        for code in codes {
            if let modifier = modifierMap[code] {
                modifiers.append(modifier)
            } else {
                key = UInt16(code)
            }
        }
        guard let key else { return nil }
        return HotkeySpec(keyCode: key, modifiers: modifiers)
    }

    private static func importIcon(_ raw: Any?, uid: String, iconsDirectory: URL?) -> ActionIcon {
        guard let iconsDirectory,
              let dict = raw as? [String: Any],
              (dict["type"] as? String) == "local",
              let base64 = dict["value"] as? String,
              let data = Data(base64Encoded: base64) else {
            return .auto
        }
        let url = iconsDirectory.appendingPathComponent("quicker-\(uid).png")
        do {
            try FileManager.default.createDirectory(at: iconsDirectory, withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
            return .image(path: url.path)
        } catch {
            return .auto
        }
    }

    // MARK: Pages

    static func scope(for key: String, apps: [InstalledApp]) -> PageScope? {
        switch key {
        case "_global": return .global
        case "common": return .common
        default:
            func norm(_ text: String) -> String { text.lowercased().replacingOccurrences(of: " ", with: "") }
            let wanted = norm(key)
            let match = apps.first { app in
                ([app.name, app.bundleID ?? ""] + AppCatalog.localizedNames(forAppAt: app.path)).contains { norm($0) == wanted }
            }
            guard let match, let bundleID = match.bundleID else { return nil }
            return .app(bundleID: bundleID, name: key)
        }
    }

    /// Pages are stored as [page][row][column] of action uids; "" marks an empty slot.
    static func flattenPage(_ json: String) -> [String] {
        guard let data = json.data(using: .utf8),
              let pages = try? JSONSerialization.jsonObject(with: data) as? [[[String]]] else {
            return []
        }
        return pages.flatMap { $0.flatMap { $0 } }.filter { !$0.isEmpty }
    }

    // MARK: SQLite

    private static func readTables(_ url: URL) throws -> (pages: [(String, String)], actions: [String: String]) {
        var db: OpaquePointer?
        let uri = "file:\(url.path)?mode=ro"
        guard sqlite3_open_v2(uri, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK, let db else {
            throw ImportError.unreadable("数据库打开失败")
        }
        defer { sqlite3_close(db) }

        func query(_ sql: String) throws -> [(String, String)] {
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
                throw ImportError.unreadable(String(cString: sqlite3_errmsg(db)))
            }
            defer { sqlite3_finalize(statement) }
            var rows: [(String, String)] = []
            while sqlite3_step(statement) == SQLITE_ROW {
                guard let a = sqlite3_column_text(statement, 0), let b = sqlite3_column_text(statement, 1) else { continue }
                rows.append((String(cString: a), String(cString: b)))
            }
            return rows
        }

        let pages = try query("SELECT program_bundle_id, data FROM pages")
        let actions = Dictionary(try query("SELECT action_uid, data FROM actions"), uniquingKeysWith: { first, _ in first })
        return (pages, actions)
    }
}
