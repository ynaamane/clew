import Carbon.HIToolbox
import Foundation

public struct HotKeyModifiers: OptionSet, Sendable {
    public let rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    public static let command = HotKeyModifiers(rawValue: 1 << 0)
    public static let shift = HotKeyModifiers(rawValue: 1 << 1)
    public static let option = HotKeyModifiers(rawValue: 1 << 2)
    public static let control = HotKeyModifiers(rawValue: 1 << 3)

    static let commandCarbonFlag: UInt32 = 0x0100
    static let shiftCarbonFlag: UInt32 = 0x0200
    static let optionCarbonFlag: UInt32 = 0x0800
    static let controlCarbonFlag: UInt32 = 0x1000
}

public struct HotKeyCombo: Equatable, Sendable {
    public let keyCode: UInt32
    public let modifiers: HotKeyModifiers

    public init(keyCode: UInt32, modifiers: HotKeyModifiers) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    static let kVK_ANSI_M: UInt32 = 0x2E

    public static let defaultMuteToggle = HotKeyCombo(keyCode: kVK_ANSI_M, modifiers: [.command, .shift])

    private static let modifierGlyphs: [(HotKeyModifiers, String)] = [
        (.command, "⌘"), (.shift, "⇧"), (.option, "⌥"), (.control, "⌃"),
    ]

    private static let letterKeys: [UInt32: String] = [
        UInt32(kVK_ANSI_A): "A", UInt32(kVK_ANSI_B): "B", UInt32(kVK_ANSI_C): "C", UInt32(kVK_ANSI_D): "D",
        UInt32(kVK_ANSI_E): "E", UInt32(kVK_ANSI_F): "F", UInt32(kVK_ANSI_G): "G", UInt32(kVK_ANSI_H): "H",
        UInt32(kVK_ANSI_I): "I", UInt32(kVK_ANSI_J): "J", UInt32(kVK_ANSI_K): "K", UInt32(kVK_ANSI_L): "L",
        UInt32(kVK_ANSI_M): "M", UInt32(kVK_ANSI_N): "N", UInt32(kVK_ANSI_O): "O", UInt32(kVK_ANSI_P): "P",
        UInt32(kVK_ANSI_Q): "Q", UInt32(kVK_ANSI_R): "R", UInt32(kVK_ANSI_S): "S", UInt32(kVK_ANSI_T): "T",
        UInt32(kVK_ANSI_U): "U", UInt32(kVK_ANSI_V): "V", UInt32(kVK_ANSI_W): "W", UInt32(kVK_ANSI_X): "X",
        UInt32(kVK_ANSI_Y): "Y", UInt32(kVK_ANSI_Z): "Z",
    ]

    public var displayText: String? {
        guard let key = Self.letterKeys[keyCode] else { return nil }
        let glyphs = Self.modifierGlyphs.filter { modifiers.contains($0.0) }.map(\.1).joined()
        return glyphs + key
    }

    public var carbonModifierMask: UInt32 {
        var mask: UInt32 = 0
        if modifiers.contains(.command) { mask |= HotKeyModifiers.commandCarbonFlag }
        if modifiers.contains(.shift) { mask |= HotKeyModifiers.shiftCarbonFlag }
        if modifiers.contains(.option) { mask |= HotKeyModifiers.optionCarbonFlag }
        if modifiers.contains(.control) { mask |= HotKeyModifiers.controlCarbonFlag }
        return mask
    }
}

private func fourCharCode(_ code: String) -> OSType {
    code.utf8.reduce(0) { $0 << 8 + OSType($1) }
}

@MainActor
public final class GlobalHotKeyRegistration {
    private let hotKeySignature = fourCharCode("owmu")
    private var hotKeyRef: EventHotKeyRef?
    private var eventHandler: EventHandlerRef?
    private var onPress: (() -> Void)?

    public init() {}

    deinit {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
        }
        if let eventHandler {
            RemoveEventHandler(eventHandler)
        }
    }

    public func register(_ combo: HotKeyCombo, onPress: @escaping () -> Void) -> Bool {
        self.onPress = onPress

        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let selfPointer = Unmanaged.passUnretained(self).toOpaque()

        let installStatus = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, eventRef, userData in
                guard let userData, let eventRef else { return noErr }
                let registration = Unmanaged<GlobalHotKeyRegistration>.fromOpaque(userData).takeUnretainedValue()
                var hotKeyID = EventHotKeyID()
                GetEventParameter(
                    eventRef, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                    nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
                registration.onPress?()
                return noErr
            },
            1, &eventType, selfPointer, &eventHandler)

        guard installStatus == noErr else { return false }

        let hotKeyID = EventHotKeyID(signature: hotKeySignature, id: 1)
        let registerStatus = RegisterEventHotKey(
            combo.keyCode, combo.carbonModifierMask, hotKeyID,
            GetApplicationEventTarget(), 0, &hotKeyRef)

        return registerStatus == noErr
    }
}
