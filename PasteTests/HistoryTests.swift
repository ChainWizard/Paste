import Foundation
import Testing
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
@testable import PasteCore

func temporaryHistory() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("PasteTests-\(UUID())")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

func examplePNG(width: Int = 800, height: Int = 600) throws -> Data {
    let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
        bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.7, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    let image = try #require(context.makeImage())
    let data = NSMutableData()
    let destination = try #require(CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, nil)
    #expect(CGImageDestinationFinalize(destination))
    return data as Data
}

private func capture(_ content: CapturedContent, date: Date = Date(), source: String = "测试应用") -> ClipboardCapture {
    ClipboardCapture(content: content, source: CaptureSource(name: source, bundleID: "test.app"), date: date)
}

@Suite struct HistoryTests {
    @Test func fourKindsSurviveRestartAndFilesRemainUntouched() async throws {
        let directory = try temporaryHistory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let sourceFile = directory.appendingPathComponent("用户原文件.txt")
        try Data("保持原样".utf8).write(to: sourceFile)
        let repository = HistoryRepository(directory: directory.appendingPathComponent("History"))
        _ = try await repository.load(policy: HistoryPolicy())
        for content: CapturedContent in [.text("你好，剪贴板"), .text("https://example.com/path"), .files([sourceFile.path]), .image(try examplePNG())] {
            _ = try await repository.insert(capture(content), policy: HistoryPolicy())
        }
        let restarted = HistoryRepository(directory: directory.appendingPathComponent("History"))
        let snapshot = try await restarted.load(policy: HistoryPolicy())
        #expect(Set(snapshot.entries.map(\.kind)) == [.text, .link, .files, .image])
        let image = try #require(snapshot.entries.first { $0.kind == .image })
        #expect(FileManager.default.fileExists(atPath: repository.imageURL(for: image.id).path))
        #expect(FileManager.default.fileExists(atPath: repository.imageURL(for: image.id, thumbnail: true).path))
        let thumbnail = try Data(contentsOf: repository.imageURL(for: image.id, thumbnail: true))
        let source = try #require(CGImageSourceCreateWithData(thumbnail as CFData, nil))
        let cg = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(max(cg.width, cg.height) <= 480)
        _ = try await restarted.clear(includeFavorites: true)
        #expect(!FileManager.default.fileExists(atPath: repository.imageURL(for: image.id).path))
        #expect(!FileManager.default.fileExists(atPath: repository.imageURL(for: image.id, thumbnail: true).path))
        #expect(try String(contentsOf: sourceFile, encoding: .utf8) == "保持原样")
    }

    @Test func duplicateMovesToFrontAndKeepsFavorite() async throws {
        let directory = try temporaryHistory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let repo = HistoryRepository(directory: directory)
        let policy = HistoryPolicy()
        _ = try await repo.load(policy: policy)
        let date = Date()
        let first = try await repo.insert(capture(.text("重复内容"), date: date), policy: policy)
        let id = try #require(first.entries.first?.id)
        _ = try await repo.toggleFavorite(id, policy: policy)
        _ = try await repo.insert(capture(.text("其他"), date: date.addingTimeInterval(1)), policy: policy)
        let latest = try await repo.insert(capture(.text("重复内容"), date: date.addingTimeInterval(2), source: "新来源"), policy: policy)
        #expect(latest.entries.count == 2)
        #expect(latest.entries.first?.id == id)
        #expect(latest.entries.first?.isFavorite == true)
        #expect(latest.entries.first?.source.name == "新来源")
    }

    @Test func expirationPreservesFavoritesAndUnfavoriteEnforcesPolicy() async throws {
        let directory = try temporaryHistory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let repo = HistoryRepository(directory: directory)
        let now = Date()
        let old = now.addingTimeInterval(-40 * 86400)
        let unlimited = HistoryPolicy(retentionDays: 0)
        _ = try await repo.load(policy: unlimited)
        let first = try await repo.insert(capture(.text("收藏"), date: old), policy: unlimited)
        let favorite = try #require(first.entries.first?.id)
        _ = try await repo.toggleFavorite(favorite, policy: unlimited)
        _ = try await repo.insert(capture(.text("过期"), date: old), policy: unlimited)
        _ = try await repo.insert(capture(.text("今天")), policy: unlimited)
        let cleaned = try await repo.enforce(HistoryPolicy(), now: now)
        #expect(Set(cleaned.entries.map(\.text)) == ["收藏", "今天"])
        let unpinned = try await repo.toggleFavorite(favorite, policy: HistoryPolicy())
        #expect(unpinned.entries.map(\.text) == ["今天"])
    }

    @Test func imageAndFileDuplicatesReuseIdentityAndAssets() async throws {
        let directory = try temporaryHistory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let repo = HistoryRepository(directory: directory)
        _ = try await repo.load(policy: HistoryPolicy())
        for content: CapturedContent in [.files(["/tmp/one", "/tmp/two"]), .image(try examplePNG())] {
            let first = try await repo.insert(capture(content), policy: HistoryPolicy())
            let identity = first.entries.first?.id
            let second = try await repo.insert(capture(content), policy: HistoryPolicy())
            #expect(second.entries.first?.id == identity)
            #expect(second.entries.count == first.entries.count)
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: repo.assetsDirectory.path).count == 2)
    }

    @Test func countAndByteLimitsEvictOldestOrdinaryEntries() async throws {
        let directory = try temporaryHistory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let repo = HistoryRepository(directory: directory)
        let policy = HistoryPolicy(maximumItems: 2, maximumBytes: 8)
        _ = try await repo.load(policy: policy)
        let now = Date()
        for (offset, text) in ["aaaa", "bbbb", "cccc"].enumerated() {
            _ = try await repo.insert(capture(.text(text), date: now.addingTimeInterval(Double(offset))), policy: policy)
        }
        let snapshot = try await repo.enforce(policy)
        #expect(snapshot.entries.map(\.text) == ["cccc", "bbbb"])
        let smaller = try await repo.enforce(HistoryPolicy(maximumItems: 20, maximumBytes: 4))
        #expect(smaller.entries.map(\.text) == ["cccc"])
    }

    @Test func fullFavoritesRejectNewEntryWithoutDeletingAnything() async throws {
        let directory = try temporaryHistory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let repo = HistoryRepository(directory: directory)
        let policy = HistoryPolicy(maximumItems: 1)
        _ = try await repo.load(policy: policy)
        let first = try await repo.insert(capture(.text("保留")), policy: policy)
        let id = try #require(first.entries.first?.id)
        _ = try await repo.toggleFavorite(id, policy: policy)
        await #expect(throws: HistoryFailure.self) { try await repo.insert(capture(.text("新内容")), policy: policy) }
        let remaining = try await repo.enforce(policy)
        #expect(remaining.entries.count == 1)
        #expect(remaining.entries.first?.id == id)
    }

    @Test func corruptArchiveIsNeverOverwritten() async throws {
        let directory = try temporaryHistory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let original = Data("不是有效 JSON".utf8)
        let file = directory.appendingPathComponent("history.json")
        try original.write(to: file)
        let repo = HistoryRepository(directory: directory)
        await #expect(throws: (any Error).self) { try await repo.load(policy: HistoryPolicy()) }
        await #expect(throws: HistoryFailure.self) { try await repo.insert(capture(.text("不覆盖")), policy: HistoryPolicy()) }
        #expect(try Data(contentsOf: file) == original)
    }

    @Test func unsupportedVersionIsPreserved() async throws {
        let directory = try temporaryHistory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let original = Data(#"{"version":99,"entries":[]}"#.utf8)
        let file = directory.appendingPathComponent("history.json")
        try original.write(to: file)
        let repo = HistoryRepository(directory: directory)
        await #expect(throws: HistoryFailure.self) { try await repo.load(policy: HistoryPolicy()) }
        #expect(try Data(contentsOf: file) == original)
    }

    @Test func failedCommitKeepsArchiveAndRollsBackImageAssets() async throws {
        let directory = try temporaryHistory()
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path); try? FileManager.default.removeItem(at: directory) }
        let repo = HistoryRepository(directory: directory)
        _ = try await repo.load(policy: HistoryPolicy())
        let initial = try await repo.insert(capture(.text("之前的数据")), policy: HistoryPolicy())
        let file = directory.appendingPathComponent("history.json")
        let saved = try Data(contentsOf: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: directory.path)
        let image = try examplePNG()
        await #expect(throws: (any Error).self) { try await repo.insert(capture(.image(image)), policy: HistoryPolicy()) }
        #expect(try Data(contentsOf: file) == saved)
        #expect(try FileManager.default.contentsOfDirectory(atPath: repo.assetsDirectory.path).isEmpty)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        let after = try await repo.enforce(HistoryPolicy())
        #expect(after.entries == initial.entries)
    }

    @Test func largeAndInvalidImagesAreRejected() throws {
        #expect(throws: HistoryFailure.self) { try ImageProcessor.process(Data(repeating: 0, count: ImageProcessor.maximumEncodedBytes + 1)) }
        #expect(throws: HistoryFailure.self) { try ImageProcessor.process(Data("broken image".utf8)) }
        let url = try #require(Bundle.module.url(forResource: "oversized", withExtension: "png", subdirectory: "Fixtures"))
        let image = try Data(contentsOf: url)
        let imageSource = try #require(CGImageSourceCreateWithData(image as CFData, nil))
        let metadata = try #require(CGImageSourceCopyPropertiesAtIndex(imageSource, 0, nil) as? [CFString: Any])
        #expect(metadata[kCGImagePropertyPixelWidth] as? Int == 7000)
        #expect(metadata[kCGImagePropertyPixelHeight] as? Int == 6000)
        do { _ = try ImageProcessor.process(image); Issue.record("oversized pixels accepted") }
        catch HistoryFailure.contentTooLarge { }
        catch { Issue.record("pixel guard did not run: \(error)") }
    }

    @Test func linkClassificationAndSearch() {
        #expect(ClipboardEntry.textKind("https://example.com") == .link)
        #expect(ClipboardEntry.textKind("HTTP://example.com") == .link)
        #expect(ClipboardEntry.textKind("ftp://example.com") == .text)
        #expect(ClipboardEntry.textKind("hello https://example.com") == .text)
        let entry = ClipboardEntry(kind: .files, filePaths: ["/tmp/产品需求.pdf"], capturedAt: Date(), source: CaptureSource(name: "Finder", bundleID: nil), fingerprint: "x", byteCount: 0)
        #expect(entry.matches("产品 PDF"))
        #expect(entry.matches("finder"))
        #expect(!entry.matches("不存在"))
    }
}
