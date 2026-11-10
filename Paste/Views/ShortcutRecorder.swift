import SwiftUI

struct ShortcutRecorder: NSViewRepresentable {
    let shortcut: KeyboardShortcut
    let onRecording: (Bool) -> Void
    let onChange: (KeyboardShortcut) -> Void
    func makeNSView(context: Context) -> ShortcutRecorderButton {
        let button = ShortcutRecorderButton()
        button.bezelStyle = .rounded
        button.setAccessibilityLabel("录制唤起快捷键")
        return button
    }
    func updateNSView(_ button: ShortcutRecorderButton, context: Context) {
        button.shortcutTitle = shortcut.display
        button.onRecording = onRecording
        button.onChange = onChange
        if !button.recording { button.title = shortcut.display }
    }
}

final class ShortcutRecorderButton: NSButton {
    var shortcutTitle = ""
    var onRecording: ((Bool) -> Void)?
    var onChange: ((KeyboardShortcut) -> Void)?
    private(set) var recording = false
    override var acceptsFirstResponder: Bool { true }
    override func accessibilityPerformPress() -> Bool { startRecording(); return true }
    override func mouseDown(with event: NSEvent) { startRecording() }
    private func startRecording() {
        guard !recording else { return }
        window?.makeFirstResponder(self)
        recording = true; title = "按下组合键…"; onRecording?(true)
    }
    private func finish() {
        guard recording else { return }
        recording = false; title = shortcutTitle; onRecording?(false)
    }
    override func resignFirstResponder() -> Bool { finish(); return super.resignFirstResponder() }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard recording, window?.firstResponder === self else { return super.performKeyEquivalent(with: event) }
        keyDown(with: event); return true
    }
    override func keyDown(with event: NSEvent) {
        if !recording {
            if event.keyCode == 49 || event.keyCode == 36 { startRecording() }
            else { super.keyDown(with: event) }
            return
        }
        if event.keyCode == 53 { finish(); return }
        if event.keyCode == 48 && event.modifierFlags.intersection([.command, .control, .option]).isEmpty {
            finish(); window?.selectNextKeyView(nil); return
        }
        onChange?(KeyboardShortcut.from(event))
        finish()
    }
}
