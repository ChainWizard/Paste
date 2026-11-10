import SwiftUI

struct ClipboardCardView: View {
    let entry: ClipboardEntry
    @ObservedObject var state: AppState
    @State private var thumbnail: NSImage?
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Label(entry.kind.title, systemImage: entry.kind.symbol)
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                Spacer()
                Button { state.toggleFavorite(entry) } label: {
                    Image(systemName: entry.isFavorite ? "star.fill" : "star")
                        .foregroundStyle(entry.isFavorite ? Color.accentColor : .secondary)
                }.buttonStyle(.borderless).help(entry.isFavorite ? "取消收藏" : "收藏")
                    .accessibilityLabel(entry.isFavorite ? "取消收藏" : "收藏")
            }.padding(.horizontal, 14).padding(.top, 12)
            Button { state.selectedID = entry.id } label: {
                Group {
                    if entry.kind == .image {
                        if let thumbnail { Image(nsImage: thumbnail).resizable().scaledToFit() }
                        else { Image(systemName: "photo").font(.largeTitle).foregroundStyle(.tertiary) }
                    } else {
                        VStack(alignment: .leading, spacing: 8) {
                            if entry.kind == .files { Image(systemName: "doc").font(.system(size: 25)).foregroundStyle(.secondary) }
                            if entry.kind == .text {
                                Text(String(entry.text.prefix(500)))
                                    .font(.system(size: 13)).foregroundStyle(.primary).lineLimit(6)
                            } else {
                                Text(entry.title).font(.system(size: 13, weight: .medium)).lineLimit(2)
                                Text(entry.kind == .files ? entry.filePaths.prefix(4).map { URL(fileURLWithPath: $0).lastPathComponent }.joined(separator: "\n") : String(entry.text.prefix(500)))
                                    .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(4)
                            }
                            Spacer(minLength: 0)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .contentShape(Rectangle()).padding(14)
            }.buttonStyle(.plain).accessibilityLabel("选择\(entry.title)")
                .simultaneousGesture(TapGesture(count: 2).onEnded { state.selectedID = entry.id; state.previewID = entry.id })
            Divider()
            HStack {
                Text(entry.source.name).lineLimit(1)
                Spacer()
                Text(entry.capturedAt, style: .relative).lineLimit(1)
            }.font(.system(size: 11)).foregroundStyle(.secondary).padding(.horizontal, 12).padding(.vertical, 9)
        }
        .frame(width: 224, height: 205)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(state.selectedID == entry.id ? Color.accentColor : Color.primary.opacity(0.1), lineWidth: state.selectedID == entry.id ? 2 : 1))
        .onHover { hovering = $0 }
        .shadow(color: .black.opacity(hovering ? 0.07 : 0), radius: 5, y: 2)
        .contextMenu {
            Button("预览") { state.previewID = entry.id }
            Button("粘贴到原应用") { state.paste(entry) }
            if entry.kind == .text || entry.kind == .link { Button("粘贴为纯文本") { state.paste(entry) } }
            Button("复制") { state.copy(entry) }
            Button(entry.isFavorite ? "取消收藏" : "收藏") { state.toggleFavorite(entry) }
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
}
