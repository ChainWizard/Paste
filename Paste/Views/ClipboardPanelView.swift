import SwiftUI

struct ClipboardPanelView: View {
    @ObservedObject var state: AppState
    let openSettings: () -> Void
    let close: () -> Void
    let focusSearch: () -> Void
    let searchReady: (NSSearchField) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var boardContentWidth: CGFloat = 0

    var body: some View {
        GeometryReader { geometry in
            VStack(spacing: 0) {
                toolbar(width: geometry.size.width)
                if state.filteredEntries.isEmpty {
                    emptyState.frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollViewReader { proxy in
                        ScrollView(.horizontal) {
                            LazyHStack(spacing: 24) {
                                ForEach(Array(state.filteredEntries.enumerated()), id: \.element.id) { index, entry in ClipboardCardView(entry: entry, state: state, quickNumber: index < 9 ? index + 1 : nil).id(entry.id) }
                            }.padding(.horizontal, 22).padding(.top, 8).padding(.bottom, 24)
                                .background(HiddenNativeScrollIndicators(cardStrip: true).frame(width: 0, height: 0).accessibilityHidden(true))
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
                            .buttonStyle(.plain).accessibilityLabel(L("关闭提示"))
                    }.font(.system(size: 11)).padding(.horizontal, 12).padding(.vertical, 7)
                        .background(.regularMaterial, in: Capsule()).padding(8)
                }
            }
        }
        .localizedInterface()
        .sheet(item: $state.smartBoardEditor) { board in SmartBoardEditor(state: state, board: board) }
        .sheet(item: $state.textEditor) { request in TextItemEditor(state: state, request: request) }
        .sheet(item: $state.renameEntry) { entry in ItemNameEditor(state: state, entry: entry) }
        .alert(deletion?.title ?? L("确认删除？"),
               isPresented: Binding(get: { deletion != nil }, set: { if !$0 { state.boardRemoval = nil; state.clearRequest = nil } }),
               presenting: deletion) { request in
            Button(L("取消"), role: .cancel) {}
            Button(request.actionTitle, role: .destructive, action: request.action)
        } message: { request in Text(request.explanation) }
    }

    private var deletion: PanelDeletion? {
        if let board = state.boardRemoval {
            return PanelDeletion(title: L("删除分类板？"), explanation: L("分类板中的内容会留在历史中，之后遵循历史保留设置。"), actionTitle: L("删除分类板"), action: { state.removePinboard(board) })
        }
        if let request = state.clearRequest {
            return PanelDeletion(title: request.title, explanation: request.explanation, actionTitle: L("清空"), action: { state.clear(includeFavorites: request.includeFavorites) })
        }
        return nil
    }

    private func toolbar(width: CGFloat) -> some View {
        let compact = width < 760
        return ZStack {
            HStack(spacing: searching ? 10 : 12) {
                Button(action: focusSearch) { Image(systemName: "magnifyingglass").font(.system(size: 15)) }
                    .help(state.isPanelShortcutEnabled(.search) ? "\(L("搜索")) · \(state.panelShortcut(for: .search).display)" : L("搜索")).accessibilityLabel(L("搜索"))
                    .foregroundStyle(hasFilters ? Color.accentColor : .primary)
                    .frame(width: searching ? 0 : 22).opacity(searching ? 0 : 1).clipped().accessibilityHidden(searching)
                SearchField(text: $state.query, onReady: searchReady, onFocusChange: { state.searchFocused = $0 })
                    .padding(.leading, 26)
                    .padding(.trailing, 26)
                    .frame(width: searching ? searchFieldWidth(width) : 0, height: 28)
                    .background(Color.primary.opacity(0.055), in: Capsule())
                    .overlay(Capsule().strokeBorder(state.searchFocused ? Color.accentColor.opacity(0.55) : .clear, lineWidth: 2)
                        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: state.searchFocused))
                    .overlay(alignment: .leading) {
                        Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(.secondary)
                            .padding(.leading, 9).allowsHitTesting(false).accessibilityHidden(true)
                    }
                    .overlay(alignment: .trailing) {
                        if searching { filterMenu.frame(width: 26).padding(.trailing, 3) }
                    }
                    .opacity(searching ? 1 : 0).clipped().allowsHitTesting(searching).accessibilityHidden(!searching)
                if compact {
                    Menu {
                        Button(L("剪贴板")) { state.selectScope() }
                        if state.showCommands { Button(L("命令")) { state.selectCommands() } }
                        Button(L("收藏")) { state.selectScope(favorites: true) }
                        ForEach(state.pinboards) { board in Button(board.name) { state.selectScope(board.id) } }
                        Divider()
                        Button(L("新建分类板…")) { state.beginBoardCreation() }
                    } label: {
                        if searching { Image(systemName: state.commandsOnly ? "terminal" : "clock.arrow.circlepath") }
                        else if state.commandsOnly { Text(L("命令")) }
                        else { Text(state.selectedPinboardID.flatMap { id in state.pinboards.first { $0.id == id }?.name } ?? (state.favoritesOnly ? L("收藏") : L("剪贴板"))) }
                    }.menuStyle(.borderlessButton).fixedSize()
                } else {
                    ScrollViewReader { proxy in
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                scopeButton(L("剪贴板"), symbol: "clock.arrow.circlepath", favorite: false).id("history")
                                if state.showCommands { scopeButton(L("命令"), symbol: "terminal", favorite: false, command: true).id("commands") }
                                scopeButton(L("收藏"), symbol: "star", favorite: true).id("favorites")
                                ForEach(state.pinboards.filter { $0.id != state.boardEditor?.id }) { board in boardTab(board).id(board.id.uuidString) }
                            }
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(.horizontal, 3)
                            .background(GeometryReader { geometry in
                                Color.clear.preference(key: BoardStripWidthPreference.self, value: geometry.size.width)
                            })
                            .background(HiddenNativeScrollIndicators().frame(width: 0, height: 0).accessibilityHidden(true))
                        }.frame(width: boardStripWidth(containerWidth: width), height: 30)
                        .onPreferenceChange(BoardStripWidthPreference.self) { boardContentWidth = $0 }
                        .onChange(of: boardContentWidth) { _, _ in proxy.scrollTo(selectedBoardAnchor, anchor: selectedBoardAnchor == "history" ? .leading : nil) }
                        .onChange(of: selectedBoardAnchor) { _, id in proxy.scrollTo(id, anchor: id == "history" ? .leading : nil) }
                    }
                }
                if let board = state.boardEditor {
                    inlineBoardTitle(board)
                        .transition(reduceMotion ? .identity : .opacity.combined(with: .scale(scale: 0.96)))
                }
                if !searching {
                    Button { state.beginBoardCreation() } label: { Image(systemName: "plus").font(.system(size: 15, weight: .light)) }
                        .frame(width: 22, height: 28)
                        .help(state.isPanelShortcutEnabled(.newBoard) ? "\(L("新建分类板")) · \(state.panelShortcut(for: .newBoard).display)" : L("新建分类板"))
                        .contextMenu { Button(L("新建智能分类板…")) { state.beginSmartBoardCreation() } }
                }
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: searching)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: state.boardEditor?.id)
            HStack {
                if !compact {
                    if state.isSearching { ProgressView().controlSize(.mini) }
                    if state.unseenCount > 0 { Button(L10n.count(state.unseenCount, .newItems)) { state.beginBrowsing() } }
                    if state.isPaused { Label(L("已暂停"), systemImage: "pause.circle").foregroundStyle(.secondary) }
                }
                Spacer()
                PanelActionsMenu(state: state, openSettings: openSettings, close: close)
                    .frame(width: 24, height: 28)
            }.allowsHitTesting(true)
        }.buttonStyle(.borderless).font(.system(size: 12)).padding(.horizontal, 22).frame(height: 60)
    }
    private var filterMenu: some View {
        Menu {
            Button(L("新建智能分类板…")) { state.beginSmartBoardCreation() }
            Divider()
            Section(L("类型")) { ForEach(["all", "text", "link", "image", "files", "color", "code", "json"], id: \.self) { filter in
                Button { state.contentFilter = filter } label: {
                    if state.contentFilter == filter { Label((["color": L("色值"), "code": L("代码"), "json": "JSON"][filter] ?? L10n.string(filter)), systemImage: "checkmark") } else { Text((["color": L("色值"), "code": L("代码"), "json": "JSON"][filter] ?? L10n.string(filter))) }
                }
            } }
            Section(L("来源应用")) {
                Button(L("全部应用")) { state.sourceFilter = nil }
                ForEach(sources, id: \.0) { key, name in
                    Button { state.sourceFilter = key } label: {
                        if state.sourceFilter == key { Label(name, systemImage: "checkmark") } else { Text(name) }
                    }
                }
            }
            Section(L("日期")) {
                ForEach(["anyTime", "today", "yesterday", "thisWeek"], id: \.self) { date in
                    Button { state.dateFilter = date } label: {
                        if state.dateFilter == date { Label(L10n.string(date), systemImage: "checkmark") } else { Text(L10n.string(date)) }
                    }
                }
            }
            Divider()
            Toggle(L("只看收藏"), isOn: $state.favoritesOnly)
            Button(L("重置筛选")) { state.contentFilter = "all"; state.sourceFilter = nil; state.dateFilter = "anyTime"; state.favoritesOnly = false }
        } label: { Image(systemName: "line.3.horizontal.decrease").foregroundStyle(hasFilters ? Color.accentColor : .secondary) }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help(L("筛选")).accessibilityLabel(L("内容类型：\(L10n.string(state.contentFilter))"))
    }
    private var searching: Bool { state.searchExpanded || !state.query.isEmpty }
    private var selectedBoardAnchor: String { state.commandsOnly ? "commands" : state.selectedPinboardID?.uuidString ?? (state.favoritesOnly ? "favorites" : "history") }
    private func searchFieldWidth(_ width: CGFloat) -> CGFloat { min(750, max(150, width - (width < 760 ? 180 : 360))) }
    private func boardStripWidth(containerWidth: CGFloat) -> CGFloat {
        // Measure the actual SwiftUI row, including symbols, padding and spacing.
        // Estimating from text alone clipped even two short board names.
        let editorWidth = state.boardEditor.map { min(200, max(48, $0.name.widthForPanel + 8)) + 44 } ?? 0
        let controlsWidth = searching ? searchFieldWidth(containerWidth) + 30 : 92
        let available = max(40, containerWidth - 100 - controlsWidth - editorWidth)
        return min(max(1, boardContentWidth), searching ? 170 : 440, available)
    }
    private var hasFilters: Bool { state.contentFilter != "all" || state.sourceFilter != nil || state.dateFilter != "anyTime" }
    private var sources: [(String, String)] {
        Dictionary(state.entries.map { ($0.source.bundleID ?? $0.source.name, $0.source.name) }, uniquingKeysWith: { a, _ in a }).sorted { $0.value < $1.value }.map { ($0.key, $0.value) }
    }
    private func inlineBoardTitle(_ board: Pinboard) -> some View {
        HStack(spacing: 5) {
            Circle().fill(boardColor(board.color)).frame(width: 11, height: 11)
            InlineBoardNameField(state: state, boardID: board.id)
                .frame(width: min(200, max(48, board.name.widthForPanel + 8)), height: 22)
        }.padding(.horizontal, 8).padding(.vertical, 3)
            .background(Color.primary.opacity(0.08), in: Capsule())
            .overlay(Capsule().strokeBorder(Color.accentColor.opacity(0.65), lineWidth: 2))
            .id(board.id)
    }
    private func boardTab(_ board: Pinboard) -> some View {
        Button { state.selectScope(board.id) } label: {
            HStack(spacing: 5) {
                Image(systemName: board.rule == nil ? "circle.fill" : "line.3.horizontal.decrease.circle.fill").foregroundStyle(boardColor(board.color)).frame(width: 11, height: 11)
                if !searching { Text(board.name).lineLimit(1) }
            }.font(.system(size: 12, weight: .medium)).padding(.horizontal, searching ? 4 : 8).padding(.vertical, 5)
                .background(state.selectedPinboardID == board.id ? Color.primary.opacity(0.08) : .clear, in: Capsule())
        }.buttonStyle(.plain).fixedSize(horizontal: true, vertical: false).help(board.name).accessibilityLabel(board.name)
            .onDrag { state.pinboardDragProvider(board) }
            .modifier(PinboardTabDropTarget(state: state, board: board))
            .contextMenu {
                if board.rule != nil { Button(L("编辑规则…")) { state.message = nil; state.smartBoardEditor = board } }
                Button(L("重命名")) { state.searchExpanded = false; state.query = ""; state.boardEditor = board }
                Menu(L("颜色")) {
                    ForEach(Pinboard.colors, id: \.self) { color in
                        Button { var changed = board; changed.color = color; state.savePinboard(changed) } label: {
                            Label(["blue": L("蓝色"), "red": L("红色"), "orange": L("橙色"), "green": L("绿色"), "purple": L("紫色"), "pink": L("粉色")][color] ?? color, systemImage: board.color == color ? "checkmark.circle.fill" : "circle.fill")
                        }
                    }
                }
                Button(L("向左移动")) { state.movePinboard(board, by: L10n.selectionOffset(forPhysicalOffset: -1)) }
                Button(L("向右移动")) { state.movePinboard(board, by: L10n.selectionOffset(forPhysicalOffset: 1)) }
                Divider()
                Button(L("删除分类板…"), role: .destructive) { state.boardRemoval = board }
            }
    }
    private func scopeButton(_ title: String, symbol: String, favorite: Bool, command: Bool = false) -> some View {
        let selected = command ? state.commandsOnly : (!state.commandsOnly && state.selectedPinboardID == nil && state.favoritesOnly == favorite)
        return Button { if command { state.selectCommands() } else { state.selectScope(favorites: favorite) } } label: {
            Label { if !searching { Text(title) } } icon: { Image(systemName: symbol) }.font(.system(size: 12, weight: .medium))
                .padding(.horizontal, searching ? 4 : 9).padding(.vertical, 5)
                .background(selected ? Color.primary.opacity(0.08) : .clear, in: Capsule())
        }.buttonStyle(.plain).accessibilityLabel(title).help(title).accessibilityAddTraits(selected ? .isSelected : [])
    }
    private var emptyState: some View {
        VStack(spacing: 10) {
            Text(emptyTitle).font(.system(size: 15)).foregroundStyle(.secondary)
            if !state.isReady, let message = state.message { Text(message).font(.footnote).foregroundStyle(.secondary) }
            if !state.query.isEmpty || hasFilters {
                Button(L("重置筛选")) { state.query = ""; state.contentFilter = "all"; state.sourceFilter = nil; state.dateFilter = "anyTime" }.buttonStyle(.borderless)
            } else if let board = state.pinboards.first(where: { $0.id == state.selectedPinboardID && $0.rule != nil }) {
                Button(L("编辑规则…")) { state.message = nil; state.smartBoardEditor = board }.buttonStyle(.borderless)
            } else if state.isPaused { Button(L("恢复记录")) { state.isPaused = false }.buttonStyle(.borderless) }
        }.padding(.bottom, 34).accessibilityElement(children: .contain)
    }
    private var emptyTitle: String {
        if !state.isReady { return state.message == nil ? L("正在读取历史") : L("暂时无法读取历史") }
        if !state.query.isEmpty || hasFilters { return L("没有找到相关内容") }
        if state.isPaused { return L("记录已暂停") }
        if state.pinboards.first(where: { $0.id == state.selectedPinboardID })?.rule != nil { return L("暂无符合规则的记录") }
        if state.selectedPinboardID != nil { return L("分类板为空") }
        if state.commandsOnly { return L("暂无命令") }
        return state.favoritesOnly ? L("收藏为空") : L("历史记录为空")
    }

}

private struct TabWidthPreference: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

private struct PinboardTabDropTarget: ViewModifier {
    let state: AppState
    let board: Pinboard
    @State private var width: CGFloat = 0
    @State private var insertionAfter: Bool?
    @Environment(\.layoutDirection) private var direction
    func body(content: Content) -> some View {
        content
            .background(GeometryReader { geometry in Color.clear.preference(key: TabWidthPreference.self, value: geometry.size.width) })
            .onPreferenceChange(TabWidthPreference.self) { width = $0 }
            .overlay(alignment: insertionAfter == true ? .trailing : .leading) {
                if insertionAfter != nil { Capsule().fill(Color.accentColor).frame(width: 2, height: 24).allowsHitTesting(false) }
            }
            .onDrop(of: [AppState.pinboardDragType, .text], delegate: PinboardTabDropDelegate(state: state, board: board, width: width, rightToLeft: direction == .rightToLeft, insertionAfter: $insertionAfter))
    }
}

struct PinboardTabDropDelegate: DropDelegate {
    let state: AppState
    let board: Pinboard
    let width: CGFloat
    let rightToLeft: Bool
    @Binding var insertionAfter: Bool?
    static func isAfter(x: CGFloat, width: CGFloat, rightToLeft: Bool) -> Bool { rightToLeft ? x < width / 2 : x >= width / 2 }
    func validateDrop(info: DropInfo) -> Bool {
        info.hasItemsConforming(to: [AppState.pinboardDragType]) || (board.rule == nil && info.hasItemsConforming(to: [.text]))
    }
    func dropUpdated(info: DropInfo) -> DropProposal? {
        guard validateDrop(info: info) else { return DropProposal(operation: .forbidden) }
        if info.hasItemsConforming(to: [AppState.pinboardDragType]) {
            insertionAfter = Self.isAfter(x: info.location.x, width: width, rightToLeft: rightToLeft)
            return DropProposal(operation: .move)
        }
        insertionAfter = nil
        return DropProposal(operation: .copy)
    }
    func dropExited(info: DropInfo) { insertionAfter = nil }
    func performDrop(info: DropInfo) -> Bool {
        insertionAfter = nil
        if info.hasItemsConforming(to: [AppState.pinboardDragType]) {
            return state.acceptPinboardDrop(info.itemProviders(for: [AppState.pinboardDragType]), relativeTo: board.id,
                after: Self.isAfter(x: info.location.x, width: width, rightToLeft: rightToLeft))
        }
        return state.acceptCardDrop(info.itemProviders(for: [.text]), to: board)
    }
}

private struct BoardStripWidthPreference: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// A pull-down button anchors the first menu row below the toolbar instead of
/// aligning the selected item above the ellipsis as a pop-up menu does.
private struct PanelActionsMenu: NSViewRepresentable {
    @ObservedObject var state: AppState
    let openSettings: () -> Void
    let close: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> NSPopUpButton {
        let button = NSPopUpButton(frame: .zero, pullsDown: true)
        button.isBordered = false
        button.preferredEdge = .minY
        button.autoenablesItems = false
        button.menu = context.coordinator.makeMenu()
        if let cell = button.cell as? NSPopUpButtonCell {
            cell.usesItemFromMenu = false
            cell.arrowPosition = .noArrow
            let display = NSMenuItem(title: "", action: nil, keyEquivalent: "")
            display.image = NSImage(systemSymbolName: "ellipsis", accessibilityDescription: L("更多操作"))?
                .withSymbolConfiguration(.init(pointSize: 15, weight: .semibold))
            cell.menuItem = display
        }
        button.imagePosition = .imageOnly
        button.toolTip = L("更多操作")
        button.setAccessibilityLabel(L("更多操作"))
        return button
    }
    func updateNSView(_ button: NSPopUpButton, context: Context) {
        context.coordinator.parent = self
        context.coordinator.pauseItem?.title = state.isPaused ? L("恢复记录") : L("暂停")
    }

    @MainActor final class Coordinator: NSObject {
        var parent: PanelActionsMenu
        var pauseItem: NSMenuItem?
        init(_ parent: PanelActionsMenu) { self.parent = parent }
        enum Action: Int { case about, newText, settings, guide, shortcuts, pause, hide, quit }
        private func item(_ title: String, _ action: Action?, symbol: String? = nil) -> NSMenuItem {
            let result = NSMenuItem(title: title, action: action == nil ? nil : #selector(invoke(_:)), keyEquivalent: "")
            result.target = self
            if let action { result.tag = action.rawValue }
            if let symbol { result.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
            return result
        }
        func makeMenu() -> NSMenu {
            let menu = NSMenu()
            menu.autoenablesItems = false
            menu.addItem(item(L("关于 Paste"), .about, symbol: "info.circle"))
            menu.addItem(.separator())
            menu.addItem(item(L("新文本项"), .newText, symbol: "square.and.pencil"))
            menu.addItem(item(L("设置…"), .settings, symbol: "gearshape"))
            menu.addItem(.separator())
            let help = item(L("帮助"), nil, symbol: "questionmark.circle")
            let helpMenu = NSMenu(); helpMenu.autoenablesItems = false
            helpMenu.addItem(item(L("入门指南"), .guide))
            helpMenu.addItem(item(L("键盘快捷键"), .shortcuts))
            help.submenu = helpMenu; menu.addItem(help)
            menu.addItem(.separator())
            let pause = item(L("暂停 Paste"), nil, symbol: "pause.circle")
            let pauseMenu = NSMenu(); pauseMenu.autoenablesItems = false
            let toggle = item(parent.state.isPaused ? L("恢复记录") : L("暂停"), .pause)
            pauseItem = toggle; pauseMenu.addItem(toggle)
            for minutes in [15, 30, 60, 180, 480] {
                let title = minutes < 60 ? L("暂停 \(L10n.count(minutes, .minutes))") : L("暂停 \(L10n.count(minutes / 60, .hours))")
                let timed = NSMenuItem(title: title, action: #selector(pauseTemporarily(_:)), keyEquivalent: "")
                timed.tag = minutes; timed.target = self; pauseMenu.addItem(timed)
            }
            pause.submenu = pauseMenu; menu.addItem(pause)
            menu.addItem(item(L("隐藏面板"), .hide))
            menu.addItem(item(L("退出 Paste"), .quit, symbol: "xmark.square"))
            return menu
        }
        @objc private func invoke(_ sender: NSMenuItem) {
            guard let action = Action(rawValue: sender.tag) else { return }
            switch action {
            case .about: parent.state.onShowAbout?()
            case .newText: parent.state.textEditor = TextEditRequest()
            case .settings: parent.openSettings()
            case .guide: parent.state.onShowGuide?()
            case .shortcuts: parent.state.settingsSection = "shortcuts"; parent.openSettings()
            case .pause: parent.state.isPaused.toggle()
            case .hide: parent.close()
            case .quit: NSApp.terminate(nil)
            }
        }
        @objc private func pauseTemporarily(_ sender: NSMenuItem) {
            parent.state.pause(for: TimeInterval(sender.tag * 60))
        }
    }
}

/// Keep native indicators disabled even when AppKit uses legacy/always-visible scrollers.
private struct HiddenNativeScrollIndicators: NSViewRepresentable {
    var cardStrip = false
    func makeNSView(context: Context) -> IndicatorGuardView {
        let view = IndicatorGuardView(); view.cardStrip = cardStrip; return view
    }
    func updateNSView(_ view: IndicatorGuardView, context: Context) { view.cardStrip = cardStrip; view.attach() }
    static func dismantleNSView(_ view: IndicatorGuardView, coordinator: ()) { view.detach() }

    final class IndicatorGuardView: NSView {
        var cardStrip = false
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
            if cardStrip, scrollView?.identifier?.rawValue == "Paste.cardStrip" { scrollView?.identifier = nil }
            scrollView = nil
        }
        private func hideIndicators() {
            guard let scroll = scrollView else { return }
            if cardStrip { scroll.identifier = NSUserInterfaceItemIdentifier("Paste.cardStrip") }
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

private struct InlineBoardNameField: NSViewRepresentable {
    @ObservedObject var state: AppState
    let boardID: UUID
    func makeCoordinator() -> Coordinator { Coordinator(state: state, boardID: boardID) }
    func makeNSView(context: Context) -> TitleField {
        let field = TitleField()
        field.stringValue = state.boardEditor?.name ?? L("未命名")
        field.placeholderString = L("未命名")
        field.isBordered = false; field.isBezeled = false; field.drawsBackground = false
        field.focusRingType = .none
        field.alignment = .natural
        field.userInterfaceLayoutDirection = L10n.isRTL ? .rightToLeft : .leftToRight
        field.font = .systemFont(ofSize: 12, weight: .medium)
        field.delegate = context.coordinator
        field.setAccessibilityLabel(L("分类板名称"))
        return field
    }
    func updateNSView(_ field: TitleField, context: Context) {
        // AppKit owns the field editor and marked text during Chinese composition.
    }
    final class TitleField: NSTextField {
        private var focused = false
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil, !focused else { return }
            focused = true
            DispatchQueue.main.async { [weak self] in
                guard let self, let window = self.window, window.canBecomeKey else { return }
                self.selectText(nil)
            }
        }
    }
    final class Coordinator: NSObject, NSTextFieldDelegate {
        let state: AppState
        let boardID: UUID
        init(state: AppState, boardID: UUID) { self.state = state; self.boardID = boardID }
        func controlTextDidChange(_ notification: Notification) {
            guard state.boardEditor?.id == boardID, let field = notification.object as? NSTextField,
                  (field.currentEditor() as? NSTextView)?.hasMarkedText() != true else { return }
            state.boardEditor?.name = field.stringValue
        }
        func controlTextDidEndEditing(_ notification: Notification) {
            guard state.boardEditor?.id == boardID else { return }
            if let field = notification.object as? NSTextField { state.boardEditor?.name = field.stringValue }
            state.commitBoardEditing()
        }
        func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
            guard !textView.hasMarkedText() else { return false }
            if command == #selector(NSResponder.insertNewline(_:)) {
                state.boardEditor?.name = textView.string
                state.commitBoardEditing()
                control.window?.makeFirstResponder(control.window?.contentView)
                return true
            }
            if command == #selector(NSResponder.cancelOperation(_:)) {
                state.boardEditor = nil
                control.window?.makeFirstResponder(control.window?.contentView)
                return true
            }
            return false
        }
    }
}

private struct TextItemEditor: View {
    @ObservedObject var state: AppState
    let request: TextEditRequest
    @State private var text: String
    init(state: AppState, request: TextEditRequest) { self.state = state; self.request = request; _text = State(initialValue: request.text) }
    var body: some View {
        VStack(spacing: 16) {
            HStack { Text(request.entryID == nil ? L("新文本") : L("编辑文本")).font(.system(size: 15, weight: .semibold)); Spacer() }
            TextEditor(text: $text).font(.body).frame(minHeight: 240).padding(8)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
            if let message = state.message { Text(message).font(.footnote).foregroundStyle(.orange) }
            HStack {
                Text(L10n.count(text.count, .characters)).font(.footnote).foregroundStyle(.secondary)
                Spacer()
                Button(L("取消")) { state.textEditor = nil }.keyboardShortcut(.cancelAction)
                Button(L("保存")) { state.saveText(request, text: text) }.keyboardShortcut("s", modifiers: .command)
                    .disabled(text.isEmpty || text.utf8.count > 1_048_576)
            }
        }.padding(20).frame(width: 520, height: 360).onAppear { state.message = nil }
    }
}

private struct ItemNameEditor: View {
    @ObservedObject var state: AppState
    let entry: ClipboardEntry
    @State private var name: String
    init(state: AppState, entry: ClipboardEntry) { self.state = state; self.entry = entry; _name = State(initialValue: entry.customTitle ?? "") }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(L("重命名")).font(.system(size: 15, weight: .semibold))
            TextField(L("显示名称（留空恢复默认）"), text: $name).textFieldStyle(.roundedBorder)
            Text(L("只更改卡片名称，复制内容保持原样。")).font(.footnote).foregroundStyle(.secondary)
            if let message = state.message { Text(message).font(.footnote).foregroundStyle(.orange) }
            HStack { Button(L("取消")) { state.renameEntry = nil }.keyboardShortcut(.cancelAction); Spacer()
                Button(L("保存")) { state.rename(entry, title: name) }.keyboardShortcut(.defaultAction)
            }
        }.padding(20).frame(width: 340).onAppear { state.message = nil }
    }
}

private struct PanelDeletion {
    let title: String
    let explanation: String
    let actionTitle: String
    let action: () -> Void
}
