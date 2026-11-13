import SwiftUI

struct ShortcutRecorder: View {
    let shortcut: KeyboardShortcut
    let onRecording: (Bool) -> Void
    let onChange: (KeyboardShortcut) -> Void
    var enabled = true
    var onClear: (() -> Void)? = nil
    var body: some View {
        HStack(spacing: 0) {
            NativeShortcutRecorder(shortcut: shortcut, onRecording: onRecording, onChange: onChange, enabled: enabled)
            if enabled, let onClear {
                Button(action: onClear) { Image(systemName: "xmark").font(.system(size: 10)).frame(width: 23, height: 24) }
                    .buttonStyle(.plain).foregroundStyle(.secondary).help(L("删除快捷键"))
            }
        }.background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
    }
}

private struct NativeShortcutRecorder: NSViewRepresentable {
    let shortcut: KeyboardShortcut
    let onRecording: (Bool) -> Void
    let onChange: (KeyboardShortcut) -> Void
    var enabled: Bool
    func makeNSView(context: Context) -> ShortcutRecorderButton {
        let button = ShortcutRecorderButton()
        button.isBordered = false
        button.font = .systemFont(ofSize: 13)
        button.setAccessibilityLabel(L("录制唤起快捷键"))
        return button
    }
    func updateNSView(_ button: ShortcutRecorderButton, context: Context) {
        button.shortcutTitle = enabled ? shortcut.display : L("录制快捷键")
        button.onRecording = onRecording
        button.onChange = onChange
        if !button.recording { button.title = button.shortcutTitle }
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
        recording = true; title = L("按下组合键…"); onRecording?(true)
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
