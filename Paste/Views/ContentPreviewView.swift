import SwiftUI
import ImageIO
import UniformTypeIdentifiers

struct ContentPreviewView: View {
    @ObservedObject var state: AppState
    let close: () -> Void
    @State private var image: NSImage?
    @State private var missingFiles: Set<String> = []
    @State private var error: String?
    @State private var loading = true

    var body: some View {
        VStack(spacing: 0) {
            if let entry = state.previewEntry {
                HStack(spacing: 12) {
                    Image(systemName: entry.kind.symbol).foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(entry.title).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                        if let device = entry.originDeviceName { Text(L("来源设备：\(device)")).font(.caption).foregroundStyle(.secondary) }
                        Text("\(entry.source.name) · \(L10n.date(entry.capturedAt))")
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button { state.toggleFavorite(entry) } label: { Image(systemName: entry.isFavorite ? "star.fill" : "star") }
                        .accessibilityLabel(entry.isFavorite ? L("取消收藏") : L("收藏"))
                    Button(action: close) { Image(systemName: "xmark") }.accessibilityLabel(L("关闭预览"))
                }.buttonStyle(.borderless).padding(20)
                Divider()
                Group {
                    switch entry.kind {
                    case .text, .link:
                        RecognizedTextPreview(state: state, entry: entry, analysis: state.analyses[entry.id] ?? ContentAnalysis())
                    case .image:
                        ZStack {
                            TransparencyGrid()
                            if loading { ProgressView() }
                            else if let image { Image(nsImage: image).resizable().scaledToFit().padding(16) }
                            else { Text(error ?? L("图片无法显示")).foregroundStyle(.secondary) }
                        }
                    case .files:
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 0) {
                                ForEach(Array(entry.filePaths.enumerated()), id: \.offset) { _, path in
                                    HStack(alignment: .top, spacing: 12) {
                                        Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().scaledToFit().frame(width: 32, height: 32)
                                        VStack(alignment: .leading, spacing: 5) {
                                            Text(URL(fileURLWithPath: path).lastPathComponent).font(.system(size: 13, weight: .medium))
                                            Text(path).environment(\.layoutDirection, .leftToRight).font(.system(size: 11)).foregroundStyle(.secondary).textSelection(.enabled)
                                            if missingFiles.contains(path) { Text(L("原文件已移动或删除")).font(.system(size: 11)).foregroundStyle(.orange) }
                                        }.frame(maxWidth: .infinity, alignment: .leading)
                                        Button(L("显示")) { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]) }
                                            .disabled(loading || missingFiles.contains(path))
                                    }.padding(16)
                                    Divider()
                                }
                            }
                        }.background(Color(nsColor: .textBackgroundColor))
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
                Divider()
                HStack {
                    Text(detail(entry)).font(.system(size: 11)).foregroundStyle(.secondary)
                    Spacer()
                    if entry.kind == .image {
                        Button(L("打开原图")) { NSWorkspace.shared.open(state.repository.imageURL(for: entry.id)) }.disabled(image == nil)
                    }
                    Button(L("删除记录"), role: .destructive) { state.remove(entry) }
                    Button(L("复制")) { state.copy(entry) }.disabled(state.isCopying || !missingFiles.isEmpty)
                    Button(L("粘贴")) { state.paste(entry) }.disabled(state.isCopying || !missingFiles.isEmpty)
                }.padding(16)
                if let message = state.message {
                    Text(message).font(.system(size: 11)).foregroundStyle(.secondary).textSelection(.enabled).padding(.horizontal, 16).padding(.bottom, 12)
                }
            }
        }
        .frame(minWidth: 420, maxWidth: .infinity, minHeight: 270, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
        .localizedInterface()
        .task(id: state.previewID) { await loadPreview() }
    }

    private func detail(_ entry: ClipboardEntry) -> String {
        switch entry.kind {
        case .image: "\(entry.pixelWidth ?? 0) × \(entry.pixelHeight ?? 0) · \(ByteCountFormatter.string(fromByteCount: Int64(entry.byteCount), countStyle: .file))"
        case .files: L("\(L10n.count(entry.filePaths.count, .files)) · 仅保存引用")
        case .text, .link: "\(entry.richTextData == nil ? L("纯文本") : L("富文本")) · \(L10n.count(entry.text.count, .characters))"
        }
    }

    private func loadPreview() async {
        image = nil; error = nil; missingFiles = []; loading = true
        guard let entry = state.previewEntry else { loading = false; return }
        let url = state.repository.imageURL(for: entry.id)
        let result = await Task.detached(priority: .userInitiated) { () -> (Data?, Set<String>, String?) in
            if entry.kind == .files {
                return (nil, Set(entry.filePaths.filter { !FileManager.default.fileExists(atPath: $0) }), nil)
            }
            guard entry.kind == .image else { return (nil, [], nil) }
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
                      kCGImageSourceThumbnailMaxPixelSize: 1600, kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary) else {
                return (nil, [], L("图片资源已丢失或无法读取。"))
            }
            let data = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
                return (nil, [], L("无法生成预览。"))
            }
            CGImageDestinationAddImage(destination, cgImage, nil)
            guard CGImageDestinationFinalize(destination) else { return (nil, [], L("无法生成预览。")) }
            return (data as Data, [], nil)
        }.value
        guard !Task.isCancelled, state.previewID == entry.id else { return }
        image = result.0.flatMap(NSImage.init(data:)); missingFiles = result.1; error = result.2; loading = false
    }
}

/// Native text selection and find, without laying out a megabyte-long SwiftUI Text.
struct SelectableTextView: NSViewRepresentable {
    let text: String
    var richTextData: Data? = nil
    var code = false
    var shell = false
    func makeCoordinator() -> Coordinator { Coordinator() }
    final class Coordinator { var text: String?; var richTextData: Data?; var code = false; var shell = false }
    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        let view = NSTextView(frame: scroll.bounds)
        view.isEditable = false
        view.isSelectable = true
        view.isRichText = false
        view.usesFindPanel = true
        view.font = .systemFont(ofSize: 14)
        view.textColor = .textColor
        view.backgroundColor = .textBackgroundColor
        view.textContainerInset = NSSize(width: 20, height: 18)
        view.isVerticallyResizable = true
        view.isHorizontallyResizable = false
        view.autoresizingMask = [.width]
        view.textContainer?.widthTracksTextView = true
        view.layoutManager?.allowsNonContiguousLayout = true
        view.setAccessibilityLabel(L("完整内容"))
        scroll.documentView = view
        return scroll
    }
    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? NSTextView,
              context.coordinator.text != text || context.coordinator.richTextData != richTextData || context.coordinator.code != code || context.coordinator.shell != shell else { return }
        context.coordinator.text = text; context.coordinator.richTextData = richTextData; context.coordinator.code = code; context.coordinator.shell = shell
        view.baseWritingDirection = code ? .leftToRight : .natural
        view.alignment = code ? .left : .natural
        var attributes: NSDictionary?
        if code {
            view.isRichText = true; view.textStorage?.setAttributedString(CodeHighlight.attributed(text, size: 13, shell: shell))
            view.backgroundColor = .textBackgroundColor
        } else if let data = richTextData, let value = try? NSAttributedString(data: data, options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: &attributes) {
            view.isRichText = true
            view.textStorage?.setAttributedString(value)
            view.backgroundColor = attributes?[NSAttributedString.DocumentAttributeKey.backgroundColor] as? NSColor ?? .textBackgroundColor
        } else {
            view.isRichText = false; view.string = text
            view.font = .systemFont(ofSize: 14); view.textColor = .textColor; view.backgroundColor = .textBackgroundColor
        }
        view.scrollToBeginningOfDocument(nil)
    }
}
