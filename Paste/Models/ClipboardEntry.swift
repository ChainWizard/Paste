import Foundation
import CryptoKit

enum ContentKind: String, Codable, CaseIterable, Sendable {
    case text, link, image, files
    var title: String {
        switch self { case .text: L("文本"); case .link: L("链接"); case .image: L("图片"); case .files: L("文件") }
    }
    static func matchesFilter(_ filter: String, entryKind: ContentKind) -> Bool {
        let legacy = ["全部": "all", "文本": "text", "链接": "link", "图片": "image", "文件": "files"]
        let identifier = legacy[filter] ?? filter
        return identifier == "all" || identifier == entryKind.rawValue
    }
    var symbol: String {
        switch self { case .text: "text.alignleft"; case .link: "link"; case .image: "photo"; case .files: "doc.on.doc" }
    }
}

struct CaptureSource: Codable, Equatable, Sendable {
    var name: String
    var bundleID: String?
}

enum CapturedContent: Sendable {
    case text(String), image(Data), files([String])
}

struct ClipboardCapture: Sendable {
    var content: CapturedContent
    var source: CaptureSource
    var date = Date()
    var richTextData: Data?
}

struct ClipboardEntry: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var kind: ContentKind
    var text: String = ""
    var filePaths: [String] = []
    var capturedAt: Date
    var source: CaptureSource
    var isFavorite = false
    var pinboardIDs: [UUID]?
    var customTitle: String?
    var originDeviceName: String?
    var richTextData: Data?
    var isProtected: Bool { isFavorite || !(pinboardIDs ?? []).isEmpty }
    var fingerprint: String
    var byteCount: Int
    var pixelWidth: Int?
    var pixelHeight: Int?

    var title: String {
        if let customTitle, !customTitle.isEmpty { return customTitle }
        switch kind {
        case .text: return text.prefix(160).split(whereSeparator: \.isNewline).first.map(String.init) ?? L("文本")
        case .link: return URL(string: text)?.host ?? text
        case .image: return L("复制的图片")
        case .files:
            let name = filePaths.first.map { URL(fileURLWithPath: $0).lastPathComponent } ?? L("文件")
            return filePaths.count > 1 ? "\(name) · \(L10n.count(filePaths.count, .files))" : name
        }
    }

    func matches(_ query: String) -> Bool { HistorySearch.matches(self, query: query) }

    static func digest(kind: ContentKind, data: Data) -> String {
        var bytes = Data(kind.rawValue.utf8)
        bytes.append(0)
        bytes.append(data)
        return SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }

    static func textKind(_ text: String) -> ContentKind {
        guard !text.contains(where: \.isWhitespace), let url = URL(string: text),
              ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
              let host = url.host, !host.isEmpty else { return .text }
        return .link
    }
}

struct HistoryPolicy: Codable, Equatable, Sendable {
    var retentionDays = 30
    var commandRetentionDays = 365
    var maximumItems = 1000
    var maximumBytes = 500 * 1024 * 1024

    func validate() throws {
        guard (0...3650).contains(retentionDays), (0...3650).contains(commandRetentionDays), (1...100_000).contains(maximumItems),
              (1...500_000_000_000).contains(maximumBytes) else { throw HistoryFailure.invalidPolicy }
    }
}

extension HistoryPolicy {
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        retentionDays = try values.decode(Int.self, forKey: .retentionDays)
        // Loading immediately runs cleanup. Never shorten an existing longer or unlimited policy on upgrade.
        commandRetentionDays = try values.decodeIfPresent(Int.self, forKey: .commandRetentionDays)
            ?? (retentionDays == 0 ? 0 : max(365, retentionDays))
        maximumItems = try values.decode(Int.self, forKey: .maximumItems)
        maximumBytes = try values.decode(Int.self, forKey: .maximumBytes)
    }
}

struct HistorySnapshot: Sendable {
    var entries: [ClipboardEntry]
    var revision: Int
    var policy = HistoryPolicy()
    var pinboards: [Pinboard] = []
}

enum HistoryFailure: Error, LocalizedError {
    case notLoaded, unsupportedVersion, invalidArchive, invalidPolicy, contentTooLarge, storageFull, invalidImage, favoritesExceedPolicy
    var errorDescription: String? {
        switch self {
        case .notLoaded: return L("历史尚未成功读取，已停止写入以保护现有数据。")
        case .unsupportedVersion: return L("历史版本不受支持，现有数据已保留。")
        case .invalidArchive: return L("历史文件内容异常，现有数据已保留。")
        case .invalidPolicy: return L("请填写整数：保留 0–3650 天（0 为不过期），1–100000 条记录，容量 1–476837 MB。")
        case .favoritesExceedPolicy: return L("新上限小于收藏与分类板内容占用，请先减少固定内容或提高上限。固定内容不会自动删除。")
        case .contentTooLarge: return L("内容过大，已跳过。文本最多 1 MB，图片最多 20 MB、4000 万像素。")
        case .storageFull: return L("容量或条目上限不足，请清理历史或收藏，或提高上限。")
        case .invalidImage: return L("无法读取这张图片，已跳过。")
        }
    }
}

struct Pinboard: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var name: String
    var color: String = "blue"
    var order: [UUID] = []
    var rule: SmartRule? = nil
    static let colors = ["blue", "red", "orange", "green", "purple", "pink"]
}
