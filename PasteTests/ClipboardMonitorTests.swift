import AppKit
import Testing
@testable import PasteCore

@MainActor @Suite struct ClipboardMonitorTests {
    @Test func startupPauseResumeAndOwnWriteBaselines() throws {
        let board = NSPasteboard(name: .init("PasteTests-\(UUID())"))
        defer { board.releaseGlobally() }
        board.setString("启动之前", forType: .string)
        var received: [ClipboardCapture] = []
        let monitor = ClipboardMonitor(pasteboard: board, sourceProvider: { CaptureSource(name: "测试", bundleID: nil) }, onCapture: { received.append($0) }, onError: { Issue.record("Unexpected monitor failure: \($0)") })
        monitor.poll()
        #expect(received.isEmpty)
        board.clearContents(); board.setString("新的内容", forType: .string)
        monitor.poll(); monitor.poll()
        #expect(received.count == 1)
        monitor.setPaused(true)
        board.clearContents(); board.setString("暂停期间", forType: .string)
        monitor.poll()
        board.clearContents(); board.setString("恢复前最后一次", forType: .string)
        monitor.setPaused(false); monitor.poll()
        #expect(received.count == 1)
        board.clearContents(); board.setString("自己的写入", forType: .string)
        monitor.discardCurrentChange(); monitor.poll()
        #expect(received.count == 1)
        board.clearContents(); board.setString("恢复后的内容", forType: .string)
        monitor.poll()
        #expect(received.count == 2)
    }

    @Test func sensitiveAndExcludedSourcesAreIgnored() {
        let board = NSPasteboard(name: .init("PasteTests-\(UUID())"))
        defer { board.releaseGlobally() }
        var source = CaptureSource(name: "测试", bundleID: "test.app")
        var count = 0
        let monitor = ClipboardMonitor(pasteboard: board, sourceProvider: { source }, onCapture: { _ in count += 1 }, onError: { Issue.record("Unexpected monitor failure: \($0)") })
        for marker in ClipboardMonitor.sensitiveTypes {
            board.clearContents(); board.setString("敏感", forType: .string); board.setData(Data(), forType: .init(marker))
            monitor.poll()
        }
        #expect(count == 0)
        monitor.excludedBundleIDs = ["test.app"]
        board.clearContents(); board.setString("排除", forType: .string); monitor.poll()
        #expect(count == 0)
        monitor.excludedBundleIDs = []
        source.bundleID = "com.apple.Passwords"
        board.clearContents(); board.setString("密码", forType: .string); monitor.poll()
        #expect(count == 0)
        source.bundleID = "normal.app"
        board.clearContents(); board.setString("允许", forType: .string); monitor.poll()
        #expect(count == 1)
    }

    @Test func filesAndImagesAreCapturedWithoutFlatteningToText() throws {
        let board = NSPasteboard(name: .init("PasteTests-\(UUID())"))
        defer { board.releaseGlobally() }
        var captures: [ClipboardCapture] = []
        let monitor = ClipboardMonitor(pasteboard: board, onCapture: { captures.append($0) }, onError: { Issue.record("Unexpected monitor failure: \($0)") })
        board.clearContents()
        board.writeObjects([NSURL(fileURLWithPath: "/tmp/a.txt"), NSURL(fileURLWithPath: "/tmp/b.txt")])
        monitor.poll()
        if case let .files(paths) = captures.first?.content { #expect(paths == ["/tmp/a.txt", "/tmp/b.txt"]) }
        else { Issue.record("file references were not captured") }
        board.clearContents(); board.setData(try examplePNG(), forType: .png); monitor.poll()
        if case .image = captures.last?.content {} else { Issue.record("image was not captured") }
        #expect(captures.count == 2)
    }
}
