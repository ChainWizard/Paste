import AppKit

/// Preparation never changes the pasteboard. A failed or cancelled read preserves its contents.
enum ClipboardPayload: Sendable {
    case text(String), richText(String, Data), image(Data), files([String])

    static func prepare(_ entry: ClipboardEntry, imageURL: URL, plainText: Bool = false) async throws -> ClipboardPayload {
        try await Task.detached(priority: .userInitiated) {
            switch entry.kind {
            case .text, .link:
                if !plainText, let rtf = entry.richTextData { return .richText(entry.text, rtf) }
                return .text(entry.text)
            case .image:
                let data = try Data(contentsOf: imageURL)
                guard !data.isEmpty else { throw ClipboardWriteFailure.unavailableImage }
                return .image(data)
            case .files:
                guard !entry.filePaths.isEmpty, entry.filePaths.allSatisfy({ FileManager.default.fileExists(atPath: $0) }) else {
                    throw ClipboardWriteFailure.missingFiles
                }
                return .files(entry.filePaths)
            }
        }.value
    }

    @MainActor
    @discardableResult
    func write(to board: NSPasteboard) throws -> Int {
        board.clearContents()
        let success: Bool
        switch self {
        case .richText(let text, let data):
            let item = NSPasteboardItem()
            item.setString(text, forType: .string); item.setData(data, forType: .rtf)
            success = board.writeObjects([item])
        case .text(let text): success = board.setString(text, forType: .string)
        case .image(let data): success = board.setData(data, forType: .png)
        case .files(let paths): success = board.writeObjects(paths.map { NSURL(fileURLWithPath: $0) })
        }
        guard success else { throw ClipboardWriteFailure.writeFailed }
        return board.changeCount
    }
}

enum ClipboardWriteFailure: Error, LocalizedError {
    case missingFiles, unavailableImage, writeFailed
    var errorDescription: String? {
        switch self {
        case .missingFiles: L("原文件已移动或删除，无法复制。可在预览中检查文件位置。")
        case .unavailableImage: L("图片资源不可用，请检查本地数据文件。")
        case .writeFailed: L("无法写入剪贴板，请重试。")
        }
    }
}
