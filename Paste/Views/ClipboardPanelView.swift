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
                ZStack {
                    HStack(spacing: 10) {
                        SearchField(text: $state.query, onReady: searchReady)
                            .frame(width: compact ? 116 : 180, height: 25)
                        scopeButton("剪贴板", symbol: "clock.arrow.circlepath", favorite: false)
                        scopeButton("收藏", symbol: "star", favorite: true)
                        Menu {
                            ForEach(["全部", "文本", "链接", "图片", "文件"], id: \.self) { filter in
                                Button { state.contentFilter = filter } label: {
                                    if state.contentFilter == filter { Label(filter, systemImage: "checkmark") }
                                    else { Text(filter) }
                                }
                            }
                        } label: { Image(systemName: "line.3.horizontal.decrease") }
                        .menuStyle(.borderlessButton).fixedSize().help("筛选内容类型")
                        .accessibilityLabel("内容类型：\(state.contentFilter)")
                    }
                    HStack {
                        if !compact {
                            if state.isSearching { ProgressView().controlSize(.mini) }
                            if state.unseenCount > 0 { Button("\(state.unseenCount) 条新记录") { state.beginBrowsing() } }
                            if state.isPaused { Label("已暂停", systemImage: "pause.circle").foregroundStyle(.secondary) }
                        }
                        Spacer()
                        Button(action: close) { Image(systemName: "xmark").font(.system(size: 11)).frame(width: 22, height: 28) }
                            .help("关闭面板 · Esc").accessibilityLabel("关闭面板")
                    }.allowsHitTesting(true)
                }.buttonStyle(.borderless).font(.system(size: 11)).padding(.horizontal, 18).frame(height: 48)
                if state.filteredEntries.isEmpty {
                    emptyState.frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollViewReader { proxy in
                        ScrollView(.horizontal) {
                            LazyHStack(spacing: 14) {
                                ForEach(Array(state.filteredEntries.enumerated()), id: \.element.id) { index, entry in ClipboardCardView(entry: entry, state: state, quickNumber: index < 9 ? index + 1 : nil).id(entry.id) }
                            }.padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 22)
                                .background(HiddenNativeScrollIndicators().frame(width: 0, height: 0).accessibilityHidden(true))
                        }.scrollIndicators(.hidden)
                        .onChange(of: state.selectedID) { _, id in
                            guard let id else { return }
                            if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { proxy.scrollTo(id) }
                            else { withAnimation(.easeOut(duration: 0.16)) { proxy.scrollTo(id) } }
                        }
                    }
                }
            }
            .overlay(alignment: .bottom) {
                if let message = state.message {
                    HStack(spacing: 8) {
                        Text(message).lineLimit(2)
                        Button { state.message = nil } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain).accessibilityLabel("关闭提示")
                    }.font(.system(size: 11)).padding(.horizontal, 12).padding(.vertical, 7)
                        .background(.regularMaterial, in: Capsule()).padding(8)
                }
            }
        }
        .alert(state.clearRequest?.title ?? "清空历史？",
               isPresented: Binding(get: { state.clearRequest != nil }, set: { if !$0 { state.clearRequest = nil } }),
               presenting: state.clearRequest) { request in
            Button("取消", role: .cancel) {}
            Button("清空", role: .destructive) { state.clear(includeFavorites: request.includeFavorites) }
        } message: { request in Text(request.explanation) }
    }

    private func scopeButton(_ title: String, symbol: String, favorite: Bool) -> some View {
        Button { state.favoritesOnly = favorite } label: {
            Label(title, systemImage: symbol).font(.system(size: 11, weight: .medium))
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(state.favoritesOnly == favorite ? Color.primary.opacity(0.08) : .clear, in: Capsule())
        }.buttonStyle(.plain).accessibilityAddTraits(state.favoritesOnly == favorite ? .isSelected : [])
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
