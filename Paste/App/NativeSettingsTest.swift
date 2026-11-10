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
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 440), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: SettingsView(state: state, section: "存储"))
        NSApp.activate(ignoringOtherApps: true)
        window.center(); window.makeKeyAndOrderFront(nil)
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
        return failures
    }
}
