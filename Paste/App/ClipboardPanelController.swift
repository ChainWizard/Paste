import AppKit
import SwiftUI
import QuartzCore
import Combine

final class ClipboardPanel: NSPanel {
    var allowsKeyboardFocus = true
    override var canBecomeKey: Bool { allowsKeyboardFocus }
    override var canBecomeMain: Bool { false }
    var handleKey: ((NSEvent) -> Bool)?
    var handleScroll: ((NSEvent) -> Bool)?
    var onPointerDown: ((NSEvent) -> Void)?
    private(set) var focusRevision: UInt = 0
    override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
        let accepted = super.makeFirstResponder(responder)
        if accepted { focusRevision &+= 1 }
        return accepted
    }
    override func sendEvent(_ event: NSEvent) {
        if event.type == .scrollWheel, handleScroll?(event) == true { return }
        if event.type == .flagsChanged { onModifiersChanged?(event.modifierFlags) }
        if event.type == .keyDown, handleKey?(event) == true { return }
        let focusBeforeDispatch = focusRevision
        super.sendEvent(event)
        finishPointerEvent(event, focusBeforeDispatch: focusBeforeDispatch)
    }
    func finishPointerEvent(_ event: NSEvent, focusBeforeDispatch: UInt) {
        // A search button may focus an editor while AppKit dispatches the click.
        // That same click must not immediately dismiss the newly focused input.
        guard event.type == .leftMouseDown, focusRevision == focusBeforeDispatch else { return }
        onPointerDown?(event)
    }
    var onModifiersChanged: ((NSEvent.ModifierFlags) -> Void)?
    var onEscape: (() -> Void)?
    override func cancelOperation(_ sender: Any?) { onEscape?() }
}

final class PanelContainerView: NSView {
    var placement: PanelPlacement = .bottom { didSet { needsLayout = true } }
    override var acceptsFirstResponder: Bool { true }
    override func layout() {
        super.layout()
        guard let surface = subviews.first else { return }
        surface.frame = NSRect(x: 8, y: placement == .bottom ? 8 : 0,
                               width: max(0, bounds.width - 16), height: max(0, bounds.height - 8))
    }
}

/// Keep glass in the AppKit hierarchy; the content must use NSGlassEffectView.contentView.
/// A separate wrapper lets the whole surface slide without animating the glass's internal layers.
final class PanelBackdropView: NSView {
    let effectView: NSView
    var placement: PanelPlacement = .bottom { didSet { updateFallbackCorners() } }

    init(contentView: NSView) {
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView(frame: .zero)
            glass.style = .regular
            glass.cornerRadius = 18
            glass.tintColor = nil
            glass.contentView = contentView
            effectView = glass
        } else {
            let blur = NSVisualEffectView(frame: .zero)
            blur.material = .underWindowBackground
            blur.blendingMode = .behindWindow
            blur.state = .active
            blur.wantsLayer = true
            blur.layer?.masksToBounds = true
            blur.layer?.cornerRadius = 18
            blur.addSubview(contentView)
            effectView = blur
        }
        super.init(frame: .zero)
        wantsLayer = true
        contentView.autoresizingMask = [.width, .height]
        effectView.autoresizingMask = [.width, .height]
        addSubview(effectView)
        updateFallbackCorners()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func updateFallbackCorners() {
        // Native Liquid Glass owns its rounded edges and highlights. Do not clip or draw over them.
        guard let blur = effectView as? NSVisualEffectView else { return }
        blur.layer?.maskedCorners = placement == .bottom ? [.layerMinXMaxYCorner, .layerMaxXMaxYCorner] : [.layerMinXMinYCorner, .layerMaxXMinYCorner]
    }
}

enum PanelGeometry {
    static func area(screen: NSRect, visible: NSRect, placement: PanelPlacement) -> NSRect {
        // Cover the Dock, but keep the menu bar accessible when attached to the top.
        placement == .bottom ? screen : NSRect(x: screen.minX, y: screen.minY, width: screen.width, height: visible.maxY - screen.minY)
    }
    static func frame(in area: NSRect, placement: PanelPlacement) -> NSRect {
        let height = min(332, max(0, area.height))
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
    private var localClickMonitor: Any?
    private var globalClickMonitor: Any?
    private var menuObservers: [NSObjectProtocol] = []
    private var trackingMenus = 0
    private(set) var isMonitoringOutsideClicks = false
    var isStatusItemWindow: ((NSWindow?) -> Bool)?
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
        panel.title = L("Paste 剪贴板")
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
            close: { [weak self] in self?.hide() }, focusSearch: { [weak self] in self?.focusSearch() }, searchReady: { [weak self] in self?.searchField = $0 }))
        hosting.sizingOptions = []
        hosting.wantsLayer = true
        let backdrop = PanelBackdropView(contentView: hosting)
        backdrop.autoresizingMask = []
        slidingView = backdrop
        hosting.autoresizingMask = [.width, .height]
        container.addSubview(backdrop)
        panel.contentView = container
        panel.initialFirstResponder = container
        panel.handleKey = { [weak self] in self?.handleKey($0) ?? false }
        panel.handleScroll = { [weak self] in self?.handleScroll($0) ?? false }
        panel.onPointerDown = { [weak self] in self?.handlePanelClick($0) }
        panel.onModifiersChanged = { [weak state] flags in
            guard let state else { return }
            state.showQuickNumbers = flags.contains(state.quickPasteModifier.flags)
        }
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
        (panel.contentView as? PanelContainerView)?.placement = placement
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
        if panel.allowsKeyboardFocus { startOutsideClickMonitoring() }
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
        state.commitBoardEditing()
        stopOutsideClickMonitoring()
        state.searchExpanded = false
        state.searchFocused = false
        state.showQuickNumbers = false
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
    private func startOutsideClickMonitoring() {
        guard !isMonitoringOutsideClicks else { return }
        isMonitoringOutsideClicks = true
        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        localClickMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            self?.handleOutsideClick(at: NSEvent.mouseLocation, eventWindow: event.window)
            return event // Never consume the click intended for another window.
        }
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] _ in
            self?.handleOutsideClick(at: NSEvent.mouseLocation)
        }
        for (name, delta) in [(NSMenu.didBeginTrackingNotification, 1), (NSMenu.didEndTrackingNotification, -1)] {
            menuObservers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.trackingMenus = max(0, (self?.trackingMenus ?? 0) + delta) }
            })
        }
    }

    private func stopOutsideClickMonitoring() {
        if let localClickMonitor { NSEvent.removeMonitor(localClickMonitor) }
        if let globalClickMonitor { NSEvent.removeMonitor(globalClickMonitor) }
        localClickMonitor = nil; globalClickMonitor = nil
        menuObservers.forEach(NotificationCenter.default.removeObserver)
        menuObservers.removeAll(); trackingMenus = 0; isMonitoringOutsideClicks = false
    }

    func handlePanelClick(_ event: NSEvent) {
        guard event.window === panel, panel.isVisible, !isHiding, panel.attachedSheet == nil,
              state.textEditor == nil, state.smartBoardEditor == nil, state.renameEntry == nil,
              state.clearRequest == nil, state.boardRemoval == nil,
              let editor = panel.firstResponder as? NSTextView, editor.isFieldEditor,
              let root = panel.contentView else { return }
        // Glass-hosted SwiftUI hit testing may return the hosting view rather than
        // the native field editor; protect the editor's actual bounds explicitly.
        if editor.bounds.contains(editor.convert(event.locationInWindow, from: nil)) { return }
        var hit = root.hitTest(root.convert(event.locationInWindow, from: nil))
        while let view = hit {
            // Clicking or selecting within either native input must retain its editor.
            if view is NSTextField || view is NSTextView { return }
            hit = view.superview
        }
        // Run after the click reaches its control, so collapsing an empty search
        // cannot move a toolbar button out from under the pointer.
        // AppKit commits marked text and sends end-editing when focus changes.
        // Inline board names save through their delegate; search text is kept intact.
        guard panel.makeFirstResponder(root) else { return }
        state.searchFocused = false
        if state.query.isEmpty { state.searchExpanded = false }
    }

    func handleOutsideClick(at location: NSPoint, eventWindow: NSWindow? = nil) {
        // The status button handles its own toggle/menu; do not hide on mouse-down
        // before its mouse-up action runs, which would reopen the panel.
        if isStatusItemWindow?(eventWindow) == true { return }
        guard panel.isVisible, !isHiding, trackingMenus == 0,
              panel.attachedSheet == nil, state.textEditor == nil, state.smartBoardEditor == nil,
              state.renameEntry == nil, state.boardRemoval == nil, state.clearRequest == nil else { return }
        if let eventWindow {
            var owner: NSWindow? = eventWindow
            while let current = owner {
                if current === panel || current === previewWindow { return }
                owner = current.parent ?? current.sheetParent
            }
        }
        if panel.frame.contains(location) { return }
        if let previewWindow, previewWindow.isVisible, previewWindow.frame.contains(location) { return }
        hide()
    }

    func handleScroll(_ event: NSEvent, at location: NSPoint? = nil) -> Bool {
        // Only translate a discrete vertical mouse wheel over the card strip.
        // Precise trackpad/Magic Mouse gestures and horizontal wheels keep native handling.
        guard event.type == .scrollWheel, !event.hasPreciseScrollingDeltas,
              abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX),
              event.modifierFlags.intersection([.command, .option, .control]).isEmpty,
              panel.isVisible, !isHiding, trackingMenus == 0, panel.attachedSheet == nil,
              let root = panel.contentView else { return false }
        let windowPoint = location ?? event.locationInWindow
        let point = root.superview?.convert(windowPoint, from: nil) ?? windowPoint
        var hit = root.hitTest(point)
        while let view = hit {
            if let scroll = view as? NSScrollView {
                guard scroll.identifier?.rawValue == "Paste.cardStrip", let document = scroll.documentView,
                      document.bounds.width > scroll.contentView.bounds.width else { return false }
                let clip = scroll.contentView
                var target = clip.bounds
                // Line-based wheel deltas need point scaling. NSEvent already applies
                // the user's natural-scroll direction; do not invert it a second time.
                target.origin.x -= event.scrollingDeltaY * 32
                clip.scroll(to: clip.constrainBoundsRect(target).origin)
                scroll.reflectScrolledClipView(clip)
                return true
            }
            hit = view.superview
        }
        return false
    }

    func handleKey(_ event: NSEvent) -> Bool {
        if state.boardEditor != nil {
            if event.keyCode == 53, (panel.firstResponder as? NSTextView)?.hasMarkedText() != true {
                state.boardEditor = nil
                panel.makeFirstResponder(panel.contentView)
                return true
            }
            return false // Keep editing, navigation and IME input inside the inline title field.
        }
        guard state.clearRequest == nil, state.boardEditor == nil, state.textEditor == nil, state.smartBoardEditor == nil, state.renameEntry == nil, state.boardRemoval == nil else { return false }
        let editor = panel.firstResponder as? NSTextView
        if editor?.hasMarkedText() == true { return false }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        var editing = editor?.isFieldEditor == true
        let modifiers = flags.intersection([.command, .shift, .control, .option])
        let digitKeyCodes: [UInt16: Int] = [18: 0, 19: 1, 20: 2, 21: 3, 23: 4, 22: 5, 26: 6, 28: 7, 25: 8,
                                                  83: 0, 84: 1, 85: 2, 86: 3, 87: 4, 88: 5, 89: 6, 91: 7, 92: 8]
        let quickIndex = digitKeyCodes[event.keyCode]
        let quickFlags = state.quickPasteModifier.flags
        let plainFlags = state.plainTextModifier.flags
        let quickPaste = quickIndex != nil && (modifiers == quickFlags || modifiers == quickFlags.union(plainFlags))
        let nextBoardCommand = state.matchesPanelShortcut(.nextBoard, event: event)
        let previousBoardCommand = state.matchesPanelShortcut(.previousBoard, event: event)
        let boardCommand = nextBoardCommand || previousBoardCommand
        let favoriteCommand = state.matchesPanelShortcut(.favorite, event: event)
        let searchCommand = state.matchesPanelShortcut(.search, event: event)
        let copyCommand = state.matchesPanelShortcut(.copy, event: event)
        let deleteCommand = state.matchesPanelShortcut(.delete, event: event)
        let newTextCommand = state.matchesPanelShortcut(.newText, event: event)
        let newBoardCommand = state.matchesPanelShortcut(.newBoard, event: event)
        let plainReturn = modifiers == plainFlags && [36, 76].contains(event.keyCode)
        let cardCommand = quickPaste || boardCommand || favoriteCommand || copyCommand || deleteCommand
        let cardNavigation = plainReturn || (modifiers.isEmpty && [123, 124, 125, 126, 36, 76, 53].contains(event.keyCode))
        if editing, cardCommand || cardNavigation {
            guard panel.makeFirstResponder(panel.contentView) else { return true }
            editing = false
            state.searchFocused = false
            if state.query.isEmpty { state.searchExpanded = false }
        }
        if quickPaste, let index = quickIndex {
            if !event.isARepeat, !state.isSearching, !state.isCopying, state.filteredEntries.indices.contains(index) {
                let entry = state.filteredEntries[index]; state.selectedID = entry.id
                copyAndHide(entry, plainText: modifiers.contains(plainFlags))
            }
            return true
        }
        if boardCommand {
            state.cycleScope(by: nextBoardCommand ? 1 : -1)
            return true
        }
        if searchCommand {
            if !event.isARepeat { toggleSearch() }
            return true
        }
        if newBoardCommand {
            if !event.isARepeat { state.beginBoardCreation() }
            return true
        }
        if newTextCommand {
            if !event.isARepeat { state.textEditor = TextEditRequest() }
            return true
        }
        if favoriteCommand {
            if !event.isARepeat, !state.isSearching, !state.isCopying, let entry = state.selectedEntry {
                state.toggleFavorite(entry, feedback: true)
            }
            return true
        }
        if deleteCommand {
            if !event.isARepeat, !state.isSearching, !state.isCopying, let entry = state.selectedEntry {
                state.remove(entry)
            }
            return true
        }
        if copyCommand {
            if !state.isSearching, let entry = state.selectedEntry {
                copyAndHide(entry)
            }
            return true
        }
        if flags.contains(.command) { return false }
        if (flags.contains(.control) || flags.contains(.option)) && !plainReturn { return false }
        switch event.keyCode {
        case 53: hide(); return true
        case 125, 126: return !editing
        case 123 where !editing: state.moveSelection(by: L10n.selectionOffset(forPhysicalOffset: -1)); return true
        case 124 where !editing: state.moveSelection(by: L10n.selectionOffset(forPhysicalOffset: 1)); return true
        case 49 where !editing: state.previewSelected(); return true
        case 36, 76:
            if !state.isSearching, let entry = state.selectedEntry { state.paste(entry, plainText: plainReturn) }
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

    private func copyAndHide(_ entry: ClipboardEntry, plainText: Bool = false) {
        let generation = animationGeneration
        state.copy(entry, plainText: plainText, onSuccess: { [weak self] in
            guard let self, self.panel.isVisible, generation == self.animationGeneration else { return }
            self.hide(animated: false)
        })
    }

    func toggleSearch() {
        let isEditingSearch = (panel.firstResponder as? NSTextView)?.isFieldEditor == true
        if state.searchExpanded || state.searchFocused || !state.query.isEmpty || isEditingSearch {
            cancelSearch()
        } else {
            focusSearch()
        }
    }

    func cancelSearch() {
        if let editor = searchField?.currentEditor() {
            editor.string = ""
        }
        if (panel.firstResponder as? NSTextView)?.isFieldEditor == true {
            _ = panel.makeFirstResponder(panel.contentView)
        }
        searchField?.stringValue = ""
        state.query = ""
        state.searchFocused = false
        state.searchExpanded = false
    }

    func focusSearch() {
        state.searchExpanded = true
        state.searchFocused = true
        panel.contentView?.layoutSubtreeIfNeeded()
        guard let searchField else { return }
        if let editor = searchField.currentEditor(), panel.firstResponder === editor { return }
        panel.makeFirstResponder(searchField)
    }

    private func showPreview() {
        if previewWindow == nil {
            let window = ClipboardPanel(contentRect: .zero, styleMask: [.titled, .closable, .resizable, .nonactivatingPanel], backing: .buffered, defer: false)
            window.allowsKeyboardFocus = panel.allowsKeyboardFocus
            window.ignoresMouseEvents = panel.ignoresMouseEvents
            window.title = L("内容预览")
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
