import SwiftUI

struct ClipboardCardView: View {
    static let size: CGFloat = 232
    let entry: ClipboardEntry
    @ObservedObject var state: AppState
    var quickNumber: Int? = nil
    @State private var thumbnail: NSImage?
    @State private var textPreview: CardTextSnapshot?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var analysis: ContentAnalysis { state.analyses[entry.id] ?? ContentAnalysis() }
    private var selected: Bool { state.selectedID == entry.id }
    private var tint: Color { SourceIconCache.shared.tint(for: entry.source) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.customTitle?.isEmpty == false ? entry.title : (analysis.title ?? entry.kind.title))
                        .font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    TimelineView(.periodic(from: .now, by: 60)) { context in
                        Text(relativeTime(at: context.date)).font(.system(size: 10)).lineLimit(1).opacity(0.9)
                    }
                }.padding(.leading, 12)
                Spacer(minLength: 6)
                if let icon = SourceIconCache.shared.icon(for: entry.source) {
                    Image(nsImage: icon).resizable().scaledToFill().frame(width: 48, height: 48)
                        .scaleEffect(1.18).clipped().accessibilityHidden(true)
                } else {
                    Image(systemName: entry.kind.symbol).font(.system(size: 27, weight: .light))
                        .frame(width: 48, height: 48).accessibilityHidden(true)
                }
            }.foregroundStyle(.white).frame(height: 48).background(tint)
            Button { state.selectedID = entry.id } label: {
                ZStack(alignment: .bottom) {
                    cardContent.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    footer
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
                .accessibilityLabel(L("选择\(entry.title)，来自\(entry.source.name)"))
                .accessibilityAddTraits(selected ? .isSelected : [])
                .simultaneousGesture(TapGesture(count: 2).onEnded { state.selectedID = entry.id; state.previewID = entry.id })
        }
        .frame(width: Self.size, height: Self.size)
        .background(Color(nsColor: .textBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            if selected {
                RoundedRectangle(cornerRadius: 17, style: .continuous)
                    .stroke(state.searchFocused ? Color.secondary : Color.accentColor, lineWidth: 3)
                    .padding(-2)
            }
        }
        .shadow(color: .black.opacity(0.05), radius: 3, y: 2)
        .onTapGesture { state.selectedID = entry.id }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: selected)
        .onDrag { NSItemProvider(object: entry.id.uuidString as NSString) }
        .onDrop(of: [.text], isTargeted: nil) { providers in
            guard let board = state.pinboards.first(where: { $0.id == state.selectedPinboardID }) else { return false }
            return state.acceptCardDrop(providers, to: board, before: entry.id)
        }
        .contextMenu {
            Button(L("粘贴")) { state.paste(entry) }
            if entry.kind == .text || entry.kind == .link { Button(L("粘贴为纯文本")) { state.paste(entry, plainText: true) } }
            Button(L("复制")) { state.copy(entry) }
            Divider()
            if entry.kind == .text || entry.kind == .link { Button(L("编辑…")) { state.textEditor = TextEditRequest(entryID: entry.id, text: entry.text) } }
            Button(L("重命名…")) { state.renameEntry = entry }
            Button(L("删除"), role: .destructive) { state.remove(entry) }
            Divider()
            Menu(L("固定到")) {
                Button(entry.isFavorite ? L("移出收藏") : L("收藏")) { state.toggleFavorite(entry) }
                ForEach(state.pinboards.filter { $0.rule == nil }) { board in
                    let pinned = (entry.pinboardIDs ?? []).contains(board.id)
                    Button { state.pin(entry, to: board, remove: pinned) } label: {
                        if pinned { Label(board.name, systemImage: "checkmark") } else { Text(board.name) }
                    }
                }
                Divider()
                Button(L("新建分类板…")) { state.beginBoardCreation() }
            }
            Button(L("预览")) { state.previewID = entry.id }
        }
        .task(id: entry.fingerprint + (analysis.codeLanguage ?? "") + (analysis.command ?? "")) {
            if entry.kind == .text { textPreview = CardTextSnapshot(entry: entry, code: analysis.codeLanguage != nil, shell: analysis.command != nil) }
            guard entry.kind == .image else { return }
            let url = state.repository.imageURL(for: entry.id, thumbnail: true)
            let data = await Task.detached(priority: .utility) { try? Data(contentsOf: url) }.value
            guard !Task.isCancelled else { return }
            thumbnail = data.flatMap(NSImage.init(data:))
        }
    }

    private var footer: some View {
        HStack {
            if entry.isFavorite { Image(systemName: "pin.fill").font(.system(size: 9)) }
            Spacer(minLength: 0)
            Text(detail).font(.system(size: 10)).lineLimit(1)
                .padding(.horizontal, entry.kind == .image ? 8 : 0).padding(.vertical, 2)
                .background { if entry.kind == .image { Capsule().fill(.regularMaterial) } }
            Spacer(minLength: 0)
            if state.showQuickNumbers, let quickNumber {
                Text("\(quickNumber)").font(.system(size: 9, weight: .medium, design: .rounded))
                    .frame(width: 14, height: 14).background(.regularMaterial, in: Circle())
            }
        }.foregroundStyle(entry.kind == .text ? Color(nsColor: textPreview?.secondaryColor ?? .secondaryLabelColor) : .secondary)
            .padding(.horizontal, 10).padding(.bottom, 8)
            .frame(height: 28, alignment: .bottom)
            .background { if entry.kind == .text { Color(nsColor: textPreview?.background ?? .textBackgroundColor) } }
    }

    @ViewBuilder private var cardContent: some View {
        switch entry.kind {
        case .image:
            ZStack {
                TransparencyGrid()
                if let thumbnail { Image(nsImage: thumbnail).resizable().scaledToFit() }
                else { Image(systemName: "photo").font(.largeTitle).foregroundStyle(.tertiary) }
            }
        case .text where analysis.color != nil:
            if let color = analysis.color {
                VStack(spacing: 0) {
                    ZStack { TransparencyGrid(); color.swatch }.frame(maxHeight: .infinity)
                    Text(entry.text.trimmingCharacters(in: .whitespacesAndNewlines)).font(.system(size: 12, weight: .medium, design: .monospaced)).lineLimit(1).padding(12)
                }.padding(.bottom, 24)
            }
        case .text:
            CardTextPreview(snapshot: textPreview ?? CardTextSnapshot(entry: entry, code: analysis.codeLanguage != nil, shell: analysis.command != nil))
        case .link:
            if state.canFetchLinkPreviews { LinkPreviewCard(text: entry.text) }
            else {
                VStack(alignment: .leading, spacing: 0) {
                    ZStack {
                        LinearGradient(colors: [tint.opacity(0.22), tint.opacity(0.07)], startPoint: .topLeading, endPoint: .bottomTrailing)
                        Image(systemName: "link").font(.system(size: 38, weight: .light)).foregroundStyle(tint)
                    }.frame(height: 112)
                    Text(analysis.domain ?? entry.title).font(.system(size: 12, weight: .semibold)).lineLimit(1).padding(.top, 8)
                        .padding(.horizontal, 10)
                    Text(entry.text).environment(\.layoutDirection, .leftToRight).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1).padding(.horizontal, 10)
                    Spacer(minLength: 24)
                }
            }
        case .files:
            VStack(spacing: 10) {
                if let path = entry.filePaths.first {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().scaledToFit().frame(width: 76, height: 76)
                }
                Text(entry.title).font(.system(size: 12, weight: .medium)).lineLimit(2).multilineTextAlignment(.center)
                Spacer(minLength: 24)
            }.padding(.horizontal, 12).padding(.top, 20).frame(maxWidth: .infinity)
        }
    }
    private func relativeTime(at now: Date) -> String {
        return L10n.relativeTime(entry.capturedAt, now: now)
    }
    private var detail: String {
        switch entry.kind {
        case .text: analysis.color != nil ? "" : (analysis.invalidColor ? L("格式无效") : L10n.count(entry.text.count, .characters))
        case .link: ""
        case .image: "\(entry.pixelWidth ?? 0) × \(entry.pixelHeight ?? 0)"
        case .files: L10n.count(entry.filePaths.count, .files)
        }
    }
}

/// Preserve the source's typography and colors, including dark terminal snippets.
@MainActor private struct CardTextSnapshot {
    let text: NSAttributedString
    let background: NSColor
    let secondaryColor: NSColor
    init(entry: ClipboardEntry, code: Bool = false, shell: Bool = false) {
        var attributes: NSDictionary?
        let rich = (code ? nil : entry.richTextData).flatMap { try? NSAttributedString(data: $0, options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: &attributes) }
        let value = code ? CodeHighlight.attributed(String(entry.text.prefix(800)), size: 12, shell: shell) : (rich ?? NSAttributedString(string: entry.text, attributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.labelColor]))
        let preview = NSMutableAttributedString(attributedString: value.attributedSubstring(from: NSRange(location: 0, length: min(800, value.length))))
        preview.enumerateAttribute(.font, in: NSRange(location: 0, length: preview.length)) { font, range, _ in
            if let font = font as? NSFont { preview.addAttribute(.font, value: NSFontManager.shared.convert(font, toSize: 12), range: range) }
        }
        text = preview
        background = (attributes?[NSAttributedString.DocumentAttributeKey.backgroundColor] as? NSColor)
            ?? (value.length > 0 ? value.attribute(.backgroundColor, at: 0, effectiveRange: nil) as? NSColor : nil)
            ?? .textBackgroundColor
        if let rgb = background.usingColorSpace(.deviceRGB), rgb.redComponent * 0.2126 + rgb.greenComponent * 0.7152 + rgb.blueComponent * 0.0722 < 0.4 {
            secondaryColor = NSColor.white.withAlphaComponent(0.55)
        } else { secondaryColor = .secondaryLabelColor }
    }
}

private struct CardTextPreview: NSViewRepresentable {
    let snapshot: CardTextSnapshot
    func makeNSView(context: Context) -> CardTextDrawingView { CardTextDrawingView() }
    func updateNSView(_ view: CardTextDrawingView, context: Context) { view.snapshot = snapshot; view.needsDisplay = true }
}
private final class CardTextDrawingView: NSView {
    var snapshot: CardTextSnapshot?
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
        guard let snapshot else { return }
        snapshot.background.setFill(); bounds.fill()
        snapshot.text.draw(with: NSRect(x: 12, y: 12, width: max(0, bounds.width - 24), height: max(0, bounds.height - 44)), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }
}

struct TransparencyGrid: View {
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
