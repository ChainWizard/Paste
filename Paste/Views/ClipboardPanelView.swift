import SwiftUI

struct ClipboardPanelView: View {
    @ObservedObject var state: AppState
    let openSettings: () -> Void
    let close: () -> Void
    let focusSearch: () -> Void
    let searchReady: (NSSearchField) -> Void

    var body: some View {
        GeometryReader { geometry in
            let compact = geometry.size.width < 760
            VStack(spacing: 0) {
                toolbar(compact: compact)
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
        .sheet(item: $state.boardEditor) { board in BoardEditor(state: state, board: board) }
        .sheet(item: $state.textEditor) { request in TextItemEditor(state: state, request: request) }
        .sheet(item: $state.renameEntry) { entry in ItemNameEditor(state: state, entry: entry) }
        .alert(deletion?.title ?? "确认删除？",
               isPresented: Binding(get: { deletion != nil }, set: { if !$0 { state.boardRemoval = nil; state.clearRequest = nil } }),
               presenting: deletion) { request in
            Button("取消", role: .cancel) {}
            Button(request.actionTitle, role: .destructive, action: request.action)
        } message: { request in Text(request.explanation) }
    }

    private var deletion: PanelDeletion? {
        if let board = state.boardRemoval {
            return PanelDeletion(title: "删除分类板？", explanation: "分类板中的内容会留在历史中，之后遵循历史保留设置。", actionTitle: "删除分类板", action: { state.removePinboard(board) })
        }
        if let request = state.clearRequest {
            return PanelDeletion(title: request.title, explanation: request.explanation, actionTitle: "清空", action: { state.clear(includeFavorites: request.includeFavorites) })
        }
        return nil
    }

    private func toolbar(compact: Bool) -> some View {
                ZStack {
                    HStack(spacing: 10) {
                        Button(action: focusSearch) { Image(systemName: "magnifyingglass") }
                            .help("搜索 · ⌘F").accessibilityLabel("搜索")
                            .opacity(searching ? 0 : 1).frame(width: searching ? 0 : 20).clipped()
                        SearchField(text: $state.query, onReady: searchReady)
                            .frame(width: searching ? (compact ? 180 : 360) : 0, height: 25)
                            .opacity(searching ? 1 : 0).clipped().allowsHitTesting(searching).accessibilityHidden(!searching)
                        if compact || searching {
                            Menu(state.selectedPinboardID.flatMap { id in state.pinboards.first { $0.id == id }?.name } ?? (state.favoritesOnly ? "收藏" : "剪贴板")) {
                                Button("剪贴板") { state.selectScope() }
                                Button("收藏") { state.selectScope(favorites: true) }
                                ForEach(state.pinboards) { board in Button(board.name) { state.selectScope(board.id) } }
                                Divider()
                                Button("新建分类板…") { state.boardEditor = Pinboard(name: "") }
                                Button("新建文本…") { state.textEditor = TextEditRequest() }
                            }.fixedSize()
                        } else {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 4) {
                                    scopeButton("剪贴板", symbol: "clock.arrow.circlepath", favorite: false)
                                    scopeButton("收藏", symbol: "star", favorite: true)
                                    ForEach(state.pinboards) { board in boardTab(board) }
                                }.background(HiddenNativeScrollIndicators().frame(width: 0, height: 0).accessibilityHidden(true))
                            }.frame(width: boardStripWidth, height: 30)
                            Button { state.boardEditor = Pinboard(name: "") } label: { Image(systemName: "plus") }.help("新建分类板 · ⇧⌘N")
                        }
                        Menu {
                            Section("类型") { ForEach(["全部", "文本", "链接", "图片", "文件"], id: \.self) { filter in
                                Button { state.contentFilter = filter } label: {
                                    if state.contentFilter == filter { Label(filter, systemImage: "checkmark") }
                                    else { Text(filter) }
                                }
                            } }
                            Section("来源应用") {
                                Button("全部应用") { state.sourceFilter = nil }
                                ForEach(sources, id: \.0) { key, name in
                                    Button { state.sourceFilter = key } label: {
                                        if state.sourceFilter == key { Label(name, systemImage: "checkmark") } else { Text(name) }
                                    }
                                }
                            }
                            Section("日期") {
                                ForEach(["全部时间", "今天", "昨天", "本周"], id: \.self) { date in
                                    Button { state.dateFilter = date } label: {
                                        if state.dateFilter == date { Label(date, systemImage: "checkmark") } else { Text(date) }
                                    }
                                }
                            }
                            Divider()
                            Button("重置筛选") { state.contentFilter = "全部"; state.sourceFilter = nil; state.dateFilter = "全部时间" }
                        } label: { Image(systemName: "line.3.horizontal.decrease").foregroundStyle(hasFilters ? Color.accentColor : .primary) }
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
                        Menu {
                            Button("关于 Paste") { NSApp.orderFrontStandardAboutPanel(options: [:]) }
                            Divider()
                            Button("新文本项") { state.textEditor = TextEditRequest() }
                            Button("设置…", action: openSettings)
                            Button("使用指南…") { state.onShowGuide?() }
                            Button("键盘快捷键…") { state.settingsSection = "键盘快捷键"; openSettings() }
                            Divider()
                            Menu("暂停 Paste") {
                                Button(state.isPaused ? "恢复记录" : "暂停") { state.isPaused.toggle() }
                                ForEach([15, 30, 60, 180, 480], id: \.self) { minutes in
                                    Button(minutes < 60 ? "暂停 \(minutes) 分钟" : "暂停 \(minutes / 60) 小时") { state.pause(for: TimeInterval(minutes * 60)) }
                                }
                            }
                            Divider()
                            Button("隐藏面板", action: close)
                            Button("退出 Paste") { NSApp.terminate(nil) }
                        } label: { Image(systemName: "ellipsis").frame(width: 24, height: 28) }
                        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("更多操作")
                        .accessibilityLabel("更多操作")
                    }.allowsHitTesting(true)
                }.buttonStyle(.borderless).font(.system(size: 11)).padding(.horizontal, 18).frame(height: 48)
    }
    private var searching: Bool { state.searchExpanded || !state.query.isEmpty }
    private var boardStripWidth: CGFloat {
        let names = state.pinboards.reduce(0) { total, board in total + min(180, board.name.count * 11 + 32) }
        return min(440, CGFloat(164 + names))
    }
    private var hasFilters: Bool { state.contentFilter != "全部" || state.sourceFilter != nil || state.dateFilter != "全部时间" }
    private var sources: [(String, String)] {
        Dictionary(state.entries.map { ($0.source.bundleID ?? $0.source.name, $0.source.name) }, uniquingKeysWith: { a, _ in a }).sorted { $0.value < $1.value }.map { ($0.key, $0.value) }
    }
    private func boardTab(_ board: Pinboard) -> some View {
        Button { state.selectScope(board.id) } label: {
            HStack(spacing: 5) {
                Circle().fill(boardColor(board.color)).frame(width: 7, height: 7)
                Text(board.name).lineLimit(1)
            }.font(.system(size: 11, weight: .medium)).padding(.horizontal, 10).padding(.vertical, 6)
                .background(state.selectedPinboardID == board.id ? Color.primary.opacity(0.08) : .clear, in: Capsule())
        }.buttonStyle(.plain)
            .onDrop(of: [.text], isTargeted: nil) { state.acceptCardDrop($0, to: board) }
            .contextMenu {
                Button("编辑名称与颜色…") { state.boardEditor = board }
                Button("向左移动") { state.movePinboard(board, by: -1) }
                Button("向右移动") { state.movePinboard(board, by: 1) }
                Divider()
                Button("删除分类板…", role: .destructive) { state.boardRemoval = board }
            }
    }
    private func scopeButton(_ title: String, symbol: String, favorite: Bool) -> some View {
        Button { state.selectScope(favorites: favorite) } label: {
            Label(title, systemImage: symbol).font(.system(size: 11, weight: .medium))
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background((state.selectedPinboardID == nil && state.favoritesOnly == favorite) ? Color.primary.opacity(0.08) : .clear, in: Capsule())
        }.buttonStyle(.plain).accessibilityAddTraits((state.selectedPinboardID == nil && state.favoritesOnly == favorite) ? .isSelected : [])
    }
    private var emptyState: some View {
        VStack(spacing: 9) {
            Image(systemName: state.isPaused ? "pause.circle" : (state.favoritesOnly ? "star" : "clipboard"))
                .font(.system(size: 28, weight: .light)).foregroundStyle(.tertiary)
            Text(emptyTitle).font(.system(size: 14, weight: .medium))
            Text(emptyDetail).font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
            if !state.query.isEmpty || hasFilters {
                Button("重置搜索与分类") { state.query = ""; state.contentFilter = "全部"; state.sourceFilter = nil; state.dateFilter = "全部时间" }.buttonStyle(.borderless)
            } else if state.isPaused {
                Button("恢复记录") { state.isPaused = false }.buttonStyle(.borderless)
            }
        }.padding(20).accessibilityElement(children: .contain)
    }
    private var emptyTitle: String {
        if !state.isReady { return state.message == nil ? "正在读取历史" : "暂时无法读取历史" }
        if !state.query.isEmpty || hasFilters { return "没有找到相关内容" }
        if state.isPaused { return "记录已暂停" }
        if state.selectedPinboardID != nil { return "把常用内容放进分类板" }
        return state.favoritesOnly ? "把常用的内容留在这里" : "复制一点，留在这里"
    }
    private var emptyDetail: String {
        if !state.isReady { return state.message ?? "稍等片刻，复制过的内容即将就绪。" }
        if !state.query.isEmpty || hasFilters { return "换个关键词，或试试其他分类。" }
        if state.isPaused { return "现有历史仍可使用，恢复后记录新的复制内容。" }
        if state.selectedPinboardID != nil { return "拖入卡片，或通过卡片右键菜单固定到这里。" }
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

func boardColor(_ name: String) -> Color {
    switch name { case "red": .red; case "orange": .orange; case "green": .green; case "purple": .purple; case "pink": .pink; default: .blue }
}

private struct BoardEditor: View {
    @ObservedObject var state: AppState
    @State var board: Pinboard
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("分类板").font(.title2.bold())
            TextField("名称", text: $board.name).textFieldStyle(.roundedBorder)
            HStack(spacing: 12) {
                ForEach(Pinboard.colors, id: \.self) { color in
                    Button { board.color = color } label: {
                        Circle().fill(boardColor(color)).frame(width: 24, height: 24)
                            .overlay { if board.color == color { Image(systemName: "checkmark").foregroundStyle(.white) } }
                    }.buttonStyle(.plain).accessibilityLabel(color)
                }
            }
            Text("拖入卡片或使用右键固定。分类板中的内容不会随普通历史清理。").font(.footnote).foregroundStyle(.secondary)
            if let message = state.message { Text(message).font(.footnote).foregroundStyle(.orange) }
            HStack { Button("取消") { state.boardEditor = nil }.keyboardShortcut(.cancelAction); Spacer()
                Button("保存") { state.savePinboard(board) }.keyboardShortcut(.defaultAction)
                    .disabled(board.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }.padding(24).frame(width: 380).onAppear { state.message = nil }
    }
}

private struct TextItemEditor: View {
    @ObservedObject var state: AppState
    let request: TextEditRequest
    @State private var text: String
    init(state: AppState, request: TextEditRequest) { self.state = state; self.request = request; _text = State(initialValue: request.text) }
    var body: some View {
        VStack(spacing: 16) {
            HStack { Text(request.entryID == nil ? "新文本" : "编辑文本").font(.title2.bold()); Spacer() }
            TextEditor(text: $text).font(.body).frame(minHeight: 240).padding(8)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
            if let message = state.message { Text(message).font(.footnote).foregroundStyle(.orange) }
            HStack {
                Text("\(text.count) 个字符").font(.footnote).foregroundStyle(.secondary)
                Spacer()
                Button("取消") { state.textEditor = nil }.keyboardShortcut(.cancelAction)
                Button("保存") { state.saveText(request, text: text) }.keyboardShortcut("s", modifiers: .command)
                    .disabled(text.isEmpty || text.utf8.count > 1_048_576)
            }
        }.padding(24).frame(width: 560, height: 390).onAppear { state.message = nil }
    }
}

private struct ItemNameEditor: View {
    @ObservedObject var state: AppState
    let entry: ClipboardEntry
    @State private var name: String
    init(state: AppState, entry: ClipboardEntry) { self.state = state; self.entry = entry; _name = State(initialValue: entry.customTitle ?? "") }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("重命名").font(.title2.bold())
            TextField("显示名称（留空恢复默认）", text: $name).textFieldStyle(.roundedBorder)
            Text("只更改卡片名称，复制内容保持原样。").font(.footnote).foregroundStyle(.secondary)
            if let message = state.message { Text(message).font(.footnote).foregroundStyle(.orange) }
            HStack { Button("取消") { state.renameEntry = nil }.keyboardShortcut(.cancelAction); Spacer()
                Button("保存") { state.rename(entry, title: name) }.keyboardShortcut(.defaultAction)
            }
        }.padding(24).frame(width: 380).onAppear { state.message = nil }
    }
}

private struct PanelDeletion {
    let title: String
    let explanation: String
    let actionTitle: String
    let action: () -> Void
}
