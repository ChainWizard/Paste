import SwiftUI

struct ClipboardCardView: View {
    let entry: ClipboardEntry
    @ObservedObject var state: AppState
    var quickNumber: Int? = nil
    @State private var thumbnail: NSImage?
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var selected: Bool { state.selectedID == entry.id }
    private var tint: Color { SourceIconCache.shared.tint(for: entry.source) }
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.customTitle?.isEmpty == false ? entry.title : entry.kind.title).lineLimit(1).font(.system(size: 12, weight: .semibold))
                    Text(entry.capturedAt, style: .relative).font(.system(size: 9)).opacity(0.85).lineLimit(1)
                }
                Spacer(minLength: 0)
                Button { state.toggleFavorite(entry) } label: {
                    Image(systemName: entry.isFavorite ? "star.fill" : "star")
                        .font(.system(size: 12)).opacity(entry.isFavorite || hovering || selected ? 1 : 0.55)
                        .frame(width: 20, height: 28)
                }.buttonStyle(.plain).help(entry.isFavorite ? "取消收藏" : "收藏")
                    .accessibilityLabel("\(entry.isFavorite ? "取消收藏" : "收藏")：\(entry.title)")
                if let icon = SourceIconCache.shared.icon(for: entry.source) {
                    Image(nsImage: icon).resizable().scaledToFit().frame(width: 48, height: 48).accessibilityHidden(true)
                } else {
                    Image(systemName: entry.kind.symbol).font(.system(size: 20, weight: .light)).frame(width: 48, height: 48).accessibilityHidden(true)
                }
            }.foregroundStyle(.white).padding(.leading, 12).frame(height: 48)
                .background(tint)
            Button { state.selectedID = entry.id } label: {
                cardContent.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .contentShape(Rectangle())
            }.buttonStyle(.plain)
                .accessibilityLabel("选择\(entry.title)，来自\(entry.source.name)")
                .accessibilityAddTraits(selected ? .isSelected : [])
                .simultaneousGesture(TapGesture(count: 2).onEnded { state.selectedID = entry.id; state.previewID = entry.id })
            HStack {
                Spacer(minLength: 16)
                Text(detail).lineLimit(1)
                Spacer(minLength: 2)
                if let quickNumber {
                    Text("\(quickNumber)").font(.system(size: 9, weight: .medium, design: .rounded))
                        .frame(width: 15, height: 15).background(Color.primary.opacity(0.07), in: Circle())
                        .help("⌘\(quickNumber) 快速使用")
                }
            }.font(.system(size: 9)).foregroundStyle(.secondary).padding(.horizontal, 12).frame(height: 25)
        }
        .frame(width: 224, height: 264)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.08), lineWidth: selected ? 2.5 : 0.5))
        .shadow(color: .black.opacity(selected ? 0.12 : 0.05), radius: selected ? 8 : 3, y: 3)
        .onHover { hovering = $0 }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: selected)
        .onDrag { NSItemProvider(object: entry.id.uuidString as NSString) }
        .onDrop(of: [.text], isTargeted: nil) { providers in
            guard let board = state.pinboards.first(where: { $0.id == state.selectedPinboardID }) else { return false }
            return state.acceptCardDrop(providers, to: board, before: entry.id)
        }
        .contextMenu {
            Button("预览") { state.previewID = entry.id }
            Button("粘贴到原应用") { state.paste(entry) }
            if entry.kind == .text || entry.kind == .link { Button("粘贴为纯文本") { state.paste(entry, plainText: true) } }
            Button("复制") { state.copy(entry) }
            Button(entry.isFavorite ? "取消收藏" : "收藏") { state.toggleFavorite(entry) }
            Menu("固定到分类板") {
                ForEach(state.pinboards) { board in
                    let pinned = (entry.pinboardIDs ?? []).contains(board.id)
                    Button { state.pin(entry, to: board, remove: pinned) } label: {
                        if pinned { Label(board.name, systemImage: "checkmark") } else { Text(board.name) }
                    }
                }
                Button("新建分类板…") { state.boardEditor = Pinboard(name: "") }
            }
            if entry.kind == .text || entry.kind == .link {
                Button("编辑…") { state.textEditor = TextEditRequest(entryID: entry.id, text: entry.text) }
            }
            Button("重命名…") { state.renameEntry = entry }
            Divider()
            Button("删除", role: .destructive) { state.remove(entry) }
        }
        .task(id: entry.id) {
            guard entry.kind == .image else { return }
            let url = state.repository.imageURL(for: entry.id, thumbnail: true)
            let data = await Task.detached(priority: .utility) { try? Data(contentsOf: url) }.value
            guard !Task.isCancelled else { return }
            thumbnail = data.flatMap(NSImage.init(data:))
        }
    }

    @ViewBuilder private var cardContent: some View {
        switch entry.kind {
        case .image:
            ZStack {
                TransparencyGrid()
                if let thumbnail { Image(nsImage: thumbnail).resizable().scaledToFit() }
                else { Image(systemName: "photo").font(.largeTitle).foregroundStyle(.tertiary) }
            }
        case .text:
            Text(String(entry.text.prefix(500))).font(.system(size: 12)).lineSpacing(3)
                .foregroundStyle(.primary).lineLimit(8).frame(maxWidth: .infinity, alignment: .topLeading).padding(13)
        case .link:
            if state.canFetchLinkPreviews {
                LinkPreviewCard(text: entry.text)
            } else {
            VStack(alignment: .leading, spacing: 12) {
                HStack { Image(systemName: "link").font(.system(size: 25, weight: .light)); Spacer(); Text("WEB").font(.system(size: 9, weight: .semibold)).tracking(2) }
                    .foregroundStyle(tint).padding(10).background(tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                Text(entry.title).font(.system(size: 13, weight: .semibold)).lineLimit(2)
                Text(String(entry.text.prefix(300))).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(2)
            }.padding(12)
            }
        case .files:
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: entry.filePaths.count > 1 ? "doc.on.doc.fill" : "doc.fill")
                    .font(.system(size: 36, weight: .light)).foregroundStyle(tint.gradient)
                Text(entry.title).font(.system(size: 12, weight: .medium)).lineLimit(2)
                if entry.filePaths.count > 1 {
                    Text(entry.filePaths.dropFirst().prefix(2).map { URL(fileURLWithPath: $0).lastPathComponent }.joined(separator: "\n"))
                        .font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(2)
                }
            }.padding(14)
        }
    }
    private var detail: String {
        switch entry.kind {
        case .text: "\(entry.text.count) 个字符"
        case .link: "链接"
        case .image: "\(entry.pixelWidth ?? 0) × \(entry.pixelHeight ?? 0)"
        case .files: "\(entry.filePaths.count) 个文件"
        }
    }
}

/// A subtle checkerboard distinguishes transparent image pixels from the card surface.
private struct TransparencyGrid: View {
    var body: some View {
        Canvas { context, size in
            let tile: CGFloat = 8
            for row in 0...Int(size.height / tile) {
                for column in 0...Int(size.width / tile) where (row + column).isMultiple(of: 2) {
                    context.fill(Path(CGRect(x: CGFloat(column) * tile, y: CGFloat(row) * tile, width: tile, height: tile)), with: .color(.primary.opacity(0.045)))
                }
            }
        }.accessibilityHidden(true)
    }
}
