import AppKit
import Carbon.HIToolbox
import Foundation

public enum ModifierKey: String, Codable, CaseIterable, Hashable, Sendable {
    case control
    case option
    case shift
    case command

    public var symbol: String {
        switch self {
        case .control: return "⌃"
        case .option: return "⌥"
        case .shift: return "⇧"
        case .command: return "⌘"
        }
    }

    public var cgFlag: CGEventFlags {
        switch self {
        case .control: return .maskControl
        case .option: return .maskAlternate
        case .shift: return .maskShift
        case .command: return .maskCommand
        }
    }

    public static let canonicalOrder: [ModifierKey] = [.control, .option, .shift, .command]

    public static func from(cgFlags: CGEventFlags) -> [ModifierKey] {
        canonicalOrder.filter { cgFlags.contains($0.cgFlag) }
    }

    public static func from(nsFlags: NSEvent.ModifierFlags) -> [ModifierKey] {
        var result: [ModifierKey] = []
        if nsFlags.contains(.control) { result.append(.control) }
        if nsFlags.contains(.option) { result.append(.option) }
        if nsFlags.contains(.shift) { result.append(.shift) }
        if nsFlags.contains(.command) { result.append(.command) }
        return result
    }

    public static func cgEventFlags(for modifiers: [ModifierKey]) -> CGEventFlags {
        modifiers.reduce(CGEventFlags()) { partial, modifier in
            partial.union(modifier.cgFlag)
        }
    }
}

public enum KeyCodeMap {
    /// Virtual key codes for macOS ANSI keyboard layout plus common control/function keys.
    private static let codeToName: [UInt16: String] = [
        UInt16(kVK_ANSI_A): "A",
        UInt16(kVK_ANSI_B): "B",
        UInt16(kVK_ANSI_C): "C",
        UInt16(kVK_ANSI_D): "D",
        UInt16(kVK_ANSI_E): "E",
        UInt16(kVK_ANSI_F): "F",
        UInt16(kVK_ANSI_G): "G",
        UInt16(kVK_ANSI_H): "H",
        UInt16(kVK_ANSI_I): "I",
        UInt16(kVK_ANSI_J): "J",
        UInt16(kVK_ANSI_K): "K",
        UInt16(kVK_ANSI_L): "L",
        UInt16(kVK_ANSI_M): "M",
        UInt16(kVK_ANSI_N): "N",
        UInt16(kVK_ANSI_O): "O",
        UInt16(kVK_ANSI_P): "P",
        UInt16(kVK_ANSI_Q): "Q",
        UInt16(kVK_ANSI_R): "R",
        UInt16(kVK_ANSI_S): "S",
        UInt16(kVK_ANSI_T): "T",
        UInt16(kVK_ANSI_U): "U",
        UInt16(kVK_ANSI_V): "V",
        UInt16(kVK_ANSI_W): "W",
        UInt16(kVK_ANSI_X): "X",
        UInt16(kVK_ANSI_Y): "Y",
        UInt16(kVK_ANSI_Z): "Z",
        UInt16(kVK_ANSI_0): "0",
        UInt16(kVK_ANSI_1): "1",
        UInt16(kVK_ANSI_2): "2",
        UInt16(kVK_ANSI_3): "3",
        UInt16(kVK_ANSI_4): "4",
        UInt16(kVK_ANSI_5): "5",
        UInt16(kVK_ANSI_6): "6",
        UInt16(kVK_ANSI_7): "7",
        UInt16(kVK_ANSI_8): "8",
        UInt16(kVK_ANSI_9): "9",
        UInt16(kVK_ANSI_Minus): "-",
        UInt16(kVK_ANSI_Equal): "=",
        UInt16(kVK_ANSI_LeftBracket): "[",
        UInt16(kVK_ANSI_RightBracket): "]",
        UInt16(kVK_ANSI_Backslash): "\\",
        UInt16(kVK_ANSI_Semicolon): ";",
        UInt16(kVK_ANSI_Quote): "'",
        UInt16(kVK_ANSI_Comma): ",",
        UInt16(kVK_ANSI_Period): ".",
        UInt16(kVK_ANSI_Slash): "/",
        UInt16(kVK_ANSI_Grave): "`",
        UInt16(kVK_Space): "Space",
        UInt16(kVK_Return): "↩",
        UInt16(kVK_Tab): "⇥",
        UInt16(kVK_Delete): "⌫",
        UInt16(kVK_ForwardDelete): "⌦",
        UInt16(kVK_Escape): "⎋",
        UInt16(kVK_LeftArrow): "←",
        UInt16(kVK_RightArrow): "→",
        UInt16(kVK_UpArrow): "↑",
        UInt16(kVK_DownArrow): "↓",
        UInt16(kVK_Home): "↖",
        UInt16(kVK_End): "↘",
        UInt16(kVK_PageUp): "⇞",
        UInt16(kVK_PageDown): "⇟",
        UInt16(kVK_F1): "F1",
        UInt16(kVK_F2): "F2",
        UInt16(kVK_F3): "F3",
        UInt16(kVK_F4): "F4",
        UInt16(kVK_F5): "F5",
        UInt16(kVK_F6): "F6",
        UInt16(kVK_F7): "F7",
        UInt16(kVK_F8): "F8",
        UInt16(kVK_F9): "F9",
        UInt16(kVK_F10): "F10",
        UInt16(kVK_F11): "F11",
        UInt16(kVK_F12): "F12"
    ]

    /// Modifier-only virtual key codes that cannot stand alone as a shortcut trigger key.
    public static let modifierOnlyKeyCodes: Set<UInt16> = [
        UInt16(kVK_Command),
        UInt16(kVK_RightCommand),
        UInt16(kVK_Shift),
        UInt16(kVK_RightShift),
        UInt16(kVK_Option),
        UInt16(kVK_RightOption),
        UInt16(kVK_Control),
        UInt16(kVK_RightControl),
        UInt16(kVK_CapsLock),
        UInt16(kVK_Function)
    ]

    public static func displayName(for keyCode: UInt16) -> String {
        codeToName[keyCode] ?? "Key(\(keyCode))"
    }

    public static func format(keyCode: UInt16, modifiers: [ModifierKey]) -> String {
        let modSet = Set(modifiers)
        let prefix = ModifierKey.canonicalOrder.filter { modSet.contains($0) }.map(\.symbol).joined()
        return prefix + displayName(for: keyCode)
    }

    public static func keyCode(forCharacter character: String) -> UInt16? {
        let upper = character.uppercased()
        return codeToName.first { $0.value == upper }?.key
    }

    public static func mouseButtonLabel(for buttonNumber: Int?) -> String {
        switch buttonNumber {
        case nil: return "未启用"
        case 2: return "鼠标中键"
        case 3: return "侧键 · 后退"
        case 4: return "侧键 · 前进"
        case let n?: return "鼠标按键 \(n)"
        }
    }

    /// Quicker-style positional keys: row r, column c of the panel maps to keyTipRows[r][c].
    public static let keyTipRows: [[String]] = [
        Array("1234567890").map(String.init),
        Array("QWERTYUIOP").map(String.init),
        Array("ASDFGHJKL;").map(String.init),
        Array("ZXCVBNM,./").map(String.init)
    ]
}
