import AppKit
import SwiftUI
import Carbon

/// Opt-in fixture verification. Uses an isolated store and never reads the user's pasteboard.
@MainActor
enum NativeUITest {
    static func run(state: AppState, controller: ClipboardPanelController, output: URL) async throws {
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let source = CaptureSource(name: "设计示例", bundleID: "test.fixture")
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("PasteFixture-\(UUID()).txt")
        try Data("示例文件".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 900, pixelsHigh: 600, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSColor(calibratedRed: 0.89, green: 0.91, blue: 0.87, alpha: 1).setFill()
        NSRect(x: 0, y: 0, width: 900, height: 600).fill()
        NSColor(calibratedRed: 0.39, green: 0.49, blue: 0.42, alpha: 1).setFill()
        NSBezierPath(ovalIn: NSRect(x: 250, y: 100, width: 400, height: 400)).fill()
        NSGraphicsContext.restoreGraphicsState()
        let png = bitmap.representation(using: .png, properties: [:])!
        let captures: [CapturedContent] = [
            .text("保持简单，让常用内容随时回到手边。\n\n" + String(repeating: "完整内容可以选择与搜索，中文 English 都可保留。\n", count: 1000)),
            .files([file.path, "/tmp/PasteFixtureMissing.pdf"]), .image(png),
            .text("https://developer.apple.com/documentation/swiftui"),
            .text("下一个想法\n减少不必要的操作，让注意力回到工作本身。")
        ]
        state.start()
        await state.waitForPendingOperations()
        let fixtureSources = [source, CaptureSource(name: "访达", bundleID: "com.apple.finder"), CaptureSource(name: "访达", bundleID: "com.apple.finder"), CaptureSource(name: "Safari", bundleID: "com.apple.Safari"), CaptureSource(name: "Code", bundleID: "com.microsoft.VSCode")]
        for (index, capture) in captures.enumerated() {
            var sample = ClipboardCapture(content: capture, source: fixtureSources[index])
            if index == 4, case .text(let text) = capture {
                let rich = NSAttributedString(string: text, attributes: [.font: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular), .foregroundColor: NSColor(white: 0.85, alpha: 1), .backgroundColor: NSColor(white: 0.10, alpha: 1)])
                sample.richTextData = try rich.data(from: NSRange(location: 0, length: rich.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf, .backgroundColor: NSColor(white: 0.10, alpha: 1)])
            }
            state.receive(sample)
        }
        await state.waitForPendingOperations()
        if CommandLine.arguments.contains("--interactive-fixture") {
            // Explicit desktop acceptance mode, still using the isolated fixture store.
            controller.show(animated: false)
            while !Task.isCancelled { try await Task.sleep(for: .seconds(1)) }
            return
        }
        var failures: [String] = []
        func expect(_ value: Bool, _ name: String) { if !value { failures.append(name) } }
        expect(state.entries.count == 5, "fixture capture")
        if let index = CommandLine.arguments.firstIndex(of: "--expected-language"), index + 1 < CommandLine.arguments.count {
            expect(L10n.language == CommandLine.arguments[index + 1], "system preferred language resolved")
        }
        for language in L10n.supported { expect(L10n.bundle(for: language) != nil, "packaged language resource: \(language)") }
        expect(L10n.string("搜索") != "搜索" || L10n.language == "zh-Hans", "search label is translated")
        let environment = SystemPasteEnvironment(onWrite: {})
        let original = PasteTarget(NSRunningApplication.current)
        print("Native process identity: pid=\(original.pid), ownPID=\(environment.ownPID), frontmost=\(String(describing: environment.frontmostPID))")
        fflush(stdout)
        expect(environment.isRunning(original), "own application identity")
        var changed = original; changed.launchDate = Date(timeIntervalSince1970: 1)
        expect(!environment.isRunning(changed), "reject reused launch identity")
        changed = original; changed.bundleID = "test.wrong-identity"
        expect(!environment.isRunning(changed), "reject wrong bundle identity")
        let defaultsDomain = "PasteShortcutFixture.\(UUID())"
        let preferences = UserDefaults(suiteName: defaultsDomain)!
        defer { UserDefaults.standard.removePersistentDomain(forName: defaultsDomain) }
        let firstShortcut = KeyboardShortcut(keyCode: 80, modifiers: UInt32(cmdKey | controlKey | optionKey | shiftKey), keyLabel: "F19")
        let secondShortcut = KeyboardShortcut(keyCode: 90, modifiers: firstShortcut.modifiers, keyLabel: "F20")
        preferences.set(try JSONEncoder().encode(firstShortcut), forKey: "globalShortcut")
        let shortcutState = AppState(observesClipboard: false, defaults: preferences)
        shortcutState.installGlobalShortcut(action: {})
        expect(shortcutState.shortcutRegistered, "saved shortcut registers")
        shortcutState.setShortcut(secondShortcut)
        let restored = AppState(observesClipboard: false, defaults: preferences)
        expect(shortcutState.shortcutRegistered && restored.shortcut == secondShortcut, "shortcut change persists")
        shortcutState.setShortcutRecording(true); shortcutState.setShortcutRecording(false)
        expect(shortcutState.shortcutRegistered, "shortcut recording cancellation resumes registration")
        shortcutState.stopGlobalShortcut()
        controller.panel.allowsKeyboardFocus = false
        controller.panel.ignoresMouseEvents = true
        controller.show(animated: false)
        state.pasteTarget = PasteTarget(pid: -1, name: "示例编辑器")
        let panel = controller.panel
        let originalFrame = panel.frame
        let originalAppearance = NSApp.appearance
        defer { NSApp.appearance = originalAppearance }
        for (name, appearance, width) in [("panel-light", NSAppearance.Name.aqua, 1100.0), ("panel-dark", .darkAqua, 1100.0), ("panel-compact", .aqua, 640.0), ("panel-narrow", .aqua, 420.0)] {
            NSApp.appearance = NSAppearance(named: appearance)
            panel.setFrame(NSRect(x: originalFrame.minX, y: originalFrame.minY, width: width, height: 332), display: true)
            try await Task.sleep(for: .milliseconds(250))
            try render(panel, to: output.appendingPathComponent("\(name).png"))
            if name == "panel-light" {
                state.searchExpanded = true; state.searchFocused = true
                try await Task.sleep(for: .milliseconds(100))
                try render(panel, to: output.appendingPathComponent("panel-search-expanded.png"))
                state.searchExpanded = false; state.searchFocused = false
            }
            expect(panel.contentView?.bounds.width == CGFloat(width), "\(name) frame")
        }
        state.beginBoardCreation()
        expect(state.boardEditor?.name == L("未命名") && panel.attachedSheet == nil, "new board uses inline untitled draft without a sheet")
        try await Task.sleep(for: .milliseconds(100))
        try render(panel, to: output.appendingPathComponent("panel-inline-board.png"))
        let cancelBoard = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber, context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53)!
        expect(controller.handleKey(cancelBoard) && state.boardEditor == nil && state.pinboards.isEmpty, "escape cancels inline creation without saving a board")
        state.beginBoardCreation()
        state.boardEditor?.name = "  内联中文标题  "
        state.commitBoardEditing(); await state.waitForPendingOperations()
        let inlineBoard = state.pinboards.first!
        expect(inlineBoard.name == "内联中文标题" && state.selectedPinboardID == inlineBoard.id && state.boardEditor == nil, "inline board title is trimmed persisted and selected")
        state.removePinboard(inlineBoard); await state.waitForPendingOperations()
        let boardFixture = Pinboard(name: "常用片段", color: "purple")
        state.savePinboard(boardFixture); await state.waitForPendingOperations()
        expect(state.selectedPinboardID == boardFixture.id && state.filteredEntries.isEmpty, "new board selects empty scope")
        let fixtureEntry = state.entries.first!
        state.pin(fixtureEntry, to: boardFixture); await state.waitForPendingOperations()
        expect(state.filteredEntries.map(\.id) == [fixtureEntry.id], "pinned card appears in board")
        let draft = TextEditRequest(text: "新建片段")
        state.saveText(draft, text: draft.text); await state.waitForPendingOperations()
        let newText = state.entries.first(where: { $0.text == draft.text })!
        expect(state.filteredEntries.contains { $0.id == newText.id }, "new text saves into selected board")
        state.saveText(TextEditRequest(entryID: newText.id), text: "修改后的片段")
        await state.waitForPendingOperations()
        expect(state.entries.first { $0.id == newText.id }?.text == "修改后的片段", "text editor preserves entry identity")
        state.rename(newText, title: "命名测试"); await state.waitForPendingOperations()
        state.query = "命名测试"
        try await Task.sleep(for: .milliseconds(300))
        expect(state.filteredEntries.first?.id == newText.id, "search includes custom title")
        state.query = ""
        let dropped = state.acceptCardDrop([NSItemProvider(object: newText.id.uuidString as NSString)], to: boardFixture, before: fixtureEntry.id)
        try await Task.sleep(for: .milliseconds(200)); await state.waitForPendingOperations()
        expect(dropped && state.filteredEntries.first?.id == newText.id, "drop reorders pinned cards")
        panel.setFrame(NSRect(x: originalFrame.minX, y: originalFrame.minY, width: 1100, height: 332), display: true)
        try await Task.sleep(for: .milliseconds(150))
        try render(panel, to: output.appendingPathComponent("panel-pinboard.png"))
        state.sourceFilter = "not-an-app"
        expect(state.filteredEntries.isEmpty, "source filter composes with board scope")
        state.sourceFilter = nil; state.dateFilter = "yesterday"
        expect(state.filteredEntries.isEmpty, "date filter composes with board scope")
        state.dateFilter = "anyTime"
        state.cycleScope(by: 1)
        expect(state.selectedPinboardID == nil, "keyboard scope cycling wraps to history")
        state.removePinboard(boardFixture); await state.waitForPendingOperations()
        expect(state.entries.contains { $0.id == newText.id } && state.pinboards.isEmpty, "deleting board keeps clipboard items")
        state.remove(newText); await state.waitForPendingOperations(); state.beginBrowsing()
        if let scroll = panel.contentView.flatMap({ cardScrollView(in: $0) }) {
            let previousStyle = scroll.scrollerStyle
            scroll.scrollerStyle = .legacy
            scroll.hasHorizontalScroller = true
            scroll.hasVerticalScroller = true
            try await Task.sleep(for: .milliseconds(150))
            expect(!scroll.hasHorizontalScroller && !scroll.hasVerticalScroller, "legacy scrollers stay disabled with overflowing cards")
            try render(panel, to: output.appendingPathComponent("panel-legacy-no-scrollbar.png"))
            let origin = scroll.contentView.bounds.origin
            scroll.contentView.scroll(to: NSPoint(x: origin.x + 120, y: origin.y))
            scroll.reflectScrolledClipView(scroll.contentView)
            expect(scroll.contentView.bounds.minX > origin.x, "horizontal content still scrolls without an indicator")
            let pointer = scroll.convert(NSPoint(x: scroll.bounds.midX, y: scroll.bounds.midY), to: nil)
            func wheel(_ y: Int32, x: Int32 = 0, precise: Bool = false) -> NSEvent {
                let cg = CGEvent(scrollWheelEvent2Source: nil, units: precise ? .pixel : .line, wheelCount: 2, wheel1: y, wheel2: x, wheel3: 0)!
                cg.flags = []
                cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: precise ? 1 : 0)
                return NSEvent(cgEvent: cg)!
            }
            let selectionBeforeWheel = state.selectedID
            // RTL starts at the right edge. Begin in the middle so both directions
            // can move; edge clamping has its own assertions below.
            if let document = scroll.documentView {
                let middle = document.bounds.minX + (document.bounds.width - scroll.contentView.bounds.width) / 2
                scroll.contentView.scroll(to: NSPoint(x: middle, y: origin.y))
                scroll.reflectScrolledClipView(scroll.contentView)
            }
            let startX = scroll.contentView.bounds.minX
            expect(controller.handleScroll(wheel(-3), at: pointer) && scroll.contentView.bounds.minX > startX, "vertical mouse wheel moves cards right")
            let rightX = scroll.contentView.bounds.minX
            expect(controller.handleScroll(wheel(3), at: pointer) && scroll.contentView.bounds.minX < rightX, "reverse mouse wheel moves cards left")
            let beforePrecise = scroll.contentView.bounds.origin
            expect(!controller.handleScroll(wheel(-20, precise: true), at: pointer) && scroll.contentView.bounds.origin == beforePrecise, "precise trackpad scrolling remains native")
            expect(!controller.handleScroll(wheel(0, x: -3), at: pointer), "horizontal mouse wheel remains native")
            let modifiedCG = wheel(-3).cgEvent!; modifiedCG.flags = .maskControl
            expect(!controller.handleScroll(NSEvent(cgEvent: modifiedCG)!, at: pointer), "control wheel is preserved for system gestures")
            expect(controller.handleScroll(wheel(-10000), at: pointer) && abs(scroll.contentView.bounds.maxX - (scroll.documentView?.bounds.maxX ?? 0)) < 1, "mouse wheel clamps at trailing edge")
            expect(controller.handleScroll(wheel(10000), at: pointer) && abs(scroll.contentView.bounds.minX - (scroll.documentView?.bounds.minX ?? 0)) < 1, "mouse wheel clamps at leading edge")
            expect(!controller.handleScroll(wheel(-3), at: NSPoint(x: 30, y: panel.contentView!.bounds.height - 25)), "wheel outside cards does not move card strip")
            expect(state.selectedID == selectionBeforeWheel && panel.isVisible, "wheel browsing preserves selection and panel visibility")
            scroll.contentView.scroll(to: origin)
            scroll.scrollerStyle = .overlay
            scroll.hasHorizontalScroller = true
            state.isPaused.toggle(); state.isPaused.toggle()
            try await Task.sleep(for: .milliseconds(150))
            expect(!scroll.hasHorizontalScroller && !scroll.hasVerticalScroller, "overlay indicators remain disabled after view updates")
            scroll.scrollerStyle = previousStyle
        } else { failures.append("native card scroll view missing") }
        panel.setFrame(originalFrame, display: true)
        NSApp.appearance = NSAppearance(named: .aqua)
        print("Keyboard fixture: firstResponder=\(String(describing: panel.firstResponder.map { type(of: $0) })), filteredCount=\(state.filteredEntries.count), queryEmpty=\(state.query.isEmpty)")
        fflush(stdout)
        state.selectedID = state.filteredEntries.first?.id
        let before = state.selectedID
        let right = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: L10n.isRTL ? 123 : 124)!
        expect(controller.handleKey(right), "right handled")
        expect(state.selectedID != before, "right selects next")
        let selected = state.selectedID
        state.previewSelected()
        try await Task.sleep(for: .milliseconds(200))
        expect(controller.previewWindow?.isVisible == true, "preview opens")
        let previewText = controller.previewWindow?.contentView.flatMap { textView(in: $0)?.string }
        expect(previewText == state.selectedEntry?.text && previewText?.isEmpty == false, "first preview renders selected text")
        if let window = controller.previewWindow { try render(window, to: output.appendingPathComponent("preview-first-open.png")) }
        state.previewID = nil
        expect(controller.previewWindow?.isVisible == false && state.selectedID == selected, "preview closes preserving selection")
        for kind in ContentKind.allCases {
            state.previewID = state.entries.filter { $0.kind == kind }.max(by: { $0.byteCount < $1.byteCount })?.id
            try await Task.sleep(for: .milliseconds(350))
            if let window = controller.previewWindow { try render(window, to: output.appendingPathComponent("preview-\(kind.rawValue).png")) }
        }
        state.previewID = nil
        expect(state.cloudSync.enabled, "iCloud preference defaults on in isolated fixtures")
        expect(state.cloudSync.status == .problem(.configuration) && !state.cloudSync.canOperate, "unsigned fixture reports configuration required without cloud access")
        for (section, name) in [("general", "settings-general"), ("privacy", "settings-privacy"), ("shortcuts", "settings-keyboard")] {
            let settings = NativeTestWindow(contentRect: NSRect(origin: .zero, size: SettingsView.size), styleMask: [.titled], backing: .buffered, defer: false)
            settings.isReleasedWhenClosed = false
            settings.contentView = NSHostingView(rootView: SettingsView(state: state, section: section))
            settings.center(); settings.orderFront(nil)
            try await Task.sleep(for: .milliseconds(200))
            try render(settings, to: output.appendingPathComponent("\(name).png"))
            if let scroll = scrollView(in: settings.contentView!) {
                let document = scroll.documentView!
                let destination = document.isFlipped ? max(0, document.bounds.height - scroll.contentView.bounds.height) : 0
                scroll.contentView.scroll(to: NSPoint(x: 0, y: destination)); scroll.reflectScrolledClipView(scroll.contentView)
                try await Task.sleep(for: .milliseconds(100))
                try render(settings, to: output.appendingPathComponent("\(name)-bottom.png"))
            }
            settings.close()
        }
        var didFinishGuide = false
        let flow = OnboardingFlow(state: state, finish: { didFinishGuide = true })
        flow.advance()
        expect(flow.step == .setup && !didFinishGuide, "welcome advances to setup without completion")
        flow.retentionDays = 7
        flow.advance()
        await state.waitForPendingOperations()
        try await Task.sleep(for: .milliseconds(80))
        expect(flow.step == .permission && state.policy.retentionDays == 7 && !flow.saving, "onboarding saves retention before advancing")
        flow.advance()
        expect(flow.step == .ready && !didFinishGuide, "permission can be skipped without completing onboarding")
        flow.advance()
        expect(didFinishGuide, "final onboarding action completes the flow")
        for step in OnboardingFlow.Step.allCases {
            flow.step = step
            let guide = NativeTestWindow(contentRect: NSRect(origin: .zero, size: OnboardingView.size), styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
            guide.isReleasedWhenClosed = false
            guide.titleVisibility = .hidden
            guide.titlebarAppearsTransparent = true
            let guideContent = NSHostingView(rootView: OnboardingView(state: state, flow: flow))
            guideContent.safeAreaRegions = []
            guide.contentView = guideContent
            guide.center(); guide.orderFront(nil)
            try await Task.sleep(for: .milliseconds(200))
            try render(guide, to: output.appendingPathComponent("onboarding-\(step.rawValue + 1).png"))
            guide.close()
        }
        state.applyPolicy(HistoryPolicy())
        await state.waitForPendingOperations()
        panel.makeKeyAndOrderFront(nil)
        state.clearRequest = ClearHistoryRequest(includeFavorites: true)
        try await Task.sleep(for: .milliseconds(200))
        expect(panel.attachedSheet != nil, "clear requires confirmation sheet")
        state.clearRequest = nil
        try await Task.sleep(for: .milliseconds(200))
        expect(state.entries.count == 5, "cancel clear preserves entries")
        state.query = "完整 English"
        for _ in 0..<100 { if !state.isSearching { break }; try await Task.sleep(for: .milliseconds(20)) }
        expect(state.filteredEntries.count == 1 && state.filteredEntries.first?.kind == .text, "multi-token search")
        state.query = "not-found"
        try await Task.sleep(for: .milliseconds(300))
        expect(state.filteredEntries.isEmpty, "search empty")
        try render(panel, to: output.appendingPathComponent("empty-search.png"))
        state.query = ""; state.contentFilter = "image"
        expect(state.filteredEntries.count == 1 && state.filteredEntries.first?.kind == .image, "kind filter")
        if let item = state.selectedEntry { state.toggleFavorite(item) }
        await state.waitForPendingOperations()
        state.favoritesOnly = true; state.contentFilter = "all"
        expect(state.filteredEntries.count == 1 && state.filteredEntries[0].isFavorite, "favorite filter")
        state.clear(includeFavorites: false)
        await state.waitForPendingOperations()
        expect(state.entries.count == 1 && state.entries[0].isFavorite, "clear protects favorites")
        state.clear(includeFavorites: true)
        await state.waitForPendingOperations()
        expect(state.entries.isEmpty, "clear all")
        state.favoritesOnly = false; state.isPaused = true
        try await Task.sleep(for: .milliseconds(100))
        try render(panel, to: output.appendingPathComponent("empty-paused.png"))
        controller.hide(animated: false)
        failures += try await checkBoardStrip(output: output)
        failures += try await checkRecognition(output: output)
        failures += try await NativeSettingsTest.run()
        failures += try await checkPanelInteractions(output: output)
        let report: [String: Any] = ["passed": failures.isEmpty, "failures": failures, "fixtureOnly": true, "checks": 162, "language": L10n.language, "rightToLeft": L10n.isRTL, "screens": NSScreen.screens.count, "accessibilityGranted": state.accessibilityGranted]
        let data = try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: output.appendingPathComponent("verification.json"))
        print(String(data: data, encoding: .utf8)!)
        if !failures.isEmpty { throw NSError(domain: "NativeUITest", code: 1, userInfo: [NSLocalizedDescriptionKey: failures.joined(separator: ", ")]) }
    }

    private static func checkBoardStrip(output: URL) async throws -> [String] {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("PasteBoardStrip-\(UUID())")
        let domain = "PasteBoardStrip.\(UUID())"
        let defaults = UserDefaults(suiteName: domain)!
        defer { try? FileManager.default.removeItem(at: directory) }
        let state = AppState(directory: directory, observesClipboard: false, defaults: defaults, allowsSystemChanges: false)
        state.start(); await state.waitForPendingOperations()
        let controller = ClipboardPanelController(state: state, openSettings: {})
        controller.panel.allowsKeyboardFocus = false; controller.panel.ignoresMouseEvents = true
        controller.show(animated: false)
        defer { controller.hide(animated: false); defaults.removePersistentDomain(forName: domain) }
        controller.panel.setContentSize(NSSize(width: 1100, height: 332))
        for board in [Pinboard(name: "test"), Pinboard(name: L("未命名"), color: "red")] { state.savePinboard(board); await state.waitForPendingOperations() }
        state.selectScope()
        try await Task.sleep(for: .milliseconds(300))
        func strip(in view: NSView) -> NSScrollView? {
            if let scroll = view as? NSScrollView, scroll.bounds.height < 70 { return scroll }
            for child in view.subviews { if let found = strip(in: child) { return found } }
            return nil
        }
        guard let root = controller.panel.contentView, let scroll = strip(in: root), let document = scroll.documentView else { throw CocoaError(.validationMissingMandatoryProperty) }
        var failures: [String] = []
        func expect(_ value: Bool, _ name: String) { if !value { failures.append(name) } }
        expect(document.bounds.width <= scroll.contentView.bounds.width + 1 && document.bounds.width > 100, "two short board titles fit completely without scrolling")
        try render(controller.panel, to: output.appendingPathComponent("board-strip-short.png"))
        let layout = NativeTestWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 332), styleMask: [.borderless], backing: .buffered, defer: false)
        layout.isReleasedWhenClosed = false; layout.ignoresMouseEvents = true
        layout.contentView = NSHostingView(rootView: ClipboardPanelView(state: state, openSettings: {}, close: {}, focusSearch: {}, searchReady: { _ in }).background(Color.white).environment(\.colorScheme, .light))
        layout.orderFront(nil)
        try await Task.sleep(for: .milliseconds(200))
        try render(layout, to: output.appendingPathComponent("board-strip-layout.png")); layout.close()
        state.selectScope(favorites: true)
        try await Task.sleep(for: .milliseconds(200))
        expect(document.bounds.width <= scroll.contentView.bounds.width + 1, "favorites scope width includes all spacing")
        state.selectScope()
        for index in 1...8 { state.savePinboard(Pinboard(name: "分类板 \(index) — Saved snippets")); await state.waitForPendingOperations() }
        try await Task.sleep(for: .milliseconds(300))
        expect(document.bounds.width > scroll.contentView.bounds.width && scroll.contentView.bounds.width <= 441, "many boards overflow into bounded scroll area")
        let lastBounds = scroll.contentView.bounds
        print("Board strip: viewport=\(lastBounds), document=\(document.bounds)")
        // The row has 3 pt outer padding beyond the final tab.
        expect(L10n.isRTL ? lastBounds.minX <= 4 : lastBounds.maxX >= document.bounds.maxX - 4, "selected final board is scrolled fully into view")
        try render(controller.panel, to: output.appendingPathComponent("board-strip-overflow.png"))
        state.searchExpanded = true
        try await Task.sleep(for: .milliseconds(300))
        expect(scroll.contentView.bounds.width <= 171 && !scroll.hasHorizontalScroller, "search uses compact scrollable board icons without scrollbar")
        state.searchExpanded = false; state.selectScope()
        try await Task.sleep(for: .milliseconds(300))
        let firstBounds = scroll.contentView.bounds
        expect(L10n.isRTL ? firstBounds.maxX >= document.bounds.maxX - 4 : firstBounds.minX <= 4, "returning to clipboard reveals first scope")
        let initialBoards = state.pinboards, ids = state.pinboards.map(\.id)
        let source = initialBoards.last!, destination = initialBoards.first!
        state.selectScope(destination.id)
        let provider = state.pinboardDragProvider(source)
        expect(provider.hasItemConformingToTypeIdentifier(AppState.pinboardDragType.identifier) && !provider.canLoadObject(ofClass: NSString.self), "tab drag has its own payload distinct from card text")
        expect(state.pinboards == initialBoards, "starting or cancelling tab drag does not reorder")
        expect(!state.acceptPinboardDrop([NSItemProvider(object: "unrelated" as NSString)], relativeTo: destination.id, after: false), "ordinary text cannot reorder tabs")
        func waitForOrder(_ expected: [UUID]) async -> Bool {
            for _ in 0..<50 {
                await state.waitForPendingOperations()
                if state.pinboards.map(\.id) == expected { return true }
                try? await Task.sleep(for: .milliseconds(20))
            }
            return false
        }
        let beforeAccepted = state.acceptPinboardDrop([provider], relativeTo: destination.id, after: false)
        let beforeSaved = await waitForOrder([source.id] + Array(ids.dropLast()))
        expect(beforeAccepted && beforeSaved, "tab provider drop inserts before destination")
        expect(state.selectedPinboardID == destination.id, "tab drag preserves selected scope")
        let afterAccepted = state.acceptPinboardDrop([provider], relativeTo: initialBoards[initialBoards.count - 2].id, after: true)
        let afterSaved = await waitForOrder(ids)
        expect(afterAccepted && afterSaved, "tab provider drop inserts after destination")
        expect(!PinboardTabDropDelegate.isAfter(x: 10, width: 100, rightToLeft: false) && PinboardTabDropDelegate.isAfter(x: 90, width: 100, rightToLeft: false), "LTR drop halves map to before and after")
        expect(PinboardTabDropDelegate.isAfter(x: 10, width: 100, rightToLeft: true) && !PinboardTabDropDelegate.isAfter(x: 90, width: 100, rightToLeft: true), "RTL drop halves map to reversed physical positions")
        let restored = try await HistoryRepository(directory: directory).load(policy: HistoryPolicy())
        expect(restored.pinboards.map(\.id) == ids, "dragged tab order persists on reload")
        await state.stopAndFlush()
        return failures
    }

    private static func checkRecognition(output: URL) async throws -> [String] {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("PasteRecognition-\(UUID())")
        let domain = "PasteRecognition.\(UUID())"
        let defaults = UserDefaults(suiteName: domain)!
        let clipboard = NSPasteboard(name: .init(domain))
        defer { defaults.removePersistentDomain(forName: domain); try? FileManager.default.removeItem(at: directory); clipboard.releaseGlobally() }
        let state = AppState(directory: directory, observesClipboard: false, defaults: defaults, allowsSystemChanges: false, copyPasteboard: clipboard)
        let controller = ClipboardPanelController(state: state, openSettings: {})
        controller.panel.allowsKeyboardFocus = false; controller.panel.ignoresMouseEvents = true
        defer { controller.hide(animated: false) }
        var failures: [String] = []
        func expect(_ value: Bool, _ name: String) { if !value { failures.append(name) } }
        state.start(); await state.waitForPendingOperations()
        let samples = ["#021322", "#02132", "func greet() {\n    print(\"Hello\")\n}", #"{"id":9007199254740993,"active":true,"items":[1,2]}"#, "https://docs.example.com/path", "GOOS=linux go build -o app", "git status", "cargo build --release"]
        for text in samples { state.receive(ClipboardCapture(content: .text(text), source: CaptureSource(name: "Recognition", bundleID: nil))) }
        await state.waitForPendingOperations()
        for _ in 0..<100 { if state.analyses.count == samples.count { break }; try await Task.sleep(for: .milliseconds(20)) }
        expect(state.analyses.values.filter { $0.color != nil }.count == 1, "only valid color is recognized")
        expect(state.analyses.values.contains { $0.invalidColor }, "invalid color is marked without correction")
        expect(state.analyses.values.contains { $0.isJSON }, "JSON is recognized asynchronously")
        expect(state.analyses.values.contains { $0.codeLanguage == "Swift" }, "code language is recognized")
        controller.show(animated: false)
        try await Task.sleep(for: .milliseconds(200))
        try render(controller.panel, to: output.appendingPathComponent("recognition-cards.png"))
        state.cycleScope(by: 1)
        for _ in 0..<50 { if !state.isSearching { break }; try await Task.sleep(for: .milliseconds(20)) }
        expect(state.commandsOnly && state.filteredEntries.count == 3, "commands follows history and includes existing commands")
        try await Task.sleep(for: .milliseconds(200))
        try render(controller.panel, to: output.appendingPathComponent("commands.png"))
        if let command = state.filteredEntries.first(where: { $0.text == samples[7] }) {
            state.copy(command)
            for _ in 0..<50 { if !state.isCopying { break }; try await Task.sleep(for: .milliseconds(20)) }
            expect(clipboard.string(forType: .string) == samples[7], "command copy preserves flags")
            let styled = CodeHighlight.attributed(command.text, size: 13, shell: true)
            let colors = [0, 6, 12].compactMap { styled.attribute(.foregroundColor, at: $0, effectiveRange: nil) as? NSColor }
            expect(styled.string == command.text && Set(colors).count == 3, "tool, verb and option use distinct colors")
            let commentStyled = CodeHighlight.attributed("# example comment\nkubectl get pods", size: 13, shell: true)
            let hashColor = commentStyled.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
            let wordColor = commentStyled.attribute(.foregroundColor, at: 2, effectiveRange: nil) as? NSColor
            let kubectlColor = commentStyled.attribute(.foregroundColor, at: 18, effectiveRange: nil) as? NSColor
            expect(hashColor == wordColor && wordColor != kubectlColor, "full hash comment stays muted without matching prompt")
            let sudoStyled = CodeHighlight.attributed("sudo -u root systemctl restart nginx", size: 13, shell: true)
            let sudoColor = sudoStyled.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
            let flagColor = sudoStyled.attribute(.foregroundColor, at: 5, effectiveRange: nil) as? NSColor
            let targetToolColor = sudoStyled.attribute(.foregroundColor, at: 13, effectiveRange: nil) as? NSColor
            let targetVerbColor = sudoStyled.attribute(.foregroundColor, at: 23, effectiveRange: nil) as? NSColor
            expect(sudoColor == targetToolColor && flagColor != targetToolColor && targetVerbColor != targetToolColor && targetVerbColor != flagColor, "sudo wrapper flags preserve target command and verb highlighting")
        } else { failures.append("cargo command missing") }
        state.cycleScope(by: 1)
        expect(state.favoritesOnly && !state.commandsOnly, "favorites follows commands")
        state.selectCommands()
        state.showCommands = false
        expect(!state.commandsOnly && state.filteredEntries.count == samples.count, "hide commands returns to history")
        state.showCommands = true
        let gallery = NativeTestWindow(contentRect: NSRect(x: 0, y: 0, width: 780, height: 280), styleMask: [.titled], backing: .buffered, defer: false)
        gallery.isReleasedWhenClosed = false
        gallery.contentView = NSHostingView(rootView: HStack(spacing: 20) {
            ForEach(state.entries.filter { $0.text == samples[0] || $0.text == samples[2] || $0.text == samples[3] }) { ClipboardCardView(entry: $0, state: state) }
        }.padding(20).background(Color(nsColor: .windowBackgroundColor)).localizedInterface())
        gallery.center(); gallery.orderFront(nil)
        try await Task.sleep(for: .milliseconds(200))
        try render(gallery, to: output.appendingPathComponent("recognition-card-gallery.png")); gallery.close()
        for (index, name) in [(0,"color"),(2,"code"),(3,"json"),(5,"command")] {
            state.previewID = state.entries.first { $0.text == samples[index] }?.id
            try await Task.sleep(for: .milliseconds(250))
            if let window = controller.previewWindow { try render(window, to: output.appendingPathComponent("recognition-\(name).png")) }
        }
        state.previewID = nil
        if let color = state.entries.first(where: { $0.text == samples[0] }), let value = state.analyses[color.id]?.color {
            state.copyRepresentation(value.rgb, of: color)
            for _ in 0..<50 { if !state.isCopying { break }; try await Task.sleep(for: .milliseconds(20)) }
            expect(clipboard.string(forType: .string) == value.rgb && state.entries.contains(color), "converted copy preserves original history")
            state.copy(color)
            for _ in 0..<50 { if !state.isCopying { break }; try await Task.sleep(for: .milliseconds(20)) }
            expect(clipboard.string(forType: .string) == samples[0], "default copy remains original")
        } else { failures.append("color fixture missing") }
        let smart = Pinboard(name: "Palette", color: "purple", rule: SmartRule(kind: .color))
        state.savePinboard(smart); await state.waitForPendingOperations()
        for _ in 0..<50 { if state.filteredEntries.count == 1 { break }; try await Task.sleep(for: .milliseconds(20)) }
        expect(state.filteredEntries.map(\.text) == [samples[0]], "smart board filters existing history")
        expect(state.entries.allSatisfy { !$0.isProtected }, "smart board membership does not pin history")
        expect(!state.acceptCardDrop([NSItemProvider(object: state.entries[0].id.uuidString as NSString)], to: smart), "smart board rejects manual drops")
        state.smartBoardEditor = smart
        let copyKey = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: controller.panel.windowNumber, context: nil, characters: "c", charactersIgnoringModifiers: "c", isARepeat: false, keyCode: 8)!
        expect(!controller.handleKey(copyKey), "rule editor keeps its own command shortcuts")
        controller.handleOutsideClick(at: NSPoint(x: controller.panel.frame.maxX + 20, y: controller.panel.frame.maxY + 20))
        expect(controller.panel.isVisible, "rule editor prevents outside click dismissal")
        state.smartBoardEditor = nil; state.message = nil
        let editor = NativeTestWindow(contentRect: NSRect(x: 0, y: 0, width: 488, height: 450), styleMask: [.titled], backing: .buffered, defer: false)
        editor.isReleasedWhenClosed = false
        editor.contentView = NSHostingView(rootView: SmartBoardEditor(state: state, board: Pinboard(name: "Documentation", rule: SmartRule(kind: .domain, domain: "example.com"))))
        editor.center(); editor.orderFront(nil)
        try await Task.sleep(for: .milliseconds(250))
        try render(editor, to: output.appendingPathComponent("recognition-smart-board.png")); editor.close()
        await state.stopAndFlush()
        return failures
    }

    private static func checkPanelInteractions(output: URL) async throws -> [String] {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("PastePanelFixture-\(UUID())")
        let domain = "PastePanelFixture.\(UUID())"
        let defaults = UserDefaults(suiteName: domain)!
        let board = NSPasteboard(name: .init(domain))
        defer {
            board.releaseGlobally()
            UserDefaults.standard.removePersistentDomain(forName: domain)
            try? FileManager.default.removeItem(at: directory)
        }
        let state = AppState(directory: directory, observesClipboard: false, defaults: defaults, allowsSystemChanges: false, copyPasteboard: board)
        let controller = ClipboardPanelController(state: state, openSettings: {})
        controller.panel.allowsKeyboardFocus = false
        controller.panel.ignoresMouseEvents = true
        defer { controller.hide(animated: false) }
        var failures: [String] = []
        func expect(_ valid: Bool, _ message: String) { if !valid { failures.append(message) } }
        expect(state.panelPlacement == .bottom, "panel defaults to bottom")
        let area = NSRect(x: -1600, y: 200, width: 1600, height: 900)
        expect(PanelGeometry.frame(in: area, placement: .bottom) == NSRect(x: -1600, y: 200, width: 1600, height: 332), "bottom geometry fills offset display")
        let compact = NSRect(x: 0, y: -250, width: 300, height: 240)
        expect(PanelGeometry.frame(in: compact, placement: .top) == compact, "top geometry fits short display")
        state.start(); await state.waitForPendingOperations()
        state.receive(ClipboardCapture(content: .text("复制并收起 · 中文\nsecond line"), source: CaptureSource(name: "测试", bundleID: nil)))
        await state.waitForPendingOperations()
        controller.show(animated: false)
        let bottom = controller.panel.frame
        let screen = controller.panel.screen!.frame
        let visibleScreen = controller.panel.screen!.visibleFrame
        expect(bottom.minX == screen.minX && bottom.width == screen.width && bottom.minY == screen.minY, "bottom panel reaches physical screen edge including Dock")
        try await Task.sleep(for: .milliseconds(100))
        try render(controller.panel, to: output.appendingPathComponent("panel-full-width-bottom.png"))
        state.panelPlacement = .top
        expect(controller.panel.frame.maxY == visibleScreen.maxY && controller.panel.frame.width == screen.width, "placement change moves visible panel to top")
        let restored = AppState(directory: directory, observesClipboard: false, defaults: defaults, allowsSystemChanges: false, copyPasteboard: board)
        expect(restored.panelPlacement == .top, "panel placement survives restart")
        try await Task.sleep(for: .milliseconds(100))
        try render(controller.panel, to: output.appendingPathComponent("panel-full-width-top.png"))
        for placement in [PanelPlacement.top, .bottom] {
            controller.hide(animated: false)
            state.panelPlacement = placement
            controller.show(animated: true)
            let animation = controller.panel.contentView?.subviews.first?.layer?.animation(forKey: "panelSlide") as? CABasicAnimation
            let expected = PanelGeometry.hiddenOffset(height: controller.panel.frame.height, placement: placement)
            expect(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? animation == nil : (animation?.fromValue as? NSNumber)?.doubleValue == Double(expected), "\(placement.rawValue) slides inward or respects reduced motion")
        }
        controller.hide(animated: true)
        controller.toggle()
        try await Task.sleep(for: .milliseconds(450))
        expect(controller.panel.isVisible && controller.panel.frame.minY == screen.minY && controller.panel.contentView?.subviews.first?.layer?.animation(forKey: "panelSlide") == nil, "reopening cancels stale dismissal animation")
        state.copyOnly = true
        let copyPreferences = AppState(directory: directory, observesClipboard: false, defaults: defaults, allowsSystemChanges: false, copyPasteboard: board)
        expect(copyPreferences.copyOnly, "copy destination persists")
        controller.focusSearch()
        let quickPaste = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: controller.panel.windowNumber, context: nil, characters: "1", charactersIgnoringModifiers: "1", isARepeat: false, keyCode: 18)!
        expect(controller.handleKey(quickPaste), "command digit leaves search and routes to the card")
        for _ in 0..<200 { if !state.isCopying { break }; try await Task.sleep(for: .milliseconds(10)) }
        expect(!controller.panel.isVisible && board.string(forType: .string) == state.entries.first?.text, "quick paste in clipboard mode copies then hides")
        controller.show(animated: false)
        state.copyOnly = false
        state.pasteTarget = nil
        expect(controller.handleKey(quickPaste), "command digit copies even with automatic-paste destination selected")
        for _ in 0..<200 { if !state.isCopying { break }; try await Task.sleep(for: .milliseconds(10)) }
        expect(!controller.panel.isVisible && board.string(forType: .string) == state.entries.first?.text, "command digit hides without requiring a paste target or accessibility")
        controller.show(animated: false)
        let dockScreen = NSRect(x: -1600, y: 200, width: 1600, height: 900)
        let dockVisible = NSRect(x: -1520, y: 280, width: 1520, height: 796)
        expect(PanelGeometry.area(screen: dockScreen, visible: dockVisible, placement: .bottom) == dockScreen, "bottom ignores side and bottom Dock reservation")
        let backdrop = controller.panel.contentView?.subviews.first as? PanelBackdropView
        if #available(macOS 26.0, *) {
            let glass = backdrop?.effectView as? NSGlassEffectView
            expect(glass?.style == .regular && glass?.contentView != nil && glass?.cornerRadius == 18,
                   "native Liquid Glass contains panel content")
        } else {
            let blur = backdrop?.effectView as? NSVisualEffectView
            expect(blur?.blendingMode == .behindWindow && blur?.material == .underWindowBackground,
                   "older macOS uses native blur fallback")
        }
        controller.handleOutsideClick(at: NSPoint(x: controller.panel.frame.midX, y: controller.panel.frame.midY), eventWindow: controller.panel)
        expect(controller.panel.isVisible, "click inside panel preserves it")
        state.boardEditor = Pinboard(name: "Fixture")
        controller.handleOutsideClick(at: NSPoint(x: -100_000, y: -100_000))
        try await Task.sleep(for: .milliseconds(300))
        await state.waitForPendingOperations()
        expect(!controller.panel.isVisible && state.boardEditor == nil && state.pinboards.contains { $0.name == "Fixture" }, "outside click commits inline title and dismisses panel")
        if let created = state.pinboards.first(where: { $0.name == "Fixture" }) {
            state.removePinboard(created); await state.waitForPendingOperations()
        }
        controller.show(animated: false)
        state.previewSelected(); try await Task.sleep(for: .milliseconds(100))
        if let preview = controller.previewWindow {
            controller.handleOutsideClick(at: NSPoint(x: preview.frame.midX, y: preview.frame.midY), eventWindow: preview)
            expect(controller.panel.isVisible && preview.isVisible, "preview interaction preserves panel")
        } else { failures.append("preview missing for outside click test") }
        state.previewID = nil
        controller.handleOutsideClick(at: NSPoint(x: -100_000, y: -100_000))
        try await Task.sleep(for: .milliseconds(300))
        expect(!controller.panel.isVisible && !controller.isMonitoringOutsideClicks, "outside click dismisses panel and stops monitoring")
        controller.show(animated: false)
        state.copyOnly = true; state.quickPasteModifier = .option; state.plainTextModifier = .shift
        controller.focusSearch()
        expect(state.searchExpanded, "search focus expands collapsed field")
        let alternateQuick = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.option, .shift], timestamp: 0, windowNumber: controller.panel.windowNumber, context: nil, characters: "!", charactersIgnoringModifiers: "!", isARepeat: false, keyCode: 18)!
        expect(controller.handleKey(alternateQuick), "custom quick modifier with plain-text modifier routes from search")
        for _ in 0..<200 { if !state.isCopying { break }; try await Task.sleep(for: .milliseconds(10)) }
        expect(!controller.panel.isVisible && !state.searchExpanded && board.string(forType: .string) == state.entries.first?.text, "custom quick paste copies and collapses search")
        state.quickPasteModifier = .command; state.copyOnly = false
        controller.show(animated: false)
        expect(!state.searchExpanded, "reopened panel keeps search collapsed")
        let copy = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: controller.panel.windowNumber, context: nil, characters: "c", charactersIgnoringModifiers: "c", isARepeat: false, keyCode: 8)!
        let selectedText = state.selectedEntry!.text
        let handled = controller.handleKey(copy)
        for _ in 0..<200 { if !state.isCopying { break }; try await Task.sleep(for: .milliseconds(10)) }
        try await Task.sleep(for: .milliseconds(300))
        expect(handled && !controller.panel.isVisible && board.string(forType: .string) == selectedText, "command C copies selected content before hiding")
        state.receive(ClipboardCapture(content: .files([directory.appendingPathComponent("missing.txt").path]), source: CaptureSource(name: "测试", bundleID: nil)))
        await state.waitForPendingOperations()
        controller.show(animated: false)
        state.selectedID = state.entries.first(where: { $0.kind == .files })?.id
        let oldVersion = board.changeCount
        _ = controller.handleKey(copy)
        for _ in 0..<200 { if !state.isCopying { break }; try await Task.sleep(for: .milliseconds(10)) }
        expect(controller.panel.isVisible && board.changeCount == oldVersion && state.message != nil, "failed copy retains panel and previous clipboard")
        controller.focusSearch()
        for (character, code) in [("a", UInt16(0)), ("v", UInt16(9))] {
            let editingKey = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: controller.panel.windowNumber, context: nil, characters: character, charactersIgnoringModifiers: character, isARepeat: false, keyCode: code)!
            expect(!controller.handleKey(editingKey) && (controller.panel.firstResponder as? NSTextView)?.isFieldEditor == true, "command \(character) preserves search editing")
        }
        let space = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: controller.panel.windowNumber, context: nil, characters: " ", charactersIgnoringModifiers: " ", isARepeat: false, keyCode: 49)!
        expect(!controller.handleKey(space) && (controller.panel.firstResponder as? NSTextView)?.isFieldEditor == true, "space remains search input")
        let selectingText = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .shift, timestamp: 0, windowNumber: controller.panel.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 125)!
        expect(!controller.handleKey(selectingText) && (controller.panel.firstResponder as? NSTextView)?.isFieldEditor == true, "shift arrow preserves native search selection")
        controller.focusSearch()
        try await Task.sleep(for: .milliseconds(250))
        func clickAt(_ point: NSPoint) -> NSEvent {
            NSEvent.mouseEvent(with: .leftMouseDown, location: point, modifierFlags: [], timestamp: 0,
                               windowNumber: controller.panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        if let editor = controller.panel.firstResponder as? NSTextView {
            controller.handlePanelClick(clickAt(editor.convert(NSPoint(x: editor.bounds.midX, y: editor.bounds.midY), to: nil)))
            expect(controller.panel.firstResponder === editor && state.searchFocused, "clicking inside input keeps focus")
        } else { failures.append("search field editor missing for pointer test") }
        state.query = "测试"
        controller.handlePanelClick(clickAt(NSPoint(x: 4, y: 4)))
        expect(controller.panel.firstResponder === controller.panel.contentView && !state.searchFocused && state.query == "测试" && controller.panel.isVisible, "blank panel click resigns search without clearing query or hiding")
        state.query = ""
        controller.focusSearch()
        controller.handlePanelClick(clickAt(NSPoint(x: 4, y: 4)))
        expect(!state.searchExpanded && !state.searchFocused, "blank click collapses empty search")
        let openingClick = clickAt(NSPoint(x: 4, y: 4))
        let focusBeforeOpening = controller.panel.focusRevision
        controller.focusSearch() // The toolbar button action during AppKit dispatch.
        controller.panel.finishPointerEvent(openingClick, focusBeforeDispatch: focusBeforeOpening)
        try await Task.sleep(for: .milliseconds(300))
        expect(state.searchExpanded && state.searchFocused && (controller.panel.firstResponder as? NSTextView)?.isFieldEditor == true, "opening click preserves newly focused search through expansion animation")
        let focusBeforeBlankClick = controller.panel.focusRevision
        controller.panel.finishPointerEvent(clickAt(NSPoint(x: 4, y: 4)), focusBeforeDispatch: focusBeforeBlankClick)
        expect(!state.searchExpanded && !state.searchFocused && controller.panel.isVisible, "separate blank click still dismisses search after opening")
        func findEvent(repeatKey: Bool = false) -> NSEvent {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: controller.panel.windowNumber, context: nil, characters: "f", charactersIgnoringModifiers: "f", isARepeat: repeatKey, keyCode: 3)!
        }
        let fullCountBeforeFind = state.filteredEntries.count
        expect(controller.handleKey(findEvent()) && state.searchExpanded && state.searchFocused && (controller.panel.firstResponder as? NSTextView)?.isFieldEditor == true, "command F opens and focuses search")
        expect(controller.handleKey(findEvent(repeatKey: true)) && state.searchExpanded && state.searchFocused, "held command F does not immediately cancel search")
        state.query = "测试"
        if let editor = controller.panel.firstResponder as? NSTextView { editor.string = "测试" }
        try await Task.sleep(for: .milliseconds(200))
        expect(controller.handleKey(findEvent()) && !state.searchExpanded && !state.searchFocused && state.query.isEmpty && controller.panel.firstResponder === controller.panel.contentView && controller.panel.isVisible && state.filteredEntries.count == fullCountBeforeFind, "second command F cancels search, clears query and keeps panel open")
        expect(controller.handleKey(findEvent()) && state.searchExpanded && state.searchFocused && (controller.panel.firstResponder as? NSTextView)?.string.isEmpty == true, "command F can reopen empty search after cancelling")
        state.query = "测试"
        try await Task.sleep(for: .milliseconds(200))
        controller.handlePanelClick(clickAt(NSPoint(x: 4, y: 4)))
        expect(!state.searchFocused && state.query == "测试", "blank click keeps non-empty search expanded before command F toggle")
        expect(controller.handleKey(findEvent()) && !state.searchExpanded && !state.searchFocused && state.query.isEmpty && state.filteredEntries.count == fullCountBeforeFind, "command F cancels unfocused active search and clears query")
        state.query = "测试"
        try await Task.sleep(for: .milliseconds(200))
        let searchOrder = state.filteredEntries.map(\.id)
        state.selectedID = searchOrder.first
        for (code, expected) in [(UInt16(L10n.isRTL ? 123 : 124), searchOrder.last), (UInt16(L10n.isRTL ? 124 : 123), searchOrder.first)] {
            controller.focusSearch()
            let arrow = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: controller.panel.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)!
            expect(controller.handleKey(arrow) && state.selectedID == expected && controller.panel.firstResponder === controller.panel.contentView && state.query == "测试", "arrow \(code) leaves search and selects a card without clearing query")
        }
        state.selectedID = state.entries.first(where: { $0.kind == .text })?.id
        if let favoriteTargetID = state.selectedID {
            func saveEvent(modifiers: NSEvent.ModifierFlags = .command, repeatKey: Bool = false) -> NSEvent {
                NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: controller.panel.windowNumber, context: nil, characters: "s", charactersIgnoringModifiers: "s", isARepeat: repeatKey, keyCode: 1)!
            }
            func waitForSearch() async throws {
                await state.waitForPendingOperations()
                for _ in 0..<100 { if !state.isSearching { break }; try await Task.sleep(for: .milliseconds(10)) }
            }
            let favoriteHandled = controller.handleKey(saveEvent())
            try await waitForSearch()
            let savedEntry = state.entries.first { $0.id == favoriteTargetID }
            expect(favoriteHandled && savedEntry?.isFavorite == true && savedEntry?.isProtected == true && controller.panel.isVisible && state.message == L("已保存到收藏，不会随时间自动清理。"), "command S saves selected card to protected favorites with feedback")
            let repeatHandled = controller.handleKey(saveEvent(repeatKey: true))
            try await waitForSearch()
            expect(repeatHandled && state.entries.first(where: { $0.id == favoriteTargetID })?.isFavorite == true, "held command S does not immediately undo favorite")
            controller.focusSearch()
            let searchUnfavoriteHandled = controller.handleKey(saveEvent())
            try await waitForSearch()
            expect(searchUnfavoriteHandled && state.entries.first(where: { $0.id == favoriteTargetID })?.isFavorite == false && controller.panel.firstResponder === controller.panel.contentView && state.query == "测试", "command S from search focus toggles favorite without clearing query")
            state.setPanelShortcut(KeyboardShortcut(keyCode: 1, modifiers: 4096, keyLabel: "S"), for: .favorite)
            let controlS = saveEvent(modifiers: .control)
            let customFavoriteHandled = controller.handleKey(controlS)
            try await waitForSearch()
            expect(customFavoriteHandled && state.entries.first(where: { $0.id == favoriteTargetID })?.isFavorite == true, "custom control S favorite shortcut works in panel")
            state.clearPanelShortcut(.favorite)
            expect(!controller.handleKey(controlS) && state.entries.first(where: { $0.id == favoriteTargetID })?.isFavorite == true, "cleared favorite shortcut does not trigger")
            state.setPanelShortcut(.favorite, for: .favorite)
            _ = controller.handleKey(saveEvent())
            try await waitForSearch()
        }
        controller.focusSearch()
        let searchCopyHandled = controller.handleKey(copy)
        for _ in 0..<200 { if !state.isCopying { break }; try await Task.sleep(for: .milliseconds(10)) }
        try await Task.sleep(for: .milliseconds(300))
        expect(searchCopyHandled && !controller.panel.isVisible && board.string(forType: .string) == selectedText && state.query == "测试", "command C leaves search and copies selected card then hides")
        controller.show(animated: false)
        try await Task.sleep(for: .milliseconds(200))

        func deletionEvent(command: Bool = true, repeatKey: Bool = false) -> NSEvent {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: command ? .command : [], timestamp: 0, windowNumber: controller.panel.windowNumber, context: nil, characters: "\u{7f}", charactersIgnoringModifiers: "\u{7f}", isARepeat: repeatKey, keyCode: 51)!
        }
        state.selectedID = state.entries.first(where: { $0.kind == .files })?.id
        let deleting = state.selectedID
        controller.focusSearch()
        let searchDeleteHandled = controller.handleKey(deletionEvent())
        await state.waitForPendingOperations()
        try await Task.sleep(for: .milliseconds(200))
        expect(searchDeleteHandled && !state.entries.contains(where: { $0.id == deleting }) && controller.panel.firstResponder === controller.panel.contentView && state.query == "测试", "command delete leaves search and removes the selected card")
        controller.panel.makeFirstResponder(controller.panel.contentView)
        expect(!controller.handleKey(deletionEvent(command: false)), "bare delete does not remove a card")
        state.query = ""
        for value in ["删除测试 A", "删除测试 B", "删除测试 C"] {
            state.receive(ClipboardCapture(content: .text(value), source: CaptureSource(name: "测试", bundleID: nil)))
        }
        await state.waitForPendingOperations()
        state.beginBrowsing()
        let order = state.filteredEntries.map(\.id)
        state.selectedID = order[1]
        let repeatedHandled = controller.handleKey(deletionEvent(repeatKey: true))
        await state.waitForPendingOperations()
        expect(repeatedHandled && state.entries.count == order.count, "held command delete does not remove multiple records")
        let deletionHandled = controller.handleKey(deletionEvent())
        await state.waitForPendingOperations()
        expect(deletionHandled && !state.entries.contains(where: { $0.id == order[1] }) && state.selectedID == order[2] && controller.panel.isVisible, "command delete removes selection and selects next card")
        let remaining = state.filteredEntries.map(\.id)
        state.selectedID = remaining.last
        _ = controller.handleKey(deletionEvent())
        await state.waitForPendingOperations()
        expect(state.selectedID == remaining[remaining.count - 2], "deleting last card selects previous card")
        for _ in 0..<state.entries.count {
            guard state.selectedEntry != nil else { break }
            _ = controller.handleKey(deletionEvent())
            await state.waitForPendingOperations()
        }
        expect(state.entries.isEmpty && controller.handleKey(deletionEvent()) && state.selectedID == nil && controller.panel.isVisible, "deleting final card preserves open empty panel")
        let reopened = AppState(directory: directory, observesClipboard: false, defaults: defaults, allowsSystemChanges: false, copyPasteboard: board)
        reopened.start(); await reopened.waitForPendingOperations()
        expect(reopened.entries.isEmpty, "shortcut deletions persist after restart")
        await reopened.stopAndFlush()
        await state.stopAndFlush()
        return failures
    }

    private static func textView(in view: NSView) -> NSTextView? {
        if let text = view as? NSTextView { return text }
        for child in view.subviews { if let text = textView(in: child) { return text } }
        return nil
    }

    private static func cardScrollView(in view: NSView) -> NSScrollView? {
        if let scroll = view as? NSScrollView, scroll.bounds.height > 100 { return scroll }
        for child in view.subviews { if let scroll = cardScrollView(in: child) { return scroll } }
        return nil
    }

    private static func scrollView(in view: NSView) -> NSScrollView? {
        if let scroll = view as? NSScrollView { return scroll }
        for child in view.subviews { if let scroll = scrollView(in: child) { return scroll } }
        return nil
    }

    private static func render(_ window: NSWindow, to url: URL) throws {
        guard let view = window.contentView else { throw CocoaError(.fileReadUnknown) }
        view.layoutSubtreeIfNeeded()
        view.displayIfNeeded()
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            print("Render failed: \(url.lastPathComponent), frame \(window.frame), bounds \(view.bounds)")
            throw CocoaError(.fileWriteUnknown)
        }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        guard let png = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
        try png.write(to: url)
        // Glass is composited by WindowServer; cacheDisplay may omit its hosted descendants.
        // Save a separate, explicitly named content-only layout image rather than fabricate glass.
        if #available(macOS 26.0, *),
           let surface = view.subviews.first as? PanelBackdropView,
           let glass = surface.effectView as? NSGlassEffectView, let content = glass.contentView,
           let layout = content.bitmapImageRepForCachingDisplay(in: content.bounds) {
            content.cacheDisplay(in: content.bounds, to: layout)
            if let data = layout.representation(using: .png, properties: [:]) {
                try data.write(to: url.deletingPathExtension().appendingPathExtension("content.png"))
            }
        }
    }
}


/// Snapshot fixtures must not become the recipient of the user's concurrent typing.
final class NativeTestWindow: NSWindow {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
