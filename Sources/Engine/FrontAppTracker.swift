import AppKit
import Combine

/// Remembers the last app the user worked in (never QuickPad itself), so actions and focus
/// hand-back target it even when QuickPad got activated by the menu bar, a window or a URL.
@MainActor
final class FrontAppTracker: ObservableObject {
    static let shared = FrontAppTracker()

    @Published private(set) var lastExternalApp: NSRunningApplication?
    private var cancellable: AnyCancellable?

    private init() {
        let own = Bundle.main.bundleIdentifier
        if let front = NSWorkspace.shared.frontmostApplication, front.bundleIdentifier != own {
            lastExternalApp = front
        }
        cancellable = NSWorkspace.shared.notificationCenter
            .publisher(for: NSWorkspace.didActivateApplicationNotification)
            .compactMap { $0.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication }
            .filter { $0.bundleIdentifier != own }
            .sink { [weak self] app in self?.lastExternalApp = app }
    }

    /// Frontmost app, or the last external one while QuickPad is frontmost.
    var targetApp: NSRunningApplication? {
        let front = NSWorkspace.shared.frontmostApplication
        return front?.bundleIdentifier == Bundle.main.bundleIdentifier ? lastExternalApp : front
    }

    /// Give keyboard focus back to the user's app (instead of NSApp.hide, which would also hide a pinned panel).
    func returnFocus() {
        lastExternalApp?.activate()
    }
}
