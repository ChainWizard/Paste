import AppKit
import Carbon

struct KeyboardShortcut: Codable, Equatable, Sendable {
    var keyCode: UInt32
    var modifiers: UInt32
    var keyLabel: String
    static let standard = KeyboardShortcut(keyCode: UInt32(kVK_ANSI_R), modifiers: UInt32(cmdKey), keyLabel: "R")
    static let nextBoard = KeyboardShortcut(keyCode: 124, modifiers: UInt32(cmdKey), keyLabel: "→")
    static let previousBoard = KeyboardShortcut(keyCode: 123, modifiers: UInt32(cmdKey), keyLabel: "←")
    static let favorite = KeyboardShortcut(keyCode: 1, modifiers: UInt32(cmdKey), keyLabel: "S")
    static let search = KeyboardShortcut(keyCode: 3, modifiers: UInt32(cmdKey), keyLabel: "F")
    static let copy = KeyboardShortcut(keyCode: 8, modifiers: UInt32(cmdKey), keyLabel: "C")
    static let delete = KeyboardShortcut(keyCode: 51, modifiers: UInt32(cmdKey), keyLabel: "⌫")
    static let newText = KeyboardShortcut(keyCode: 45, modifiers: UInt32(cmdKey), keyLabel: "N")
    static let newBoard = KeyboardShortcut(keyCode: 45, modifiers: UInt32(cmdKey | shiftKey), keyLabel: "N")
    func matches(_ event: NSEvent) -> Bool {
        let candidate = Self.from(event)
        return candidate.keyCode == keyCode && candidate.modifiers == modifiers
    }
    var display: String {
        [(controlKey, "⌃"), (optionKey, "⌥"), (shiftKey, "⇧"), (cmdKey, "⌘")].compactMap {
            modifiers & UInt32($0.0) == 0 ? nil : $0.1
        }.joined() + keyLabel
    }
    var isValid: Bool {
        keyCode < 128 && !keyLabel.isEmpty && modifiers & UInt32(cmdKey | controlKey) != 0 &&
        modifiers & ~UInt32(cmdKey | controlKey | optionKey | shiftKey) == 0
    }
    static func from(_ event: NSEvent) -> KeyboardShortcut {
        var modifiers: UInt32 = 0
        for (flag, carbon) in [(NSEvent.ModifierFlags.command, cmdKey), (.control, controlKey), (.option, optionKey), (.shift, shiftKey)] {
            if event.modifierFlags.contains(flag) { modifiers |= UInt32(carbon) }
        }
        let special: [UInt16: String] = [49: "Space", 36: "↩", 48: "⇥", 51: "⌫", 117: "⌦", 123: "←", 124: "→", 125: "↓", 126: "↑",
            122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12"]
        return KeyboardShortcut(keyCode: UInt32(event.keyCode), modifiers: modifiers,
                                keyLabel: special[event.keyCode] ?? (event.charactersIgnoringModifiers ?? "").uppercased())
    }
}

enum PanelShortcutAction: String, CaseIterable, Sendable {
    case nextBoard, previousBoard, favorite, search, copy, delete, newText, newBoard

    var defaultShortcut: KeyboardShortcut {
        switch self {
        case .nextBoard: .nextBoard
        case .previousBoard: .previousBoard
        case .favorite: .favorite
        case .search: .search
        case .copy: .copy
        case .delete: .delete
        case .newText: .newText
        case .newBoard: .newBoard
        }
    }

    var shortcutKey: String {
        switch self {
        case .nextBoard: "nextBoardShortcut"
        case .previousBoard: "previousBoardShortcut"
        default: "panelShortcut.\(rawValue)"
        }
    }

    var enabledKey: String {
        switch self {
        case .nextBoard: "nextBoardShortcutEnabled"
        case .previousBoard: "previousBoardShortcutEnabled"
        default: "panelShortcutEnabled.\(rawValue)"
        }
    }
}

enum HotKeyFailure: Error, LocalizedError {
    case invalid, systemConflict, occupied, registration(OSStatus)
    var errorDescription: String? {
        switch self {
        case .invalid: L("请使用包含 ⌘ 或 ⌃ 的组合键。")
        case .systemConflict: L("这个组合键已被系统快捷键使用，请换一个。")
        case .occupied: L("这个组合键已被其他快捷键占用，请在设置中更换；也可从菜单栏打开 Paste。")
        case .registration(let code): L("快捷键注册失败（\(code)），可以继续从菜单栏打开 Paste。")
        }
    }
}

@MainActor
final class GlobalHotKey {
    private static var nextID: UInt32 = 0
    private static let signature: OSType = 0x50617374
    private var handler: EventHandlerRef?
    private var hotKey: EventHotKeyRef?
    private(set) var current: KeyboardShortcut?
    private var eventID: UInt32 = 0
    private let action: () -> Void

    init(action: @escaping () -> Void) throws {
        self.action = action
        var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard status == noErr else { return status }
            // HIToolbox delivers this handler on the application's main event loop.
            return MainActor.assumeIsolated {
                let owner = Unmanaged<GlobalHotKey>.fromOpaque(context).takeUnretainedValue()
                guard id.signature == GlobalHotKey.signature, id.id == owner.eventID else { return OSStatus(eventNotHandledErr) }
                owner.action()
                return noErr
            }
        }, 1, &event, Unmanaged.passUnretained(self).toOpaque(), &handler)
        guard status == noErr else { throw HotKeyFailure.registration(status) }
    }

    func replace(with shortcut: KeyboardShortcut) throws {
        guard shortcut.isValid else { throw HotKeyFailure.invalid }
        if hotKey != nil, current?.keyCode == shortcut.keyCode && current?.modifiers == shortcut.modifiers { return }
        var symbolic: Unmanaged<CFArray>?
        let copyStatus = CopySymbolicHotKeys(&symbolic)
        guard copyStatus == noErr else { throw HotKeyFailure.registration(copyStatus) }
        let reserved = symbolic?.takeRetainedValue() as? [[String: Any]] ?? []
        if reserved.contains(where: {
            ($0[kHISymbolicHotKeyEnabled] as? Bool) == true &&
            ($0[kHISymbolicHotKeyCode] as? NSNumber)?.uint32Value == shortcut.keyCode &&
            ($0[kHISymbolicHotKeyModifiers] as? NSNumber)?.uint32Value == shortcut.modifiers
        }) { throw HotKeyFailure.systemConflict }
        Self.nextID &+= 1
        let nextID = Self.nextID
        var replacement: EventHotKeyRef?
        let status = RegisterEventHotKey(shortcut.keyCode, shortcut.modifiers, EventHotKeyID(signature: Self.signature, id: nextID),
                                         GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &replacement)
        guard status == noErr else {
            if status == eventHotKeyExistsErr { throw HotKeyFailure.occupied }
            throw HotKeyFailure.registration(status)
        }
        // Keep the previous registration until replacement succeeds.
        if let hotKey { UnregisterEventHotKey(hotKey) }
        hotKey = replacement; eventID = nextID; current = shortcut
    }

    func suspend() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        hotKey = nil
    }

    func stop() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        if let handler { RemoveEventHandler(handler) }
        hotKey = nil; handler = nil; current = nil
    }
}

enum PasteModifier: String, CaseIterable {
    case command, option, control, shift
    var title: String { switch self { case .command: "⌘ Command"; case .option: "⌥ Option"; case .control: "⌃ Control"; case .shift: "⇧ Shift" } }
    var flags: NSEvent.ModifierFlags { switch self { case .command: .command; case .option: .option; case .control: .control; case .shift: .shift } }
}
