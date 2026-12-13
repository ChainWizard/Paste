import AppKit
import Carbon
import Testing
@testable import PasteCore

@MainActor @Suite(.serialized) struct HotKeyTests {
    @Test func exclusiveRegistrationDetectsConflictAndPreservesPreviousShortcut() throws {
        _ = NSApplication.shared
        let first = try GlobalHotKey(action: {})
        let second = try GlobalHotKey(action: {})
        let probe = try GlobalHotKey(action: {})
        defer { first.stop(); second.stop(); probe.stop() }
        let a = KeyboardShortcut(keyCode: 80, modifiers: UInt32(cmdKey | controlKey | optionKey | shiftKey), keyLabel: "F19")
        let b = KeyboardShortcut(keyCode: 90, modifiers: UInt32(cmdKey | controlKey | optionKey | shiftKey), keyLabel: "F20")
        try first.replace(with: a); try first.replace(with: a)
        try second.replace(with: b)
        #expect(throws: HotKeyFailure.self) { try second.replace(with: a) }
        #expect(second.current == b)
        #expect(throws: HotKeyFailure.self) { try probe.replace(with: b) }
        first.suspend()
        try second.replace(with: a)
        try probe.replace(with: b)
        #expect(second.current == a && probe.current == b)
    }
    @Test func invalidShortcutDoesNotReplaceRegistration() throws {
        let manager = try GlobalHotKey(action: {})
        defer { manager.stop() }
        #expect(throws: HotKeyFailure.self) { try manager.replace(with: KeyboardShortcut(keyCode: 9, modifiers: 0, keyLabel: "V")) }
        #expect(manager.current == nil)
        let encoded = try JSONEncoder().encode(KeyboardShortcut.standard)
        #expect(try JSONDecoder().decode(KeyboardShortcut.self, from: encoded) == .standard)
    }
    @Test func enabledSystemShortcutIsRejectedBeforeRegistration() throws {
        var values: Unmanaged<CFArray>?
        #expect(CopySymbolicHotKeys(&values) == noErr)
        let shortcuts = values?.takeRetainedValue() as? [[String: Any]] ?? []
        let row = try #require(shortcuts.first {
            ($0[kHISymbolicHotKeyEnabled] as? Bool) == true &&
            (($0[kHISymbolicHotKeyModifiers] as? NSNumber)?.uint32Value ?? 0) & UInt32(cmdKey | controlKey) != 0 &&
            (($0[kHISymbolicHotKeyCode] as? NSNumber)?.uint32Value ?? 128) < 128
        })
        let shortcut = KeyboardShortcut(keyCode: (row[kHISymbolicHotKeyCode] as! NSNumber).uint32Value,
                                        modifiers: (row[kHISymbolicHotKeyModifiers] as! NSNumber).uint32Value, keyLabel: "系统组合键")
        let manager = try GlobalHotKey(action: {})
        defer { manager.stop() }
        do { try manager.replace(with: shortcut); Issue.record("System shortcut should be rejected") }
        catch HotKeyFailure.systemConflict {} catch { Issue.record(error) }
        #expect(manager.current == nil)
    }
    @Test func activationUsesCommandRWithoutShift() throws {
        let shortcut = KeyboardShortcut.standard
        #expect(shortcut.display == "⌘R")
        #expect(shortcut.isValid)
        let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
            timestamp: 0, windowNumber: 0, context: nil, characters: "r", charactersIgnoringModifiers: "r",
            isARepeat: false, keyCode: UInt16(kVK_ANSI_R)))
        #expect(shortcut.matches(event))
        #expect(shortcut.modifiers == UInt32(cmdKey))
    }

    @Test func panelShortcutDefaultsAreValidAndUnique() {
        let defaults = PanelShortcutAction.allCases.map(\.defaultShortcut)
        let allValid = defaults.allSatisfy(\.isValid)
        #expect(allValid)
        #expect(Set(defaults.map { "\($0.keyCode)-\($0.modifiers)" }).count == defaults.count)
        #expect(!defaults.contains(.standard))
        #expect(KeyboardShortcut.favorite.display == "⌘S")
        #expect(KeyboardShortcut.search.display == "⌘F")
        let saveEvent = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: 0, context: nil, characters: "s", charactersIgnoringModifiers: "s", isARepeat: false, keyCode: 1)!
        #expect(KeyboardShortcut.favorite.matches(saveEvent))
        let forwardDelete = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: 0, context: nil, characters: "\u{F728}", charactersIgnoringModifiers: "\u{F728}", isARepeat: false, keyCode: 117)!
        #expect(KeyboardShortcut.from(forwardDelete).display == "⌘⌦")
    }
}
