import AppKit
import CoreGraphics
import OSLog

/// Single global CGEventTap for every input QuickPad reacts to:
/// mouse trigger button, global hotkeys, double-tapped modifiers, and keyboard while the panel is open.
/// All handlers run synchronously on the main run loop and must stay cheap — they decide whether to swallow.
@MainActor
public final class InputMonitor {
    public struct KeyPress {
        public let keyCode: UInt16
        public let modifiers: [ModifierKey]
        public let characters: String
        public let isRepeat: Bool
    }

    // Configuration
    public var mouseButton: Int?
    public var interceptMouse = true
    public var doubleTapModifier: DoubleTapModifier = .off
    public var hotkeys: [HotkeySpec: () -> Void] = [:]
    /// Hotkeys pause while any recorder field is capturing a new shortcut (counted: several may overlap).
    private var suspendCount = 0
    public var hotkeysSuspended: Bool { suspendCount > 0 }

    public func suspendHotkeys(_ suspend: Bool) {
        modifierDownClean = false
        lastSoloTapAt = 0
        suspendCount = max(0, suspendCount + (suspend ? 1 : -1))
    }

    // Callbacks
    public var onMouseTrigger: ((CGPoint) -> Void)?
    public var onDoubleTap: (() -> Void)?
    var onOptionChanged: ((Bool) -> Void)?
    /// When set (panel visible), receives every keyDown first; return true to swallow it.
    public var keyInterceptor: ((KeyPress) -> Bool)?

    @Published public private(set) var isRunning = false

    private let logger = Logger(subsystem: "com.nidhogg.quickpad", category: "InputMonitor")
    private nonisolated(unsafe) var eventTap: CFMachPort?
    private nonisolated(unsafe) var runLoopSource: CFRunLoopSource?
    private var swallowedMouseButton: Int64?
    private var mouseCapture: ((Int) -> Void)?

    // Double-tap state: modifier pressed and released alone, twice within the window.
    private var lastSoloTapAt: TimeInterval = 0
    private var modifierDownClean = false
    private static let doubleTapWindow: TimeInterval = 0.32

    public init() {}

    deinit {
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
    }

    @discardableResult
    public func start() -> Bool {
        if let tap = eventTap {
            if CFMachPortIsValid(tap), CGEvent.tapIsEnabled(tap: tap) { return true }
            stop()
        }
        // Left/right clicks are observed only to break a double-tap sequence (⌘-click ⌘-click ≠ double ⌘).
        let types: [CGEventType] = [.otherMouseDown, .otherMouseUp, .keyDown, .flagsChanged, .leftMouseDown, .rightMouseDown]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        let userInfo = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: InputMonitor.callback,
            userInfo: userInfo
        ) else {
            logger.error("CGEvent.tapCreate failed")
            return false
        }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        eventTap = tap
        runLoopSource = source
        guard CGEvent.tapIsEnabled(tap: tap) else { stop(); return false }
        isRunning = true
        logger.info("InputMonitor started")
        return true
    }

    public func stop() {
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            runLoopSource = nil
        }
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
            eventTap = nil
        }
        swallowedMouseButton = nil
        modifierDownClean = false
        lastSoloTapAt = 0
        isRunning = false
    }

    /// Next non-left/right mouse button press is reported instead of triggering (Settings → 捕获).
    public func captureNextMouseButton(_ completion: @escaping (Int) -> Void) {
        mouseCapture = completion
    }

    public func cancelMouseCapture() {
        mouseCapture = nil
    }

    // MARK: - Event handling

    func handle(type: CGEventType, event: CGEvent) -> Bool {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap = eventTap {
                CGEvent.tapEnable(tap: tap, enable: true)
                if !CGEvent.tapIsEnabled(tap: tap) { stop() }
                else { logger.warning("Event tap re-enabled after system disable (\(type.rawValue))") }
            }
            return false
        case .otherMouseDown:
            lastSoloTapAt = 0
            modifierDownClean = false
            return handleMouseDown(button: event.getIntegerValueField(.mouseEventButtonNumber))
        case .otherMouseUp:
            let button = event.getIntegerValueField(.mouseEventButtonNumber)
            if swallowedMouseButton == button {
                swallowedMouseButton = nil
                return true
            }
            return false
        case .leftMouseDown, .rightMouseDown:
            modifierDownClean = false
            lastSoloTapAt = 0
            return false
        case .keyDown:
            modifierDownClean = false
            lastSoloTapAt = 0
            return handleKeyDown(event)
        case .flagsChanged:
            onOptionChanged?(event.flags.contains(.maskAlternate))
            handleFlagsChanged(event)
            return false
        default:
            return false
        }
    }

    private func handleMouseDown(button: Int64) -> Bool {
        if let capture = mouseCapture {
            mouseCapture = nil
            swallowedMouseButton = button
            DispatchQueue.main.async { capture(Int(button)) }
            return true
        }
        guard let mouseButton, Int(button) == mouseButton else { return false }
        let location = NSEvent.mouseLocation
        DispatchQueue.main.async { [weak self] in self?.onMouseTrigger?(location) }
        if interceptMouse {
            swallowedMouseButton = button
            return true
        }
        return false
    }

    private func handleKeyDown(_ event: CGEvent) -> Bool {
        if event.getIntegerValueField(.eventSourceUserData) == KeyboardBridge.syntheticEventTag { return false }
        let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
        let modifiers = ModifierKey.from(cgFlags: event.flags)
        let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0

        if let interceptor = keyInterceptor {
            let press = KeyPress(
                keyCode: keyCode,
                modifiers: modifiers,
                characters: NSEvent(cgEvent: event)?.charactersIgnoringModifiers ?? "",
                isRepeat: isRepeat
            )
            if interceptor(press) { return true }
        }

        guard !hotkeysSuspended, !modifiers.isEmpty,
              let handler = hotkeys[HotkeySpec(keyCode: keyCode, modifiers: modifiers)] else {
            return false
        }
        if !isRepeat {
            DispatchQueue.main.async { handler() }
        }
        return true
    }

    private func handleFlagsChanged(_ event: CGEvent) {
        guard !hotkeysSuspended, doubleTapModifier != .off else { return }
        let target: CGEventFlags
        switch doubleTapModifier {
        case .command: target = .maskCommand
        case .option: target = .maskAlternate
        case .control: target = .maskControl
        case .off: return
        }
        let relevant: CGEventFlags = [.maskCommand, .maskAlternate, .maskControl, .maskShift]
        let active = event.flags.intersection(relevant)
        if active == target {
            // Target modifier went down alone.
            modifierDownClean = true
        } else if active.isEmpty, modifierDownClean {
            // Released without any other key in between → one clean tap.
            modifierDownClean = false
            let now = ProcessInfo.processInfo.systemUptime
            if now - lastSoloTapAt <= Self.doubleTapWindow {
                lastSoloTapAt = 0
                DispatchQueue.main.async { [weak self] in self?.onDoubleTap?() }
            } else {
                lastSoloTapAt = now
            }
        } else {
            modifierDownClean = false
        }
    }

    private static let callback: CGEventTapCallBack = { _, type, event, userInfo in
        guard let userInfo else { return Unmanaged.passUnretained(event) }
        let monitor = Unmanaged<InputMonitor>.fromOpaque(userInfo).takeUnretainedValue()
        // The tap's run loop source lives on the main run loop, i.e. the MainActor executor.
        nonisolated(unsafe) let event = event
        let swallow = MainActor.assumeIsolated { monitor.handle(type: type, event: event) }
        return swallow ? nil : Unmanaged.passUnretained(event)
    }
}
