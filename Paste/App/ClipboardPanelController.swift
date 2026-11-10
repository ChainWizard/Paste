import AppKit
import SwiftUI
import QuartzCore

final class ClipboardPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    var onEscape: (() -> Void)?
    override func cancelOperation(_ sender: Any?) { onEscape?() }
}

@MainActor
final class ClipboardPanelController: NSObject, NSWindowDelegate {
    let panel: ClipboardPanel
    private var animationGeneration = 0
    private var screenObserver: NSObjectProtocol?
    private let state: AppState

    init(state: AppState, openSettings: @escaping () -> Void) {
        self.state = state
        panel = ClipboardPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        super.init()
        panel.delegate = self
        panel.isReleasedWhenClosed = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.animationBehavior = .none
        panel.contentView = NSHostingView(rootView: ClipboardPanelView(state: state, openSettings: openSettings,
            close: { [weak self] in self?.hide() }))
        panel.onEscape = { [weak self] in self?.hide() }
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

    func show(animated: Bool = true) {
        animationGeneration += 1
        let frame = destinationFrame()
        let alreadyVisible = panel.isVisible
        if !alreadyVisible { state.beginBrowsing() }
        panel.setFrame(frame, display: true)
        panel.alphaValue = 1
        panel.makeKeyAndOrderFront(nil)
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

    func hide(animated: Bool = true) {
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
}
