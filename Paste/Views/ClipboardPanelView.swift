import SwiftUI

struct ClipboardPanelView: View {
    @ObservedObject var state: AppState
    let openSettings: () -> Void
    let close: () -> Void
    let searchReady: (NSSearchField) -> Void

    var body: some View {
        GeometryReader { geometry in
            let compact = geometry.size.width < 760
            VStack(spacing: 0) {
                HStack(spacing: 14) {
                    if !compact { Label("Paste", systemImage: "clipboard").font(.system(size: 17, weight: .semibold)) }
                    Picker("内容范围", selection: $state.favoritesOnly) {
                        Text("历史").tag(false)
                        Text("收藏").tag(true)
                    }.pickerStyle(.segmented).frame(width: compact ? 112 : 140).labelsHidden()
                    Spacer(minLength: 0)
                    SearchField(text: $state.query, onReady: searchReady).frame(maxWidth: 260).frame(height: 26)
                    Button(action: close) { Image(systemName: "xmark") }.help("关闭面板 · Esc").accessibilityLabel("关闭面板")
                }.buttonStyle(.borderless).padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 12)
                HStack(spacing: compact ? 2 : 6) {
                    if !compact {
                        Text("\(state.favoritesOnly ? "已收藏" : "最近复制") · \(state.filteredEntries.count) 项")
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                        Spacer()
                    }
                    ForEach(["全部", "文本", "链接", "图片", "文件"], id: \.self) { filter in
                        Button { state.contentFilter = filter } label: {
                            Text(filter).font(.system(size: 11)).padding(.horizontal, 11).padding(.vertical, 4)
                                .background(state.contentFilter == filter ? Color.primary.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 6))
                        }.buttonStyle(.plain).accessibilityAddTraits(state.contentFilter == filter ? .isSelected : [])
                    }
                    if compact { Spacer(minLength: 0) }
                    if state.unseenCount > 0 {
                        Button("\(state.unseenCount) 条新记录") { state.beginBrowsing() }
                            .font(.system(size: 11)).buttonStyle(.borderless)
                    }
                    if state.isSearching { ProgressView().controlSize(.mini) }
                }.padding(.horizontal, 20)
                if state.filteredEntries.isEmpty {
                    emptyState.frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollViewReader { proxy in
                        ScrollView(.horizontal) {
                            LazyHStack(spacing: 12) {
                                ForEach(state.filteredEntries) { entry in ClipboardCardView(entry: entry, state: state).id(entry.id) }
                            }.padding(.horizontal, 20).padding(.vertical, 10)
                                .background(HiddenNativeScrollIndicators().frame(width: 0, height: 0).accessibilityHidden(true))
                        }.scrollIndicators(.hidden)
                        .onChange(of: state.selectedID) { _, id in
                            guard let id else { return }
                            if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { proxy.scrollTo(id) }
                            else { withAnimation(.easeOut(duration: 0.16)) { proxy.scrollTo(id) } }
                        }
                    }
                }
                Divider()
                HStack(spacing: 12) {
                    Button(state.accessibilityGranted ? "粘贴 ↵" : "复制 ↵") { if let entry = state.selectedEntry { state.paste(entry) } }
                        .disabled(state.selectedEntry == nil || state.isCopying || state.isSearching)
                    Button("预览") { state.previewSelected() }.disabled(state.selectedEntry == nil).help("预览 · 空格")
                    if let message = state.message {
                        Text(message).lineLimit(1).help(message).foregroundStyle(.secondary)
                        Button { state.message = nil } label: { Image(systemName: "xmark.circle") }.accessibilityLabel("关闭提示")
                    }
                    Spacer(minLength: 0)
                    if !compact && state.message == nil { Text(state.accessibilityGranted ? "粘贴到 \(state.pasteTarget?.name ?? "原应用")  ·  ⌘C 复制并收起  ·  ⌘⌫ 删除" : "← → 选择  ·  ⌘C 复制并收起  ·  ⌘⌫ 删除  ·  空格预览").foregroundStyle(.tertiary) }
                    Label(state.isPaused ? "已暂停" : (state.isReady ? "仅本机" : "正在准备"), systemImage: state.isPaused ? "pause.circle" : "internaldrive")
                        .foregroundStyle(.secondary).fixedSize()
                }.buttonStyle(.borderless).font(.system(size: 11)).padding(.horizontal, 20).padding(.vertical, 12)
            }
            .background(Color(nsColor: .windowBackgroundColor))
            .clipShape(panelShape)
            .overlay(panelShape.strokeBorder(.primary.opacity(0.1)))
        }
        .alert(state.clearRequest?.title ?? "清空历史？",
               isPresented: Binding(get: { state.clearRequest != nil }, set: { if !$0 { state.clearRequest = nil } }),
               presenting: state.clearRequest) { request in
            Button("取消", role: .cancel) {}
            Button("清空", role: .destructive) { state.clear(includeFavorites: request.includeFavorites) }
        } message: { request in Text(request.explanation) }
    }

    private var panelShape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(topLeadingRadius: state.panelPlacement == .bottom ? 16 : 0,
                               bottomLeadingRadius: state.panelPlacement == .top ? 16 : 0,
                               bottomTrailingRadius: state.panelPlacement == .top ? 16 : 0,
                               topTrailingRadius: state.panelPlacement == .bottom ? 16 : 0)
    }

    private var emptyState: some View {
        VStack(spacing: 9) {
            Image(systemName: state.isPaused ? "pause.circle" : (state.favoritesOnly ? "star" : "clipboard"))
                .font(.system(size: 28, weight: .light)).foregroundStyle(.tertiary)
            Text(emptyTitle).font(.system(size: 14, weight: .medium))
            Text(emptyDetail).font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
            if !state.query.isEmpty || state.contentFilter != "全部" {
                Button("重置搜索与分类") { state.query = ""; state.contentFilter = "全部" }.buttonStyle(.borderless)
            } else if state.isPaused {
                Button("恢复记录") { state.isPaused = false }.buttonStyle(.borderless)
            }
        }.padding(20).accessibilityElement(children: .contain)
    }
    private var emptyTitle: String {
        if !state.isReady { return state.message == nil ? "正在读取历史" : "暂时无法读取历史" }
        if !state.query.isEmpty || state.contentFilter != "全部" { return "没有找到相关内容" }
        if state.isPaused { return "记录已暂停" }
        return state.favoritesOnly ? "把常用的内容留在这里" : "复制一点，留在这里"
    }
    private var emptyDetail: String {
        if !state.isReady { return state.message ?? "稍等片刻，复制过的内容即将就绪。" }
        if !state.query.isEmpty || state.contentFilter != "全部" { return "换个关键词，或试试其他分类。" }
        if state.isPaused { return "现有历史仍可使用，恢复后记录新的复制内容。" }
        return state.favoritesOnly ? "点击卡片上的星标，常用内容就会留在这里。" : "复制文本、链接、图片或文件，随时回到手边。"
    }
}


/// Keep native indicators disabled even when AppKit uses legacy/always-visible scrollers.
private struct HiddenNativeScrollIndicators: NSViewRepresentable {
    func makeNSView(context: Context) -> IndicatorGuardView { IndicatorGuardView() }
    func updateNSView(_ view: IndicatorGuardView, context: Context) { view.attach() }
    static func dismantleNSView(_ view: IndicatorGuardView, coordinator: ()) { view.detach() }

    final class IndicatorGuardView: NSView {
        private weak var scrollView: NSScrollView?
        private var observations: [NSKeyValueObservation] = []

        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); attach() }
        override func viewDidMoveToSuperview() {
            super.viewDidMoveToSuperview()
            attach()
            DispatchQueue.main.async { [weak self] in self?.attach() }
        }
        func attach() {
            guard window != nil, let scroll = enclosingScrollView else { detach(); return }
            if scrollView !== scroll {
                observations.removeAll()
                scrollView = scroll
                observations = [
                    scroll.observe(\.hasHorizontalScroller, options: [.new]) { [weak self] _, _ in
                        MainActor.assumeIsolated { self?.hideIndicators() }
                    },
                    scroll.observe(\.hasVerticalScroller, options: [.new]) { [weak self] _, _ in
                        MainActor.assumeIsolated { self?.hideIndicators() }
                    },
                    scroll.observe(\.scrollerStyle, options: [.new]) { [weak self] _, _ in
                        MainActor.assumeIsolated { self?.hideIndicators() }
                    }
                ]
            }
            hideIndicators()
        }
        func detach() {
            observations.removeAll()
            scrollView = nil
        }
        private func hideIndicators() {
            guard let scroll = scrollView else { return }
            if scroll.hasHorizontalScroller { scroll.hasHorizontalScroller = false }
            if scroll.hasVerticalScroller { scroll.hasVerticalScroller = false }
            scroll.horizontalScroller?.isHidden = true
            scroll.verticalScroller?.isHidden = true
        }
    }
}
