import AppKit
import SwiftUI

@MainActor
enum NativeSettingsTest {
    static func run() async throws -> [String] {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("PasteSettingsFixture-\(UUID())")
        let domain = "PasteSettingsFixture.\(UUID())"
        let defaults = UserDefaults(suiteName: domain)!
        defer { UserDefaults.standard.removePersistentDomain(forName: domain); try? FileManager.default.removeItem(at: directory) }
        let state = AppState(directory: directory, observesClipboard: false, defaults: defaults, allowsSystemChanges: false)
        state.start(); await state.waitForPendingOperations()
        for index in 0..<3 { state.receive(ClipboardCapture(content: .text("设置测试 \(index)"), source: CaptureSource(name: "测试", bundleID: nil))) }
        await state.waitForPendingOperations()
        var failures: [String] = []
        func expect(_ valid: Bool, _ message: String) { if !valid { failures.append(message) } }
        let window = NativeTestWindow(contentRect: NSRect(origin: .zero, size: SettingsView.size), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: SettingsView(state: state, section: "general"))
        window.center(); window.orderFront(nil)
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(200))
        let policy = HistoryPolicy(retentionDays: 7, maximumItems: 1)
        state.requestPolicyChange(policy)
        try await Task.sleep(for: .milliseconds(200))
        expect(window.attachedSheet != nil && state.policyChangeRequest?.removalCount == 2 && state.entries.count == 3, "storage change shows confirmation without deleting")
        state.policyChangeRequest = nil
        try await Task.sleep(for: .milliseconds(200))
        expect(state.entries.count == 3 && state.policy == HistoryPolicy(), "cancel storage change preserves policy and history")
        state.applyPolicy(policy)
        state.receive(ClipboardCapture(content: .text("新设置之后复制"), source: CaptureSource(name: "测试", bundleID: nil)))
        await state.waitForPendingOperations()
        expect(state.entries.count == 1 && state.entries.first?.text == "新设置之后复制" && state.policy == policy, "queued capture uses newly committed policy")
        state.isPaused = true
        let excluded = ExcludedApplication(bundleID: "test.private", name: "私密测试应用")
        state.addExcludedApplications([excluded, excluded])
        let restarted = AppState(directory: directory, observesClipboard: false, defaults: defaults, allowsSystemChanges: false)
        restarted.start(); await restarted.waitForPendingOperations()
        expect(restarted.policy == policy && restarted.entries == state.entries, "settings and history survive restart")
        expect(restarted.isPaused && restarted.excludedApplications == [excluded], "pause and exclusions persist without duplicates")
        restarted.removeExcludedApplication(excluded)
        let latest = AppState(directory: directory, observesClipboard: false, defaults: defaults, allowsSystemChanges: false)
        expect(latest.excludedApplications.isEmpty && restarted.entries == state.entries, "removing exclusion persists without changing history")
        state.soundEffects = true; state.alwaysPlainText = true; state.linkPreviewsEnabled = true
        state.ignoreConfidential = false; state.ignoreTransient = false
        state.quickPasteModifier = .option
        state.setBoardShortcut(KeyboardShortcut(keyCode: 124, modifiers: 4096, keyLabel: "→"), forward: true)
        let now = Date()
        state.pause(for: 900, now: now)
        let paused = AppState(directory: directory, observesClipboard: false, defaults: defaults, allowsSystemChanges: false)
        expect(paused.isPaused && paused.pauseUntil == now.addingTimeInterval(900), "timed pause survives relaunch")
        paused.restorePauseTimer(now: now.addingTimeInterval(901))
        expect(!paused.isPaused && paused.pauseUntil == nil, "expired timed pause resumes capture")
        expect(paused.soundEffects && paused.alwaysPlainText && paused.linkPreviewsEnabled && !paused.canFetchLinkPreviews && !paused.ignoreConfidential && !paused.ignoreTransient && paused.quickPasteModifier == .option, "general privacy and modifier preferences persist")
        expect(paused.nextBoardShortcut == state.nextBoardShortcut, "board shortcut preference persists")
        state.pause(for: 60); state.isPaused = false
        expect(state.pauseUntil == nil, "manual resume cancels timed pause")
        state.clearShortcut(); state.clearBoardShortcut(forward: true)
        let shortcutsOff = AppState(directory: directory, observesClipboard: false, defaults: defaults, allowsSystemChanges: false)
        expect(!shortcutsOff.shortcutEnabled && !shortcutsOff.nextBoardShortcutEnabled && shortcutsOff.previousBoardShortcutEnabled, "cleared shortcuts remain disabled after relaunch")
        state.setBoardShortcut(.nextBoard, forward: true)
        expect(state.nextBoardShortcutEnabled, "recording a board shortcut enables it again")
        await state.stopAndFlush(); await restarted.stopAndFlush(); await paused.stopAndFlush()
        return failures
    }
}
