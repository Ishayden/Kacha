import AppKit
import Carbon.HIToolbox
import Combine
import Foundation

public struct HotKeyCombo: Equatable, Codable {
    public var keyCode: UInt32
    public var carbonModifiers: UInt32

    public init(keyCode: UInt32, carbonModifiers: UInt32) {
        self.keyCode = keyCode
        self.carbonModifiers = carbonModifiers
    }

    /// 默认快捷键：⌘⇧2
    public static let defaultCapture = HotKeyCombo(
        keyCode: UInt32(kVK_ANSI_2),
        carbonModifiers: UInt32(cmdKey | shiftKey)
    )

    public var displayString: String {
        var result = ""
        if (carbonModifiers & UInt32(controlKey)) != 0 { result += "⌃" }
        if (carbonModifiers & UInt32(optionKey)) != 0 { result += "⌥" }
        if (carbonModifiers & UInt32(shiftKey)) != 0 { result += "⇧" }
        if (carbonModifiers & UInt32(cmdKey)) != 0 { result += "⌘" }
        result += Self.keyName(for: keyCode)
        return result
    }

    public var appKitModifiers: NSEvent.ModifierFlags {
        var flags: NSEvent.ModifierFlags = []
        if (carbonModifiers & UInt32(cmdKey)) != 0 { flags.insert(.command) }
        if (carbonModifiers & UInt32(shiftKey)) != 0 { flags.insert(.shift) }
        if (carbonModifiers & UInt32(optionKey)) != 0 { flags.insert(.option) }
        if (carbonModifiers & UInt32(controlKey)) != 0 { flags.insert(.control) }
        return flags
    }

    public var keyEquivalentString: String {
        Self.keyName(for: keyCode).lowercased()
    }

    public static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var mods: UInt32 = 0
        if flags.contains(.command) { mods |= UInt32(cmdKey) }
        if flags.contains(.shift) { mods |= UInt32(shiftKey) }
        if flags.contains(.option) { mods |= UInt32(optionKey) }
        if flags.contains(.control) { mods |= UInt32(controlKey) }
        return mods
    }

    public static func keyName(for keyCode: UInt32) -> String {
        switch Int(keyCode) {
        case kVK_ANSI_A: return "A"
        case kVK_ANSI_B: return "B"
        case kVK_ANSI_C: return "C"
        case kVK_ANSI_D: return "D"
        case kVK_ANSI_E: return "E"
        case kVK_ANSI_F: return "F"
        case kVK_ANSI_G: return "G"
        case kVK_ANSI_H: return "H"
        case kVK_ANSI_I: return "I"
        case kVK_ANSI_J: return "J"
        case kVK_ANSI_K: return "K"
        case kVK_ANSI_L: return "L"
        case kVK_ANSI_M: return "M"
        case kVK_ANSI_N: return "N"
        case kVK_ANSI_O: return "O"
        case kVK_ANSI_P: return "P"
        case kVK_ANSI_Q: return "Q"
        case kVK_ANSI_R: return "R"
        case kVK_ANSI_S: return "S"
        case kVK_ANSI_T: return "T"
        case kVK_ANSI_U: return "U"
        case kVK_ANSI_V: return "V"
        case kVK_ANSI_W: return "W"
        case kVK_ANSI_X: return "X"
        case kVK_ANSI_Y: return "Y"
        case kVK_ANSI_Z: return "Z"
        case kVK_ANSI_0: return "0"
        case kVK_ANSI_1: return "1"
        case kVK_ANSI_2: return "2"
        case kVK_ANSI_3: return "3"
        case kVK_ANSI_4: return "4"
        case kVK_ANSI_5: return "5"
        case kVK_ANSI_6: return "6"
        case kVK_ANSI_7: return "7"
        case kVK_ANSI_8: return "8"
        case kVK_ANSI_9: return "9"
        case kVK_F1: return "F1"
        case kVK_F2: return "F2"
        case kVK_F3: return "F3"
        case kVK_F4: return "F4"
        case kVK_F5: return "F5"
        case kVK_F6: return "F6"
        default: return "Key\(keyCode)"
        }
    }
}

public final class AppSettings: ObservableObject {
    public static let shared = AppSettings()

    private enum Keys {
        static let hotKeyKeyCode = "kacha.hotkey.keyCode"
        static let hotKeyModifiers = "kacha.hotkey.modifiers"
        static let saveDirectory = "kacha.export.saveDirectory"
        static let windowRoundedCorners = "kacha.capture.windowRoundedCorners"
        static let playSound = "kacha.export.playSound"
        static let autoCopyOnSave = "kacha.export.autoCopyOnSave"
    }

    private let defaults: UserDefaults

    @Published public var captureHotKey: HotKeyCombo {
        didSet {
            defaults.set(Int(captureHotKey.keyCode), forKey: Keys.hotKeyKeyCode)
            defaults.set(Int(captureHotKey.carbonModifiers), forKey: Keys.hotKeyModifiers)
        }
    }

    @Published public var saveDirectoryPath: String {
        didSet {
            defaults.set(saveDirectoryPath, forKey: Keys.saveDirectory)
        }
    }

    @Published public var windowRoundedCorners: Bool {
        didSet {
            defaults.set(windowRoundedCorners, forKey: Keys.windowRoundedCorners)
        }
    }

    @Published public var playSound: Bool {
        didSet {
            defaults.set(playSound, forKey: Keys.playSound)
        }
    }

    @Published public var autoCopyOnSave: Bool {
        didSet {
            defaults.set(autoCopyOnSave, forKey: Keys.autoCopyOnSave)
        }
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        if defaults.object(forKey: Keys.hotKeyKeyCode) != nil {
            let code = UInt32(defaults.integer(forKey: Keys.hotKeyKeyCode))
            let mods = UInt32(defaults.integer(forKey: Keys.hotKeyModifiers))
            self.captureHotKey = HotKeyCombo(keyCode: code, carbonModifiers: mods)
        } else {
            self.captureHotKey = .defaultCapture
        }

        let defaultDesktop = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first?.path
            ?? (NSHomeDirectory() as NSString).appendingPathComponent("Desktop")
        self.saveDirectoryPath = defaults.string(forKey: Keys.saveDirectory) ?? defaultDesktop

        if defaults.object(forKey: Keys.windowRoundedCorners) != nil {
            self.windowRoundedCorners = defaults.bool(forKey: Keys.windowRoundedCorners)
        } else {
            self.windowRoundedCorners = true
        }

        if defaults.object(forKey: Keys.playSound) != nil {
            self.playSound = defaults.bool(forKey: Keys.playSound)
        } else {
            self.playSound = true
        }

        if defaults.object(forKey: Keys.autoCopyOnSave) != nil {
            self.autoCopyOnSave = defaults.bool(forKey: Keys.autoCopyOnSave)
        } else {
            self.autoCopyOnSave = true
        }
    }
}
