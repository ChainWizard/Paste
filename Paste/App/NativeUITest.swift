import AppKit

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
        for capture in captures { state.receive(ClipboardCapture(content: capture, source: source)) }
        await state.waitForPendingOperations()
        var failures: [String] = []
        func expect(_ value: Bool, _ name: String) { if !value { failures.append(name) } }
        expect(state.entries.count == 5, "fixture capture")
        controller.show(animated: false)
        let panel = controller.panel
        let originalFrame = panel.frame
        let originalAppearance = NSApp.appearance
        defer { NSApp.appearance = originalAppearance }
        for (name, appearance, width) in [("panel-light", NSAppearance.Name.aqua, 1100.0), ("panel-dark", .darkAqua, 1100.0), ("panel-compact", .aqua, 640.0), ("panel-narrow", .aqua, 420.0)] {
            NSApp.appearance = NSAppearance(named: appearance)
            panel.setFrame(NSRect(x: originalFrame.minX, y: originalFrame.minY, width: width, height: 350), display: true)
            try await Task.sleep(for: .milliseconds(250))
            try render(panel, to: output.appendingPathComponent("\(name).png"))
            expect(panel.contentView?.bounds.width == CGFloat(width), "\(name) frame")
        }
        panel.setFrame(originalFrame, display: true)
        NSApp.appearance = NSAppearance(named: .aqua)
        let before = state.selectedID
        let right = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 124)!
        expect(controller.handleKey(right), "right handled")
        expect(state.selectedID != before, "right selects next")
        let selected = state.selectedID
        state.previewSelected()
        try await Task.sleep(for: .milliseconds(200))
        expect(controller.previewWindow?.isVisible == true, "preview opens")
        state.previewID = nil
        expect(controller.previewWindow?.isVisible == false && state.selectedID == selected, "preview closes preserving selection")
        for kind in ContentKind.allCases {
            state.previewID = state.entries.filter { $0.kind == kind }.max(by: { $0.byteCount < $1.byteCount })?.id
            try await Task.sleep(for: .milliseconds(350))
            if let window = controller.previewWindow { try render(window, to: output.appendingPathComponent("preview-\(kind.rawValue).png")) }
        }
        state.previewID = nil
        state.clearRequest = ClearHistoryRequest(includeFavorites: true)
        try await Task.sleep(for: .milliseconds(200))
        expect(panel.attachedSheet != nil, "clear requires confirmation sheet")
        state.clearRequest = nil
        try await Task.sleep(for: .milliseconds(200))
        expect(state.entries.count == 5, "cancel clear preserves entries")
        state.query = "完整 English"
        try await Task.sleep(for: .milliseconds(300))
        expect(state.filteredEntries.count == 1 && state.filteredEntries.first?.kind == .text, "multi-token search")
        state.query = "not-found"
        try await Task.sleep(for: .milliseconds(300))
        expect(state.filteredEntries.isEmpty, "search empty")
        try render(panel, to: output.appendingPathComponent("empty-search.png"))
        state.query = ""; state.contentFilter = "图片"
        expect(state.filteredEntries.count == 1 && state.filteredEntries.first?.kind == .image, "kind filter")
        if let item = state.selectedEntry { state.toggleFavorite(item) }
        await state.waitForPendingOperations()
        state.favoritesOnly = true; state.contentFilter = "全部"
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
        let report: [String: Any] = ["passed": failures.isEmpty, "failures": failures, "fixtureOnly": true, "checks": 17, "screens": NSScreen.screens.count]
        let data = try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: output.appendingPathComponent("verification.json"))
        print(String(data: data, encoding: .utf8)!)
        if !failures.isEmpty { throw NSError(domain: "NativeUITest", code: 1, userInfo: [NSLocalizedDescriptionKey: failures.joined(separator: ", ")]) }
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
    }
}
