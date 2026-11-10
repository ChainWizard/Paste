import Foundation
import Testing
@testable import PasteCore

struct SearchIndexTests {
    private func entry(_ text: String, source: String = "来源") -> ClipboardEntry {
        ClipboardEntry(kind: .text, text: text, capturedAt: .now, source: CaptureSource(name: source, bundleID: nil), fingerprint: "test", byteCount: text.utf8.count)
    }
    @Test func foldedIndexPreservesUnicodeTokensAndEmbeddedNull() async throws {
        let values = [entry("中文 Café STRASSE e\u{301}"), entry("prefix\0suffix"), entry("全角 ABC")]
        let index = HistorySearchIndex()
        try await index.prepare(values)
        for (query, expected) in [("中文 cafe", values[0].id), ("strasse é", values[0].id), ("fix\0suf", values[1].id), ("abc", values[2].id)] {
            let result = try await index.filter(values, order: nil, query: query, favoritesOnly: false, kind: "全部")
            #expect(result.map(\.id) == [expected])
        }
        #expect(try await index.filter(values, order: nil, query: "匹配不存在", favoritesOnly: false, kind: "全部").isEmpty)
    }
    @Test func changedSourcesContentAndRemovedEntriesInvalidateCachedDocuments() async throws {
        var first = entry("原来的文本", source: "旧应用")
        let second = entry("另一条")
        let index = HistorySearchIndex()
        try await index.prepare([first, second])
        first.source.name = "新应用"; first.text = "修改后的文本"; first.isFavorite = true
        let matches = try await index.filter([first], order: [second.id, first.id], query: "新应用 修改", favoritesOnly: true, kind: "文本")
        #expect(matches.map(\.id) == [first.id])
        #expect(try await index.filter([first], order: nil, query: "旧应用", favoritesOnly: false, kind: "全部").isEmpty)
        #expect(try await index.filter([], order: nil, query: "另一条", favoritesOnly: false, kind: "全部").isEmpty)
    }
    @Test func cancelledQueriesStopBeforeScanningTheCorpus() async throws {
        let index = HistorySearchIndex()
        let values = [entry(String(repeating: "大段文字", count: 1000))]
        let task = Task {
            // Cancellation is deliberately already set when entering the actor.
            withUnsafeCurrentTask { $0?.cancel() }
            return try await index.filter(values, order: nil, query: "文字", favoritesOnly: false, kind: "全部")
        }
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(try await index.filter(values, order: nil, query: "文字", favoritesOnly: false, kind: "全部").count == 1)
    }
}
