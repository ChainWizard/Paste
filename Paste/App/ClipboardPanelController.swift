import AppKit
import SwiftUI
import QuartzCore
import Combine

final class ClipboardPanel: NSPanel {
    var allowsKeyboardFocus = true
    override var canBecomeKey: Bool { allowsKeyboardFocus }
    override var canBecomeMain: Bool { false }
    var handleKey: ((NSEvent) -> Bool)?
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, handleKey?(event) == true { return }
        super.sendEvent(event)
    }
    var onEscape: (() -> Void)?
    override func cancelOperation(_ sender: Any?) { onEscape?() }
}

final class PanelContainerView: NSView {
    override var acceptsFirstResponder: Bool { true }
}

@MainActor
final class ClipboardPanelController: NSObject, NSWindowDelegate {
    let panel: ClipboardPanel
    private var animationGeneration = 0
    private var screenObserver: NSObjectProtocol?
    private var activationObserver: NSObjectProtocol?
    private var lastExternalTarget: PasteTarget?
    private let state: AppState
    private weak var searchField: NSSearchField?
    private(set) var previewWindow: ClipboardPanel?
    private var subscriptions = Set<AnyCancellable>()

    init(state: AppState, openSettings: @escaping () -> Void) {
        self.state = state
        panel = ClipboardPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        super.init()
        panel.title = "Paste 剪贴板"
        panel.delegate = self
        panel.isReleasedWhenClosed = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.animationBehavior = .none
        let container = PanelContainerView(frame: .zero)
        let hosting = NSHostingView(rootView: ClipboardPanelView(state: state, openSettings: openSettings,
            close: { [weak self] in self?.hide() }, searchReady: { [weak self] in self?.searchField = $0 }))
        hosting.sizingOptions = []
        hosting.autoresizingMask = [.width, .height]
        container.addSubview(hosting)
        panel.contentView = container
        panel.initialFirstResponder = container
        panel.handleKey = { [weak self] in self?.handleKey($0) ?? false }
        state.$previewID.sink { [weak self] id in
            guard let self else { return }
            if let id {
                // @Published emits in willSet. Construct the hosting view after previewID
                // is committed, otherwise its first body sees nil and misses that emission.
                Task { @MainActor [weak self] in
                    guard let self, self.state.previewID == id else { return }
                    self.showPreview()
                }
            } else { self.dismissPreview() }
        }.store(in: &subscriptions)
        panel.onEscape = { [weak self] in self?.hide() }
        state.onHideForPaste = { [weak self] in self?.hide(animated: false, cancelPaste: false) }
        state.onPasteFeedback = { [weak self] result in
            guard let self else { return }
            if case .copied = result, !self.panel.isVisible { self.show(animated: false, captureTarget: false) }
        }
        rememberExternalApplication()
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
            object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.rememberExternalApplication(); self?.state.refreshAccessibility() }
            }
        screenObserver = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in if self?.panel.isVisible == true { self?.positionPanel() } }
            }
    }

    private func destinationFrame() -> NSRect {
        let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main ?? NSScreen.screens[0]
        let area = screen.visibleFrame
        let width = min(1280, max(320, area.width - 48))
        let height = min(350, area.height - 24)
        return NSRect(x: area.midX - width / 2, y: area.minY + 12, width: width, height: height)
    }

    private func positionPanel() { panel.setFrame(destinationFrame(), display: true) }

    private func rememberExternalApplication() {
        if let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            lastExternalTarget = PasteTarget(app)
        }
    }

    func toggle() {
        if panel.isVisible { hide() } else { show() }
    }

    func show(animated: Bool = true, captureTarget: Bool = true) {
        state.cancelPendingPaste()
        state.refreshAccessibility()
        if !panel.isVisible, captureTarget { rememberExternalApplication(); state.pasteTarget = lastExternalTarget }
        animationGeneration += 1
        let frame = destinationFrame()
        let alreadyVisible = panel.isVisible
        if !alreadyVisible { state.beginBrowsing() }
        panel.setFrame(frame, display: true)
        panel.alphaValue = 1
        panel.makeKeyAndOrderFront(nil)
        if !alreadyVisible { panel.makeFirstResponder(panel.contentView) }
        guard animated, !alreadyVisible, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        panel.setFrame(frame.offsetBy(dx: 0, dy: -20), display: true)
        panel.alphaValue = 0
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.26
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1, 0.36, 1)
            panel.animator().setFrame(frame, display: true)
            panel.animator().alphaValue = 1
        }
    }

    func hide(animated: Bool = true, cancelPaste: Bool = true) {
        if cancelPaste { state.cancelPendingPaste() }
        previewWindow?.orderOut(nil)
        state.endBrowsing()
        animationGeneration += 1
        let generation = animationGeneration
        guard animated, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            panel.orderOut(nil)
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.15
            panel.animator().alphaValue = 0
        } completionHandler: { [weak self] in
            Task { @MainActor in
                guard let self, generation == self.animationGeneration else { return }
                self.panel.orderOut(nil)
                self.panel.alphaValue = 1
            }
        }
    }
    func handleKey(_ event: NSEvent) -> Bool {
        guard state.clearRequest == nil else { return false }
        let editor = panel.firstResponder as? NSTextView
        if editor?.hasMarkedText() == true { return false }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let editing = editor?.isFieldEditor == true
        if flags.contains(.command) {
            if event.charactersIgnoringModifiers == "f" { focusSearch(); return true }
            if !editing, event.charactersIgnoringModifiers == "c", let entry = state.selectedEntry { state.copy(entry); return true }
            return false
        }
        if flags.contains(.control) || flags.contains(.option) { return false }
        switch event.keyCode {
        case 53: hide(); return true
        case 125 where editing: panel.makeFirstResponder(panel.contentView); return true
        case 123 where !editing: state.moveSelection(by: -1); return true
        case 124 where !editing: state.moveSelection(by: 1); return true
        case 49 where !editing: state.previewSelected(); return true
        case 36, 76:
            if !state.isSearching, let entry = state.selectedEntry { state.paste(entry) }
            return true
        default:
            if !editing, let value = event.characters, !value.isEmpty,
               value.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }), event.keyCode != 48 {
                // Let AppKit route the original event through the input method.
                focusSearch()
            }
            return false
        }
    }

    func focusSearch() {
        guard let searchField else { return }
        panel.makeFirstResponder(searchField)
    }

    private func showPreview() {
        if previewWindow == nil {
            let window = ClipboardPanel(contentRect: .zero, styleMask: [.titled, .closable, .resizable, .nonactivatingPanel], backing: .buffered, defer: false)
            window.allowsKeyboardFocus = panel.allowsKeyboardFocus
            window.ignoresMouseEvents = panel.ignoresMouseEvents
            window.title = "内容预览"
            window.isReleasedWhenClosed = false
            window.hidesOnDeactivate = false
            window.level = .floating
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            window.minSize = NSSize(width: 420, height: 300)
            window.delegate = self
            window.onEscape = { [weak self] in self?.state.previewID = nil }
            let hosting = NSHostingView(rootView: ContentPreviewView(state: state, close: { [weak self] in self?.state.previewID = nil }))
            hosting.sizingOptions = []
            window.contentView = hosting
            previewWindow = window
        }
        let area = panel.screen?.visibleFrame ?? NSScreen.main!.visibleFrame
        let width = min(760, area.width - 48), height = min(540, area.height - 60)
        previewWindow?.setFrame(NSRect(x: area.midX - width / 2, y: area.midY - height / 2, width: width, height: height), display: true)
        previewWindow?.makeKeyAndOrderFront(nil)
    }

    private func dismissPreview() {
        let wasVisible = previewWindow?.isVisible == true
        previewWindow?.orderOut(nil)
        if wasVisible, panel.isVisible { panel.makeKeyAndOrderFront(nil) }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if sender === previewWindow { state.previewID = nil; return false }
        return true
    }

}
