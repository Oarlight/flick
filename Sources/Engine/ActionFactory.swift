import AppKit
import UniformTypeIdentifiers

/// Builds actions from things dropped onto a grid, and applies drops to the config.
@MainActor
enum ActionFactory {
    static func action(forFile url: URL) -> QuickAction {
        let name = url.pathExtension == "app"
            ? AppCatalog.displayName(forAppAt: url.path)
            : url.deletingPathExtension().lastPathComponent
        return QuickAction(title: name, .open(path: url.path))
    }

    static func action(forWebURL url: URL) -> QuickAction {
        QuickAction(title: url.host() ?? url.absoluteString, .openURL(url: url.absoluteString))
    }

    /// Internal drags carry an action UUID string; external drags carry file or web URLs.
    private enum DropItem: Sendable {
        case file(URL)
        case web(URL)
        case move(UUID)
    }

    /// Loads every provider first, then applies them in one update so multi-file drops keep their order.
    static func handleDrop(_ providers: [NSItemProvider], scope: PageScope, index: Int, store: ConfigStore) {
        let loads = providers.map(load)
        Task { @MainActor in
            var items: [DropItem] = []
            for load in loads {
                if let item = await load() { items.append(item) }
            }
            guard !items.isEmpty else { return }
            store.update { config in
                var position = index
                for item in items {
                    switch item {
                    case .file(let url):
                        config.upsert(action(forFile: url), into: scope, at: position)
                    case .web(let url):
                        config.upsert(action(forWebURL: url), into: scope, at: position)
                    case .move(let id):
                        config.move(actionID: id, to: scope, at: position)
                    }
                    position += 1
                }
            }
        }
    }

    private static func load(_ provider: NSItemProvider) -> @Sendable () async -> DropItem? {
        nonisolated(unsafe) let provider = provider
        return {
            await withCheckedContinuation { continuation in
                if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                    _ = provider.loadObject(ofClass: URL.self) { url, _ in
                        continuation.resume(returning: url.map(DropItem.file))
                    }
                } else if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
                    _ = provider.loadObject(ofClass: URL.self) { url, _ in
                        continuation.resume(returning: url.map(DropItem.web))
                    }
                } else if provider.canLoadObject(ofClass: NSString.self) {
                    _ = provider.loadObject(ofClass: NSString.self) { object, _ in
                        guard let text = object as? String else { return continuation.resume(returning: nil) }
                        if let id = UUID(uuidString: text) {
                            continuation.resume(returning: .move(id))
                        } else if let url = URL(string: text), url.scheme?.hasPrefix("http") == true {
                            continuation.resume(returning: .web(url))
                        } else {
                            continuation.resume(returning: nil)
                        }
                    }
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
    }
}
