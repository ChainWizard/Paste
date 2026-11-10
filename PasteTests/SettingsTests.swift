import AppKit
import Testing
@testable import PasteCore

struct StorageSettingsTests {
    private func capture(_ text: String, offset: Double) -> ClipboardCapture {
        ClipboardCapture(content: .text(text), source: CaptureSource(name: "测试", bundleID: nil), date: .now.addingTimeInterval(offset))
    }
    @Test func policyAndHistoryCommitTogetherAndRestoreOnRestart() async throws {
        let directory = try temporaryHistory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let repo = HistoryRepository(directory: directory)
        _ = try await repo.load(policy: HistoryPolicy())
        for i in 0..<3 { _ = try await repo.insert(capture("记录 \(i)", offset: Double(i))) }
        let policy = HistoryPolicy(retentionDays: 7, maximumItems: 1, maximumBytes: 2_097_152)
        let saved = try await repo.updatePolicy(policy)
        #expect(saved.entries.count == 1 && saved.policy == policy)
        let next = try await repo.insert(capture("新规则下的记录", offset: 10))
        #expect(next.entries.count == 1 && next.entries[0].text == "新规则下的记录")
        let restored = try await HistoryRepository(directory: directory).load(policy: HistoryPolicy())
        #expect(restored.policy == policy && restored.entries == next.entries)
    }
    @Test func policyWriteFailurePreservesOldSettingsAndHistory() async throws {
        let directory = try temporaryHistory()
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path); try? FileManager.default.removeItem(at: directory) }
        let repo = HistoryRepository(directory: directory)
        _ = try await repo.load(policy: HistoryPolicy())
        for i in 0..<2 { _ = try await repo.insert(capture("保留 \(i)", offset: Double(i))) }
        let archive = directory.appendingPathComponent("history.json")
        let original = try Data(contentsOf: archive)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: directory.path)
        await #expect(throws: (any Error).self) { try await repo.updatePolicy(HistoryPolicy(maximumItems: 1)) }
        #expect(try Data(contentsOf: archive) == original)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        let unchanged = try await repo.enforce()
        #expect(unchanged.entries.count == 2 && unchanged.policy == HistoryPolicy())
    }
    @Test func favoritesCannotBeErasedByReducingLimits() async throws {
        let directory = try temporaryHistory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let repo = HistoryRepository(directory: directory)
        _ = try await repo.load(policy: HistoryPolicy())
        for i in 0..<2 {
            let result = try await repo.insert(capture("收藏 \(i)", offset: Double(i)))
            _ = try await repo.toggleFavorite(result.entries[0].id)
        }
        let archive = directory.appendingPathComponent("history.json")
        let before = try Data(contentsOf: archive)
        await #expect(throws: HistoryFailure.self) { try await repo.updatePolicy(HistoryPolicy(maximumItems: 1)) }
        await #expect(throws: HistoryFailure.self) { try await repo.updatePolicy(HistoryPolicy(maximumBytes: 1)) }
        #expect(try Data(contentsOf: archive) == before)
    }
    @Test func legacyArchiveAndInvalidSavedPolicyAreHandledSafely() async throws {
        let directory = try temporaryHistory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let archive = directory.appendingPathComponent("history.json")
        try Data(#"{"version":1,"entries":[]}"#.utf8).write(to: archive)
        let loaded = try await HistoryRepository(directory: directory).load(policy: HistoryPolicy())
        #expect(loaded.policy == HistoryPolicy())
        let invalid = Data(#"{"version":1,"entries":[],"policy":{"retentionDays":-1,"maximumItems":1000,"maximumBytes":500000000}}"#.utf8)
        try invalid.write(to: archive)
        await #expect(throws: HistoryFailure.self) { try await HistoryRepository(directory: directory).load(policy: HistoryPolicy()) }
        #expect(try Data(contentsOf: archive) == invalid)
    }
    @Test func storageInputRejectsFractionsOverflowAndOutOfRangeValues() throws {
        var draft = StorageSettingsDraft(policy: HistoryPolicy())
        #expect(try draft.validated() == HistoryPolicy())
        for input in ["-1", "3651", "3.5", "hello", "99999999999999999999999"] {
            draft.retentionDays = input
            #expect(throws: HistoryFailure.self) { try draft.validated() }
        }
        draft.retentionDays = "0"; draft.maximumMegabytes = "0"
        #expect(throws: HistoryFailure.self) { try draft.validated() }
        draft.maximumMegabytes = "500"; draft.maximumItems = "100001"
        #expect(throws: HistoryFailure.self) { try draft.validated() }
    }
    @Test func applicationSelectionReadsBundleIdentityAndDeduplicates() throws {
        let directory = try temporaryHistory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let application = directory.appendingPathComponent("Example.app")
        try FileManager.default.createDirectory(at: application.appendingPathComponent("Contents"), withIntermediateDirectories: true)
        let info = ["CFBundleIdentifier": "test.example", "CFBundleName": "示例应用", "CFBundlePackageType": "APPL"]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: application.appendingPathComponent("Contents/Info.plist"))
        let entry = try ExcludedApplication.read(at: application)
        #expect(entry.name == "示例应用" && entry.bundleID == "test.example")
        #expect(ExcludedApplication.normalized([entry, entry]).count == 1)
        #expect(throws: ExclusionFailure.self) { try ExcludedApplication.read(at: directory) }
    }
    @MainActor @Test func removingExclusionDoesNotCapturePendingIgnoredClipboard() {
        let board = NSPasteboard(name: .init("PasteExclusion-\(UUID())"))
        defer { board.releaseGlobally() }
        var count = 0
        let monitor = ClipboardMonitor(pasteboard: board, sourceProvider: { CaptureSource(name: "示例", bundleID: "test.example") }, onCapture: { _ in count += 1 }, onError: { Issue.record("Unexpected error: \($0)") })
        monitor.excludedBundleIDs = ["test.example"]
        board.clearContents(); board.setString("忽略期间", forType: .string)
        monitor.excludedBundleIDs = []
        monitor.poll()
        #expect(count == 0)
        board.clearContents(); board.setString("移除后的新复制", forType: .string); monitor.poll()
        #expect(count == 1)
    }
}

@MainActor private final class TestLoginService: LoginItemService {
    var status: LoginItemStatus = .disabled
    var registrationStatus: LoginItemStatus = .enabled
    var failure = false
    var changes = 0
    func enable() throws {
        changes += 1
        if failure { throw CocoaError(.fileWriteNoPermission) }
        status = registrationStatus
    }
    func disable() async throws {
        changes += 1
        if failure { throw CocoaError(.fileWriteNoPermission) }
        status = .disabled
    }
    func openSettings() {}
}

@MainActor @Suite struct LoginItemTests {
    @Test func enabledPendingApprovalDisabledAndExternalChangesUseActualStatus() async {
        let service = TestLoginService()
        service.registrationStatus = .requiresApproval
        let controller = LoginItemController(service: service)
        controller.setEnabled(true); await controller.pendingChange?.value
        #expect(controller.status == .requiresApproval && !controller.isChanging)
        service.status = .enabled; controller.refresh()
        #expect(controller.status == .enabled)
        controller.setEnabled(false); await controller.pendingChange?.value
        #expect(controller.status == .disabled && service.changes == 2)
        controller.setEnabled(false)
        #expect(service.changes == 2)
    }
    @Test func failureAndReadOnlyTestingNeverPretendRegistrationSucceeded() async {
        let service = TestLoginService(); service.failure = true
        let controller = LoginItemController(service: service)
        controller.setEnabled(true); await controller.pendingChange?.value
        #expect(controller.status == .disabled && controller.errorMessage != nil)
        service.status = .enabled
        controller.setEnabled(false); await controller.pendingChange?.value
        #expect(controller.status == .enabled && controller.errorMessage != nil)
        let readOnly = LoginItemController(service: service, readOnly: true)
        readOnly.setEnabled(false)
        #expect(service.changes == 2 && readOnly.errorMessage != nil)
    }
}
