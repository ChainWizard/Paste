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

/// AppKit owns the backdrop so SwiftUI clipping never flattens the glass into a solid layer.
final class PanelBackdropView: NSVisualEffectView {
    var placement: PanelPlacement = .bottom { didSet { updateCorners() } }
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        material = .underWindowBackground
        blendingMode = .behindWindow
        state = .active
        wantsLayer = true
        layer?.masksToBounds = true
        layer?.cornerRadius = 18
        layer?.borderWidth = 0.5
        layer?.borderColor = NSColor.white.withAlphaComponent(0.2).cgColor
        updateCorners()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    private func updateCorners() {
        layer?.maskedCorners = placement == .bottom ? [.layerMinXMaxYCorner, .layerMaxXMaxYCorner] : [.layerMinXMinYCorner, .layerMaxXMinYCorner]
    }
}

enum PanelGeometry {
    static func area(screen: NSRect, visible: NSRect, placement: PanelPlacement) -> NSRect {
        // Cover the Dock, but keep the menu bar accessible when attached to the top.
        placement == .bottom ? screen : NSRect(x: screen.minX, y: screen.minY, width: screen.width, height: visible.maxY - screen.minY)
    }
    static func frame(in area: NSRect, placement: PanelPlacement) -> NSRect {
        let height = min(350, max(0, area.height))
        return NSRect(x: area.minX, y: placement == .bottom ? area.minY : area.maxY - height,
                      width: max(0, area.width), height: height)
    }
    static func hiddenOffset(height: CGFloat, placement: PanelPlacement) -> CGFloat {
        placement == .bottom ? -height : height
    }
}

@MainActor
final class ClipboardPanelController: NSObject, NSWindowDelegate {
    let panel: ClipboardPanel
    private var animationGeneration = 0
    private var isHiding = false
    private weak var slidingView: NSView?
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
        panel.level = .statusBar
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.animationBehavior = .none
        let container = PanelContainerView(frame: .zero)
        container.wantsLayer = true
        container.layer?.masksToBounds = true
        let hosting = NSHostingView(rootView: ClipboardPanelView(state: state, openSettings: openSettings,
            close: { [weak self] in self?.hide() }, searchReady: { [weak self] in self?.searchField = $0 }))
        hosting.sizingOptions = []
        hosting.wantsLayer = true
        let backdrop = PanelBackdropView(frame: .zero)
        backdrop.autoresizingMask = [.width, .height]
        slidingView = backdrop
        hosting.autoresizingMask = [.width, .height]
        backdrop.addSubview(hosting)
        container.addSubview(backdrop)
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
        state.$panelPlacement.dropFirst().sink { [weak self] placement in
            guard let self, self.panel.isVisible else { return }
            self.positionPanel(placement: placement)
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

    private func destinationFrame(placement: PanelPlacement? = nil) -> NSRect {
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main ?? NSScreen.screens.first else { return .zero }
        let placement = placement ?? state.panelPlacement
        (slidingView as? PanelBackdropView)?.placement = placement
        return PanelGeometry.frame(in: PanelGeometry.area(screen: screen.frame, visible: screen.visibleFrame, placement: placement), placement: placement)
    }

    private func positionPanel(placement: PanelPlacement? = nil) {
        if isHiding { hide(animated: false); return }
        animationGeneration += 1
        slidingView?.layer?.removeAnimation(forKey: "panelSlide")
        isHiding = false
        panel.setFrame(destinationFrame(placement: placement), display: true)
    }

    private func rememberExternalApplication() {
        if let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            lastExternalTarget = PasteTarget(app)
        }
    }

    func toggle() {
        if panel.isVisible && !isHiding { hide() } else { show() }
    }

    func show(animated: Bool = true, captureTarget: Bool = true) {
        state.cancelPendingPaste()
        state.refreshAccessibility()
        let alreadyVisible = panel.isVisible && !isHiding
        let interruptedOffset = isHiding ? currentSlideOffset : nil
        if !alreadyVisible, captureTarget { rememberExternalApplication(); state.pasteTarget = lastExternalTarget }
        animationGeneration += 1
        isHiding = false
        slidingView?.layer?.removeAnimation(forKey: "panelSlide")
        if !alreadyVisible { state.beginBrowsing() }
        panel.setFrame(destinationFrame(), display: true)
        panel.alphaValue = 1
        panel.makeKeyAndOrderFront(nil)
        if !alreadyVisible { panel.makeFirstResponder(panel.contentView) }
        guard animated, !alreadyVisible, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        slide(from: interruptedOffset ?? hiddenSlideOffset, to: 0, duration: 0.30, hiding: false)
    }

    private var hiddenSlideOffset: CGFloat {
        PanelGeometry.hiddenOffset(height: panel.frame.height, placement: state.panelPlacement)
    }
    private var currentSlideOffset: CGFloat {
        (slidingView?.layer?.presentation()?.value(forKeyPath: "transform.translation.y") as? NSNumber)?.doubleValue ?? 0
    }

    // Slide content inside a fixed, clipped window so animation never crosses into
    // an adjacent display. Only the content moves; the available screen bounds stay fixed.
    private func slide(from start: CGFloat, to end: CGFloat, duration: Double, hiding: Bool) {
        guard let layer = slidingView?.layer else {
            if hiding { panel.orderOut(nil); isHiding = false }
            return
        }
        let generation = animationGeneration
        let movement = CABasicAnimation(keyPath: "transform.translation.y")
        movement.fromValue = start
        movement.toValue = end
        movement.duration = duration
        movement.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1, 0.36, 1)
        movement.fillMode = .forwards
        movement.isRemovedOnCompletion = false
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            Task { @MainActor in
                guard let self, generation == self.animationGeneration else { return }
                if hiding { self.panel.orderOut(nil); self.isHiding = false }
                self.slidingView?.layer?.removeAnimation(forKey: "panelSlide")
            }
        }
        layer.add(movement, forKey: "panelSlide")
        CATransaction.commit()
    }

    func hide(animated: Bool = true, cancelPaste: Bool = true) {
        if cancelPaste { state.cancelPendingPaste() }
        previewWindow?.orderOut(nil)
        state.endBrowsing()
        let start = currentSlideOffset
        animationGeneration += 1
        slidingView?.layer?.removeAnimation(forKey: "panelSlide")
        guard animated, panel.isVisible, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            isHiding = false
            panel.orderOut(nil)
            return
        }
        isHiding = true
        slide(from: start, to: hiddenSlideOffset, duration: 0.20, hiding: true)
    }
    func handleKey(_ event: NSEvent) -> Bool {
        guard state.clearRequest == nil, state.boardEditor == nil, state.textEditor == nil, state.renameEntry == nil, state.boardRemoval == nil else { return false }
        let editor = panel.firstResponder as? NSTextView
        if editor?.hasMarkedText() == true { return false }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        var editing = editor?.isFieldEditor == true
        let modifiers = flags.intersection([.command, .shift, .control, .option])
        let quickIndex = event.charactersIgnoringModifiers.flatMap(Int.init).flatMap { (1...9).contains($0) ? $0 - 1 : nil }
        let cardCommand = modifiers == .command &&
            (event.charactersIgnoringModifiers == "c" || [51, 117].contains(event.keyCode) || quickIndex != nil)
        let cardNavigation = modifiers.isEmpty && [123, 124, 125, 126, 36, 76, 53].contains(event.keyCode)
        if editing, cardCommand || cardNavigation {
            guard panel.makeFirstResponder(panel.contentView) else { return true }
            editing = false
        }
        if flags.contains(.command) {
            if event.charactersIgnoringModifiers == "n", modifiers == .command || modifiers == [.command, .shift] {
                if modifiers.contains(.shift) { state.boardEditor = Pinboard(name: "") }
                else { state.textEditor = TextEditRequest() }
                return true
            }
            if modifiers == .command, [123, 124].contains(event.keyCode) {
                panel.makeFirstResponder(panel.contentView)
                state.cycleScope(by: event.keyCode == 123 ? -1 : 1)
                return true
            }
            if modifiers == .command, let index = quickIndex {
                if !event.isARepeat, !state.isSearching, !state.isCopying, state.filteredEntries.indices.contains(index) {
                    let entry = state.filteredEntries[index]
                    state.selectedID = entry.id
                    state.paste(entry)
                }
                return true
            }
            if !editing, [51, 117].contains(event.keyCode),
               flags.intersection([.command, .shift, .control, .option]) == .command {
                if !event.isARepeat, !state.isSearching, !state.isCopying, let entry = state.selectedEntry {
                    state.remove(entry)
                }
                return true
            }
            if event.charactersIgnoringModifiers == "f" { focusSearch(); return true }
            if !editing, event.charactersIgnoringModifiers == "c", !state.isSearching,
               flags.intersection([.command, .shift, .control, .option]) == .command,
               let entry = state.selectedEntry {
                let generation = animationGeneration
                state.copy(entry, onSuccess: { [weak self] in
                    guard let self, self.panel.isVisible, generation == self.animationGeneration else { return }
                    self.hide()
                })
                return true
            }
            return false
        }
        if flags.contains(.control) || flags.contains(.option) { return false }
        switch event.keyCode {
        case 53: hide(); return true
        case 125, 126: return !editing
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
            window.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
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
