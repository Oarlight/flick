import AppKit
import ApplicationServices
import Foundation

@MainActor
public final class AccessibilityManager: ObservableObject {
    @Published public private(set) var isTrusted: Bool

    public var onTrustChanged: ((Bool) -> Void)?

    private nonisolated(unsafe) var pollTimer: Timer?

    public init() {
        self.isTrusted = AXIsProcessTrusted()
    }

    deinit {
        pollTimer?.invalidate()
    }

    @discardableResult
    public func refreshStatus() -> Bool {
        let nowTrusted = AXIsProcessTrusted()
        if nowTrusted != isTrusted {
            isTrusted = nowTrusted
            onTrustChanged?(nowTrusted)
        }
        if nowTrusted { stopPolling() } else { startPollingUntilTrusted() }
        return nowTrusted
    }

    public func openSystemSettings() {
        // Register Flick with macOS only in response to an explicit user action.
        if !isTrusted {
            _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        }
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
        if !isTrusted {
            startPollingUntilTrusted()
        }
    }

    /// Polls every 2s only while untrusted; timer is invalidated immediately after permission is granted.
    public func startPollingUntilTrusted() {
        guard !isTrusted, pollTimer == nil else { return }
        pollTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                _ = self?.refreshStatus()
            }
        }
    }

    public func stopPolling() {
        pollTimer?.invalidate()
        pollTimer = nil
    }
}
