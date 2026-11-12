import AppKit
import Testing
@testable import PasteCore

@MainActor @Suite struct ClipboardPreferencesTests {
    @Test func richTextCapturePersistsAndPlainTextOutputStripsFormatting() async throws {
        let directory = try temporaryHistory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let board = NSPasteboard(name: .init("RichFixture-\(UUID())"))
        defer { board.releaseGlobally() }
        let attributed = NSAttributedString(string: "保留格式", attributes: [.font: NSFont.boldSystemFont(ofSize: 20), .foregroundColor: NSColor.red])
        let rtf = try attributed.data(from: NSRange(location: 0, length: attributed.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
        var captured: ClipboardCapture?
        let monitor = ClipboardMonitor(pasteboard: board, onCapture: { captured = $0 }, onError: { Issue.record("Unexpected error: \($0)") })
        let item = NSPasteboardItem(); item.setString(attributed.string, forType: .string); item.setData(rtf, forType: .rtf)
        board.clearContents(); board.writeObjects([item]); monitor.poll()
        let capture = try #require(captured)
        #expect(capture.richTextData == rtf)
        let repo = HistoryRepository(directory: directory)
        _ = try await repo.load(policy: HistoryPolicy())
        _ = try await repo.insert(capture)
        let snapshot = try await HistoryRepository(directory: directory).load(policy: HistoryPolicy())
        let entry = try #require(snapshot.entries.first)
        #expect(entry.richTextData == rtf && entry.byteCount == rtf.count + attributed.string.utf8.count)
        let original = try await ClipboardPayload.prepare(entry, imageURL: repo.imageURL(for: entry.id))
        try original.write(to: board)
        #expect(board.data(forType: .rtf) == rtf && board.string(forType: .string) == attributed.string)
        let plain = try await ClipboardPayload.prepare(entry, imageURL: repo.imageURL(for: entry.id), plainText: true)
        try plain.write(to: board)
        #expect(board.data(forType: .rtf) == nil && board.string(forType: .string) == attributed.string)
        let edited = try await repo.editText(entry.id, text: "编辑后")
        #expect(edited.entries.first?.richTextData == nil)
    }

    @Test func privacySwitchesApplyIndependentlyAndResetBaseline() {
        let board = NSPasteboard(name: .init("PrivacyFixture-\(UUID())"))
        defer { board.releaseGlobally() }
        var count = 0
        let monitor = ClipboardMonitor(pasteboard: board, sourceProvider: { CaptureSource(name: "Fixture", bundleID: nil) }, onCapture: { _ in count += 1 }, onError: { Issue.record("Unexpected error: \($0)") })
        func write(_ marker: String) {
            board.clearContents(); board.setString("Fixture", forType: .string); board.setData(Data(), forType: .init(marker))
        }
        write("org.nspasteboard.ConcealedType"); monitor.poll(); #expect(count == 0)
        monitor.ignoreConfidential = false; monitor.poll(); #expect(count == 0)
        write("org.nspasteboard.ConcealedType"); monitor.poll(); #expect(count == 1)
        write("org.nspasteboard.TransientType"); monitor.poll(); #expect(count == 1)
        monitor.ignoreTransient = false
        write("org.nspasteboard.TransientType"); monitor.poll(); #expect(count == 2)
        monitor.ignoreConfidential = true
        write("org.nspasteboard.ConcealedType"); monitor.poll(); #expect(count == 2)
    }
}
