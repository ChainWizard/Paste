import Foundation
import Testing
@testable import PasteCore

@Suite struct PinboardTests {
    @Test func pinsProtectHistoryAndPreserveOrderingAcrossRestart() async throws {
        let directory = try temporaryHistory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let repo = HistoryRepository(directory: directory)
        _ = try await repo.load(policy: HistoryPolicy(retentionDays: 0))
        let source = CaptureSource(name: "Fixture", bundleID: nil)
        var snapshot = try await repo.insert(ClipboardCapture(content: .text("First"), source: source, date: .now.addingTimeInterval(-86400 * 90)))
        let first = try #require(snapshot.entries.first?.id)
        snapshot = try await repo.insert(ClipboardCapture(content: .text("Second"), source: source))
        let second = try #require(snapshot.entries.first?.id)
        let board = Pinboard(name: "常用", color: "purple")
        _ = try await repo.savePinboard(board)
        _ = try await repo.pin(first, to: board.id)
        _ = try await repo.pin(second, to: board.id, before: first)
        snapshot = try await repo.updatePolicy(HistoryPolicy(retentionDays: 1))
        #expect(snapshot.entries.count == 2)
        snapshot = try await repo.clear(includeFavorites: false)
        #expect(snapshot.entries.count == 2)
        #expect(snapshot.pinboards.first?.order == [second, first])
        let restored = HistoryRepository(directory: directory)
        snapshot = try await restored.load(policy: HistoryPolicy())
        #expect(snapshot.pinboards.first == Pinboard(id: board.id, name: "常用", color: "purple", order: [second, first]))
        #expect(snapshot.entries.allSatisfy { $0.isProtected })
        snapshot = try await restored.removePinboard(board.id)
        #expect(snapshot.entries.count == 2 && snapshot.pinboards.isEmpty)
        #expect(snapshot.entries.allSatisfy { !$0.isProtected })
        snapshot = try await restored.enforce()
        #expect(snapshot.entries.map(\.id) == [second])
    }

    @Test func droppedBoardsMoveRelativeToTargetAndPersistWithoutChangingMembers() async throws {
        let directory = try temporaryHistory(); defer { try? FileManager.default.removeItem(at: directory) }
        let repo = HistoryRepository(directory: directory)
        _ = try await repo.load(policy: HistoryPolicy())
        _ = try await repo.configureSync(enabled: true, deviceName: "Fixture")
        _ = try await repo.bindSyncAccount("test", generation: "g")
        let a = Pinboard(name: "A"), b = Pinboard(name: "B", rule: SmartRule(kind: .color)), c = Pinboard(name: "C")
        for board in [a,b,c] { _ = try await repo.savePinboard(board) }
        let record = try await repo.insert(ClipboardCapture(content: .text("#123"), source: CaptureSource(name: "Fixture", bundleID: nil))).entries[0]
        let pinned = try await repo.pin(record.id, to: a.id)
        let moved = try await repo.movePinboard(c.id, relativeTo: a.id, after: false)
        #expect(moved.pinboards.map(\.id) == [c.id,a.id,b.id])
        #expect(moved.entries == pinned.entries && moved.pinboards.first(where: { $0.id == a.id })?.order == [record.id])
        let after = try await repo.movePinboard(c.id, relativeTo: b.id, after: true)
        #expect(after.pinboards.map(\.id) == [a.id,b.id,c.id])
        let smart = try await repo.movePinboard(b.id, relativeTo: a.id, after: false)
        #expect(smart.pinboards.map(\.id) == [b.id,a.id,c.id])
        #expect(smart.pinboards[0].rule == b.rule)
        for (source,target) in [(a.id,a.id),(UUID(),a.id),(a.id,UUID())] {
            let unchanged = try await repo.movePinboard(source, relativeTo: target, after: true)
            #expect(unchanged.revision == smart.revision && unchanged.pinboards == smart.pinboards)
        }
        let restored = try await HistoryRepository(directory: directory).load(policy: HistoryPolicy())
        #expect(restored.pinboards == smart.pinboards && restored.entries == pinned.entries)
        let pending = try await repo.syncPending(account: "test", generation: "g", limit: 1000)
        #expect(pending.contains { $0.operation.boardOrder == [b.id,a.id,c.id] })
    }

    @Test func editingAndAliasPreserveIdentityAndPayload() async throws {
        let directory = try temporaryHistory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let repo = HistoryRepository(directory: directory)
        _ = try await repo.load(policy: HistoryPolicy())
        let inserted = try await repo.insert(ClipboardCapture(content: .text("Original"), source: CaptureSource(name: "Fixture", bundleID: nil)))
        let id = try #require(inserted.entries.first?.id)
        _ = try await repo.rename(id, title: "常用名称")
        var snapshot = try await repo.editText(id, text: "https://example.com")
        let entry = try #require(snapshot.entries.first)
        #expect(entry.id == id && entry.title == "常用名称" && entry.text == "https://example.com" && entry.kind == .link)
        #expect(entry.matches("常用"))
        snapshot = try await repo.rename(id, title: "")
        #expect(snapshot.entries.first?.title == "example.com")
        do { _ = try await repo.editText(id, text: String(repeating: "a", count: 1_048_577)); Issue.record("Oversized edit accepted") } catch {}
        let restored = try await HistoryRepository(directory: directory).load(policy: HistoryPolicy())
        #expect(restored.entries.first?.text == "https://example.com")
    }

    @Test func legacyArchiveWithoutBoardFieldsStillLoads() async throws {
        let directory = try temporaryHistory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let repo = HistoryRepository(directory: directory)
        _ = try await repo.load(policy: HistoryPolicy())
        _ = try await repo.insert(ClipboardCapture(content: .text("Legacy"), source: CaptureSource(name: "Fixture", bundleID: nil)))
        let file = directory.appendingPathComponent("history.json")
        var json = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        json.removeValue(forKey: "pinboards")
        json["version"] = 1
        try JSONSerialization.data(withJSONObject: json).write(to: file)
        let snapshot = try await HistoryRepository(directory: directory).load(policy: HistoryPolicy())
        #expect(snapshot.entries.first?.text == "Legacy" && snapshot.pinboards.isEmpty)
        #expect(FileManager.default.fileExists(atPath: directory.appendingPathComponent("history-v1-backup.json").path))
    }
}
