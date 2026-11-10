import AppKit
import Testing
@testable import PasteCore

struct BrowsingTests {
    private func entry(_ kind: ContentKind = .text, text: String = "", paths: [String] = [], favorite: Bool = false) -> ClipboardEntry {
        ClipboardEntry(kind: kind, text: text, filePaths: paths, capturedAt: .now,
                       source: CaptureSource(name: "测试应用", bundleID: nil), isFavorite: favorite, fingerprint: UUID().uuidString, byteCount: text.utf8.count)
    }

    @Test func searchCombinesTypeFavoriteTokensAndFrozenOrder() {
        let first = entry(text: "中文界面 Swift Café", favorite: true)
        let second = entry(.link, text: "https://example.com/Swift")
        let third = entry(.files, paths: ["/tmp/界面设计.pdf"], favorite: true)
        let fresh = entry(text: "稍后复制的新内容")
        let all = [fresh, first, second, third]
        #expect(HistorySearch.filter(all, order: [third.id, second.id, first.id], query: "", favoritesOnly: false, kind: "全部").map(\.id) == [third.id, second.id, first.id])
        #expect(HistorySearch.filter(all, order: nil, query: "中文 CAFE", favoritesOnly: true, kind: "文本").map(\.id) == [first.id])
        #expect(HistorySearch.filter(all, order: nil, query: "界面 PDF", favoritesOnly: true, kind: "文件").map(\.id) == [third.id])
        #expect(HistorySearch.filter(all, order: nil, query: "swift", favoritesOnly: true, kind: "链接").isEmpty)
        #expect(HistorySearch.filter([first], order: [second.id, first.id], query: "", favoritesOnly: false, kind: "全部").map(\.id) == [first.id])
    }

    @MainActor @Test func writingPreservesContentTypesAndDoesNotRecapture() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("PasteWriter-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("文件.txt")
        try Data("original".utf8).write(to: file)
        let imageURL = directory.appendingPathComponent("image.png")
        let bitmap = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 4, pixelsHigh: 4, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let png = try #require(bitmap.representation(using: .png, properties: [:]))
        try png.write(to: imageURL)
        let board = NSPasteboard(name: .init("PasteWriter-\(UUID())"))
        defer { board.releaseGlobally() }
        var captures = 0
        let monitor = ClipboardMonitor(pasteboard: board, onCapture: { _ in captures += 1 }, onError: { Issue.record("Unexpected error: \($0)") })
        for item in [entry(text: "中文文本"), entry(.link, text: "https://example.com"), entry(.image), entry(.files, paths: [file.path])] {
            let payload = try await ClipboardPayload.prepare(item, imageURL: imageURL)
            let change = try payload.write(to: board)
            #expect(change == board.changeCount)
            switch item.kind {
            case .text, .link: #expect(board.string(forType: .string) == item.text)
            case .image: #expect(board.data(forType: .png) == png)
            case .files:
                let urls = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
                #expect(urls == [file])
            }
            monitor.discardCurrentChange(); monitor.poll()
        }
        #expect(captures == 0)
        #expect(try String(contentsOf: file, encoding: .utf8) == "original")
    }

    @MainActor @Test func missingFilesAndImagePreservePreviousClipboard() async throws {
        let board = NSPasteboard(name: .init("PasteWriter-\(UUID())"))
        defer { board.releaseGlobally() }
        board.setString("保留当前剪贴板", forType: .string)
        let missing = URL(fileURLWithPath: "/tmp/PasteMissing-\(UUID())")
        for item in [entry(.files, paths: [missing.path]), entry(.image)] {
            do {
                let payload = try await ClipboardPayload.prepare(item, imageURL: missing)
                try payload.write(to: board)
                Issue.record("Expected unavailable content to fail")
            } catch { #expect(board.string(forType: .string) == "保留当前剪贴板") }
        }
    }
}
