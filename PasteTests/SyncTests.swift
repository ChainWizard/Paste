import Foundation
import Testing
@testable import PasteCore

private func syncCapture(_ text: String) -> ClipboardCapture { ClipboardCapture(content: .text(text), source: CaptureSource(name: "Sync Fixture", bundleID: "test.sync")) }
private func syncRepo(_ directory: URL, name: String) async throws -> HistoryRepository {
    let repository = HistoryRepository(directory: directory)
    _ = try await repository.load(policy: HistoryPolicy())
    _ = try await repository.configureSync(enabled: true, deviceName: name)
    _ = try await repository.bindSyncAccount("A", generation: "g1")
    return repository
}
private func deliver(_ from: HistoryRepository, _ to: HistoryRepository) async throws -> HistorySnapshot {
    let pending = try await from.syncPending(account: "A", generation: "g1", limit: 1000)
    let snapshot = try await to.applySyncPage(SyncPage(changes: pending, token: Data(UUID().uuidString.utf8), more: false), account: "A", generation: "g1")
    _ = try await from.acknowledgeSync(Set(pending.map { $0.operation.id }), account: "A", generation: "g1")
    return snapshot
}

struct SyncTests {
    @Test func legacyMigrationPreservesBackupWithoutEnrollingHistory() async throws {
        let dir = try temporaryHistory(); defer { try? FileManager.default.removeItem(at: dir) }
        let repo = HistoryRepository(directory: dir)
        _ = try await repo.load(policy: HistoryPolicy())
        let entry = try await repo.insert(syncCapture("legacy")).entries[0]
        let path = dir.appendingPathComponent("history.json")
        var archive = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: path)) as? [String: Any])
        archive["version"] = 2; archive.removeValue(forKey: "sync")
        let old = try JSONSerialization.data(withJSONObject: archive)
        try old.write(to: path)
        let upgraded = HistoryRepository(directory: dir)
        #expect(try await upgraded.load(policy: HistoryPolicy()).entries.map(\.id) == [entry.id])
        #expect(try Data(contentsOf: dir.appendingPathComponent("history-before-icloud.json")) == old)
        #expect(try await upgraded.syncLedger().pending.isEmpty)
    }
    @Test func capturePreferenceOverridesQueuedConfigurationWithoutChangingIt() async throws {
        let dir = try temporaryHistory(); defer { try? FileManager.default.removeItem(at: dir) }
        let repo = try await syncRepo(dir, name: "A")
        let local = try await repo.insert(syncCapture("off at capture time"), enrollForSync: false).entries[0]
        #expect(try await repo.syncLedger().pending.isEmpty)
        #expect(try await repo.syncLedger().autoEnroll)
        _ = try await repo.insert(syncCapture("on again"), enrollForSync: true)
        #expect(try await repo.syncLedger().eligible.count == 1)
        #expect(try await !repo.syncLedger().eligible.contains(local.id))
    }

    @Test func existingHistoryIsLocalUntilExplicitMergeAndFilesNeverUpload() async throws {
        let dir = try temporaryHistory(); defer { try? FileManager.default.removeItem(at: dir) }
        let repo = HistoryRepository(directory: dir)
        _ = try await repo.load(policy: HistoryPolicy())
        let old = try await repo.insert(syncCapture("legacy private text")).entries[0]
        _ = try await repo.configureSync(enabled: true, deviceName: "Mac A")
        _ = try await repo.bindSyncAccount("A", generation: "g1")
        _ = try await repo.rename(old.id, title: "still local")
        _ = try await repo.insert(ClipboardCapture(content: .files(["/private/local-only.txt"]), source: CaptureSource(name: "Finder", bundleID: nil)))
        #expect(try await repo.syncLedger().pending.isEmpty)
        _ = try await repo.insert(syncCapture("new shared text"))
        #expect(try await repo.syncLedger().eligible.count == 1)
        _ = try await repo.enrollExisting()
        let ops = try await repo.syncPending(account: "A", generation: "g1")
        #expect(Set(ops.compactMap { $0.operation.entry?.text }) == ["legacy private text", "new shared text"])
        #expect(ops.allSatisfy { $0.operation.entry?.filePaths.isEmpty != false })
    }
    @Test func knownBoardOrderChangesWhileDisabledRemainQueued() async throws {
        let dir = try temporaryHistory(); defer { try? FileManager.default.removeItem(at: dir) }
        let repo = try await syncRepo(dir, name: "A")
        let first = Pinboard(name: "First"), second = Pinboard(name: "Second")
        _ = try await repo.savePinboard(first); _ = try await repo.savePinboard(second)
        let ledger = try await repo.syncLedger()
        _ = try await repo.acknowledgeSync(ledger.pending, account: "A", generation: "g1")
        _ = try await repo.configureSync(enabled: false, deviceName: "A")
        _ = try await repo.movePinboard(second.id, by: -1)
        let pending = try await repo.syncPending(account: "A", generation: "g1")
        #expect(pending.contains { $0.operation.boardOrder == [second.id, first.id] })
    }
    @Test func outboxSurvivesRestartAndAcknowledgementIsIdempotent() async throws {
        let dir = try temporaryHistory(); defer { try? FileManager.default.removeItem(at: dir) }
        let a = try await syncRepo(dir, name: "A")
        _ = try await a.insert(syncCapture("offline"))
        let ids = try await a.syncLedger().pending
        let restarted = HistoryRepository(directory: dir)
        _ = try await restarted.load(policy: HistoryPolicy())
        #expect(try await restarted.syncLedger().pending == ids)
        _ = try await restarted.acknowledgeSync(ids, account: "A", generation: "g1")
        _ = try await restarted.acknowledgeSync(ids, account: "A", generation: "g1")
        #expect(try await restarted.syncLedger().pending.isEmpty)
    }
    @Test func textRichTextAndImageRoundTripWithoutChangingPayload() async throws {
        let dir = try temporaryHistory(); defer { try? FileManager.default.removeItem(at: dir) }
        let a = try await syncRepo(dir.appendingPathComponent("a"), name: "Mac A")
        let b = try await syncRepo(dir.appendingPathComponent("b"), name: "Mac B")
        var capture = syncCapture("Arabic مرحبًا / 日本語 / 한국어")
        capture.richTextData = Data("{\\rtf1 test}".utf8)
        _ = try await a.insert(capture)
        _ = try await a.insert(syncCapture("https://example.com"))
        _ = try await a.insert(ClipboardCapture(content: .image(try examplePNG()), source: CaptureSource(name: "Image", bundleID: nil)))
        let result = try await deliver(a, b)
        #expect(result.entries.count == 3)
        #expect(result.entries.first { $0.kind == .text }?.richTextData == capture.richTextData)
        let image = try #require(result.entries.first { $0.kind == .image })
        #expect(try Data(contentsOf: a.imageURL(for: image.id)) == Data(contentsOf: b.imageURL(for: image.id)))
        #expect(FileManager.default.fileExists(atPath: b.imageURL(for: image.id, thumbnail: true).path))
        #expect(result.entries.allSatisfy { $0.originDeviceName == "Mac A" })
        let all = try await a.syncLedger().operations.values.map { SyncTransfer(operation: $0) }.filter { $0.operation.entry?.kind != .image }
        let replay = try await b.applySyncPage(SyncPage(changes: all, token: Data([2]), more: false), account: "A", generation: "g1")
        #expect(replay.entries.count == 3)
    }
    @Test func concurrentFieldsAndMembershipsConverge() async throws {
        let dir = try temporaryHistory(); defer { try? FileManager.default.removeItem(at: dir) }
        let a = try await syncRepo(dir.appendingPathComponent("a"), name: "A"), b = try await syncRepo(dir.appendingPathComponent("b"), name: "B")
        let entry = try await a.insert(syncCapture("shared")).entries[0]
        _ = try await deliver(a, b)
        _ = try await a.rename(entry.id, title: "renamed by A")
        _ = try await b.toggleFavorite(entry.id)
        let boardA = Pinboard(name: "Board A"), boardB = Pinboard(name: "Board B", color: "red")
        _ = try await a.savePinboard(boardA); _ = try await a.pin(entry.id, to: boardA.id)
        _ = try await b.savePinboard(boardB); _ = try await b.pin(entry.id, to: boardB.id)
        _ = try await deliver(a, b)
        let merged = try await deliver(b, a)
        let result = try #require(merged.entries.first)
        #expect(result.customTitle == "renamed by A" && result.isFavorite)
        #expect(Set(result.pinboardIDs ?? []) == [boardA.id, boardB.id])
        #expect(Set(merged.pinboards.map(\.id)) == [boardA.id, boardB.id])
    }
    @Test func concurrentTextVersionsCanBeRecoveredAndDeletionWins() async throws {
        let dir = try temporaryHistory(); defer { try? FileManager.default.removeItem(at: dir) }
        let a = try await syncRepo(dir.appendingPathComponent("a"), name: "A"), b = try await syncRepo(dir.appendingPathComponent("b"), name: "B")
        let entry = try await a.insert(syncCapture("original")).entries[0]
        _ = try await deliver(a, b)
        _ = try await a.editText(entry.id, text: "A edit")
        _ = try await b.editText(entry.id, text: "B edit")
        _ = try await deliver(a, b); _ = try await deliver(b, a)
        let heads = try await a.syncLedger().contentHeads(for: entry.id)
        #expect(Set(heads.compactMap { $0.entry?.text }) == ["A edit", "B edit"])
        let recovered = try await a.restoreSyncVersion(heads[0].id)
        #expect(recovered.entries.count == 2)
        #expect(recovered.entries.contains { $0.id != entry.id && $0.text == heads[0].entry?.text })
        _ = try await a.remove(entry.id)
        _ = try await b.editText(entry.id, text: "stale offline edit")
        _ = try await deliver(a, b)
        let final = try await deliver(b, a)
        #expect(!final.entries.contains { $0.id == entry.id })
        #expect(try await a.syncLedger().versions.contains { $0.entry?.text == "stale offline edit" })
    }
    @Test func unfavoriteExpiredItemStillPublishesItsChangeBeforeLocalEviction() async throws {
        let dir = try temporaryHistory(); defer { try? FileManager.default.removeItem(at: dir) }
        let a = try await syncRepo(dir.appendingPathComponent("a"), name: "A")
        let b = try await syncRepo(dir.appendingPathComponent("b"), name: "B")
        let old = Date().addingTimeInterval(-40 * 86400)
        var capture = syncCapture("old favorite"); capture.date = old
        let item = try await a.insert(capture, now: old).entries[0]
        _ = try await a.toggleFavorite(item.id)
        _ = try await b.updatePolicy(HistoryPolicy(retentionDays: 0))
        _ = try await deliver(a, b)
        let changed = try await a.toggleFavorite(item.id)
        #expect(changed.entries.contains { $0.id == item.id && !$0.isFavorite })
        let remote = try await deliver(a, b)
        #expect(remote.entries.contains { $0.id == item.id && !$0.isFavorite })
        #expect(try await a.enforce().entries.isEmpty)
    }
    @Test func retentionNeverPublishesDeletesAndProtectsUnsentData() async throws {
        let dir = try temporaryHistory(); defer { try? FileManager.default.removeItem(at: dir) }
        let repo = try await syncRepo(dir, name: "A")
        let entry = try await repo.insert(syncCapture("unsent")).entries[0]
        let future = Date().addingTimeInterval(90 * 86400)
        #expect(try await repo.enforce(now: future).entries.contains { $0.id == entry.id })
        let ids = try await repo.syncLedger().pending
        _ = try await repo.acknowledgeSync(ids, account: "A", generation: "g1")
        #expect(try await repo.enforce(now: future).entries.isEmpty)
        #expect(try await repo.syncLedger().pending.isEmpty)
        let noChanges = try await repo.applySyncPage(SyncPage(changes: [], token: Data([1]), more: false), account: "A", generation: "g1")
        #expect(noChanges.entries.isEmpty)
    }
    @Test func pendingImageSurvivesDeleteUntilUploadsAreAcknowledged() async throws {
        let dir = try temporaryHistory(); defer { try? FileManager.default.removeItem(at: dir) }
        let repo = try await syncRepo(dir, name: "A")
        let image = try await repo.insert(ClipboardCapture(content: .image(try examplePNG()), source: CaptureSource(name: "Image", bundleID: nil))).entries[0]
        _ = try await repo.remove(image.id)
        #expect(FileManager.default.fileExists(atPath: repo.imageURL(for: image.id).path))
        let batch = try await repo.syncPending(account: "A", generation: "g1")
        #expect(batch.contains { $0.image != nil })
        _ = try await repo.acknowledgeSync(Set(batch.map { $0.operation.id }), account: "A", generation: "g1")
        #expect(!FileManager.default.fileExists(atPath: repo.imageURL(for: image.id).path))
    }
    @Test func disabledNewItemsStayLocalButExistingEditsResume() async throws {
        let dir = try temporaryHistory(); defer { try? FileManager.default.removeItem(at: dir) }
        let repo = try await syncRepo(dir, name: "A")
        let shared = try await repo.insert(syncCapture("shared")).entries[0]
        _ = try await repo.acknowledgeSync(try await repo.syncLedger().pending, account: "A", generation: "g1")
        _ = try await repo.configureSync(enabled: false, deviceName: "A")
        _ = try await repo.insert(syncCapture("private while disabled"))
        _ = try await repo.rename(shared.id, title: "offline change")
        _ = try await repo.configureSync(enabled: true, deviceName: "A")
        let ops = try await repo.syncPending(account: "A", generation: "g1")
        #expect(ops.count == 1 && ops[0].operation.entry?.id == shared.id)
    }
    @Test func accountSwitchRequiresExplicitDetachAndNeverEnrollsOldData() async throws {
        let dir = try temporaryHistory(); defer { try? FileManager.default.removeItem(at: dir) }
        let repo = try await syncRepo(dir, name: "A")
        _ = try await repo.insert(syncCapture("account A secret"))
        await #expect(throws: SyncFailure.accountChanged) { try await repo.bindSyncAccount("B", generation: "b1") }
        #expect(try await repo.syncLedger().accountID == "A")
        _ = try await repo.detachSyncAccount()
        let local = try await repo.bindSyncAccount("B", generation: "b1")
        #expect(local.entries.count == 1)
        #expect(try await repo.syncLedger().pending.isEmpty)
        _ = try await repo.rename(local.entries[0].id, title: "A still stays local")
        #expect(try await repo.syncLedger().pending.isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path).contains { $0.hasPrefix("SyncAccountBackup-") })
    }
    @Test func generationResetRejectsOfflineResurrectionAndPreservesLocalOnly() async throws {
        let dir = try temporaryHistory(); defer { try? FileManager.default.removeItem(at: dir) }
        let repo = HistoryRepository(directory: dir)
        _ = try await repo.load(policy: HistoryPolicy())
        _ = try await repo.insert(syncCapture("local only"))
        _ = try await repo.configureSync(enabled: true, deviceName: "A")
        _ = try await repo.bindSyncAccount("A", generation: "g1")
        _ = try await repo.insert(syncCapture("old cloud"))
        let stale = try await repo.syncPending(account: "A", generation: "g1")
        let reset = try await repo.bindSyncAccount("A", generation: "g2")
        #expect(reset.entries.map(\.text) == ["local only"])
        let result = try await repo.applySyncPage(SyncPage(changes: stale, token: Data([1]), more: false), account: "A", generation: "g2")
        #expect(result.entries.map(\.text) == ["local only"])
        #expect(try await repo.syncLedger().pending.isEmpty)
    }
    @Test func atomicFailureAndInvalidDownloadNeverAdvanceCheckpoint() async throws {
        let dir = try temporaryHistory(); defer { try? FileManager.default.removeItem(at: dir) }
        let a = try await syncRepo(dir.appendingPathComponent("a"), name: "A"), b = try await syncRepo(dir.appendingPathComponent("b"), name: "B")
        _ = try await a.insert(ClipboardCapture(content: .image(try examplePNG()), source: CaptureSource(name: "Image", bundleID: nil)))
        var changes = try await a.syncPending(account: "A", generation: "g1"); changes[0].image = Data("broken".utf8)
        await #expect(throws: (any Error).self) { try await b.applySyncPage(SyncPage(changes: changes, token: Data([99]), more: false), account: "A", generation: "g1") }
        #expect(try await b.syncLedger().token == nil)
        #expect(try await b.syncLedger().operations.isEmpty)
        let archive = dir.appendingPathComponent("a/history.json"), backup = dir.appendingPathComponent("a/saved.json")
        try FileManager.default.moveItem(at: archive, to: backup)
        try FileManager.default.createDirectory(at: archive, withIntermediateDirectories: false)
        let old = try await a.syncLedger().pending
        await #expect(throws: (any Error).self) { try await a.insert(syncCapture("must not enqueue")) }
        #expect(try await a.syncLedger().pending == old)
    }
    @Test func operationsHaveCanonicalEncodingAcrossSetOrderAndFutureSchemaIsRejected() throws {
        let id = UUID(), device = UUID()
        var a = SyncOperation(entityID: id, deviceID: device, deviceName: "A", clock: 1, generation: "g1", fields: ["favorite", "title", "content"])
        a.parents = [UUID(), UUID()]
        var b = a; b.fields = Set(a.fields.reversed()); b.parents = Set(a.parents.reversed())
        let encoder = JSONEncoder(); encoder.outputFormatting = .sortedKeys
        #expect(try encoder.encode(a) == encoder.encode(b))
        b.schema = 3
        #expect(throws: SyncFailure.newerVersion) { try b.validate() }
    }
}

private actor MemoryCloud: SyncTransport {
    var online = true
    var records: [SyncTransfer] = []
    var sendCount = 0
    func setOnline(_ value: Bool) { online = value }
    func account() throws -> String { if !online { throw SyncFailure.offline }; return "A" }
    func prepare(account: String) throws -> String { _ = try self.account(); return "g1" }
    func fetch(account: String, token: Data?) throws -> SyncPage {
        _ = try self.account()
        let index = token.flatMap { String(data: $0, encoding: .utf8) }.flatMap(Int.init) ?? 0
        return SyncPage(changes: Array(records.dropFirst(index)), token: Data(String(records.count).utf8), more: false)
    }
    func send(account: String, changes: [SyncTransfer]) throws -> Set<UUID> {
        _ = try self.account(); sendCount += 1
        // Deliberately acknowledge one record at a time to exercise partial success.
        guard let first = changes.first else { return [] }
        if !records.contains(where: { $0.operation.id == first.operation.id }) { records.append(first) }
        return [first.operation.id]
    }
    func reset(account: String, generation: String) -> String { records = []; return "g2" }
}

@MainActor struct SyncCoordinatorTests {
    private func wait(_ predicate: () -> Bool) async throws {
        for _ in 0..<300 { if predicate() { return }; try await Task.sleep(for: .milliseconds(10)) }
        #expect(predicate())
    }
    @Test func defaultOnExplicitOffPersistsWithoutNetworkAndMissingConfigurationIsHonest() async throws {
        let dir = try temporaryHistory(); defer { try? FileManager.default.removeItem(at: dir) }
        let domain = "PasteSyncTest." + UUID().uuidString
        let prefs = UserDefaults(suiteName: domain)!; defer { prefs.removePersistentDomain(forName: domain) }
        let repository = HistoryRepository(directory: dir); _ = try await repository.load(policy: HistoryPolicy())
        let sync = SyncCoordinator(repository: repository, defaults: prefs, transport: nil)
        #expect(sync.enabled && sync.status == .problem(.configuration))
        sync.start(); sync.setEnabled(false)
        try await wait { sync.status == .off }
        let restarted = SyncCoordinator(repository: repository, defaults: prefs, transport: nil)
        #expect(!restarted.enabled && restarted.status == .off)
        sync.stop()
    }
    @Test func rapidPreferenceChangesKeepFinalOffState() async throws {
        let dir = try temporaryHistory(); defer { try? FileManager.default.removeItem(at: dir) }
        let domain = "PasteSyncTest." + UUID().uuidString
        let prefs = UserDefaults(suiteName: domain)!; defer { prefs.removePersistentDomain(forName: domain) }
        let repository = try await syncRepo(dir, name: "A")
        let sync = SyncCoordinator(repository: repository, defaults: prefs, transport: MemoryCloud())
        sync.setEnabled(false); sync.setEnabled(true); sync.setEnabled(false)
        try await Task.sleep(for: .milliseconds(40))
        #expect(sync.status == .off && !sync.enabled)
        #expect(try await !repository.syncLedger().autoEnroll)
    }
    @Test func offlineRetryPartialSuccessAndDisableStopScheduling() async throws {
        let dir = try temporaryHistory(); defer { try? FileManager.default.removeItem(at: dir) }
        let domain = "PasteSyncTest." + UUID().uuidString
        let prefs = UserDefaults(suiteName: domain)!
        defer { prefs.removePersistentDomain(forName: domain) }
        let repository = try await syncRepo(dir, name: "A")
        _ = try await repository.insert(syncCapture("one")); _ = try await repository.insert(syncCapture("two"))
        let cloud = MemoryCloud(); await cloud.setOnline(false)
        let sync = SyncCoordinator(repository: repository, defaults: prefs, transport: cloud)
        sync.start(); defer { sync.stop() }
        try await wait { sync.status == .problem(.offline) }
        #expect(try await repository.syncLedger().pending.count == 2)
        await cloud.setOnline(true); sync.retry()
        try await wait { sync.status == .synced }
        #expect(try await repository.syncLedger().pending.isEmpty)
        #expect(await cloud.sendCount == 2)
        sync.setEnabled(false)
        try await Task.sleep(for: .milliseconds(30))
        sync.retry(); sync.localChanges()
        #expect(await cloud.sendCount == 2)
        #expect(sync.status == .off)
    }
}
