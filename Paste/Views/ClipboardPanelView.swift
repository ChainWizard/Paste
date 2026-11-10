import SwiftUI

struct ClipboardPanelView: View {
    @ObservedObject var state: AppState
    let openSettings: () -> Void
    let close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 16) {
                Label("Paste", systemImage: "clipboard").font(.system(size: 17, weight: .semibold))
                Picker("内容范围", selection: $state.favoritesOnly) {
                    Text("历史").tag(false)
                    Text("收藏").tag(true)
                }.pickerStyle(.segmented).frame(width: 140).labelsHidden()
                Spacer(minLength: 12)
                HStack(spacing: 7) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("搜索复制过的内容", text: $state.query).textFieldStyle(.plain)
                }.padding(8).frame(width: 240).background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
                Button { state.isPaused.toggle() } label: {
                    Image(systemName: state.isPaused ? "play" : "pause")
                }.help(state.isPaused ? "恢复记录" : "暂停记录").accessibilityLabel(state.isPaused ? "恢复记录" : "暂停记录")
                Button(action: openSettings) { Image(systemName: "slider.horizontal.3") }.help("设置").accessibilityLabel("设置")
                Button(action: close) { Image(systemName: "xmark") }.help("关闭面板").accessibilityLabel("关闭面板")
            }.buttonStyle(.borderless).padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 12)
            HStack {
                Text("\(state.favoritesOnly ? "已收藏" : "最近复制") · \(state.filteredEntries.count) 项").font(.system(size: 11)).foregroundStyle(.secondary)
                if state.unseenCount > 0 {
                    Button("显示 \(state.unseenCount) 条新记录") { state.beginBrowsing() }.font(.system(size: 11)).buttonStyle(.borderless)
                }
                Spacer()
                ForEach(["全部", "文本", "链接", "图片", "文件"], id: \.self) { filter in
                    Button { state.contentFilter = filter } label: {
                        Text(filter).font(.system(size: 11)).padding(.horizontal, 11).padding(.vertical, 4)
                            .background(state.contentFilter == filter ? Color.primary.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 6))
                    }.buttonStyle(.plain).accessibilityAddTraits(state.contentFilter == filter ? .isSelected : [])
                }
            }.padding(.horizontal, 20)
            if state.filteredEntries.isEmpty {
            Spacer()
            VStack(spacing: 9) {
                Image(systemName: state.favoritesOnly ? "star" : "clipboard").font(.system(size: 28, weight: .light)).foregroundStyle(.tertiary)
                Text(state.query.isEmpty ? (state.favoritesOnly ? "把常用的内容留在这里" : "复制一点，留在这里") : "没有找到相关内容")
                    .font(.system(size: 14, weight: .medium))
                Text(state.query.isEmpty ? "文本、链接、图片和文件，随时回到手边。" : "换个关键词，或试试其他分类。")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
            }.accessibilityElement(children: .combine)
            Spacer()
            } else {
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 12) {
                        ForEach(state.filteredEntries) { entry in ClipboardCardView(entry: entry, state: state) }
                    }.padding(.horizontal, 20).padding(.vertical, 10)
                }.scrollIndicators(.automatic)
            }
            Divider()
            HStack(spacing: 14) {
                Button("复制所选内容") {
                    if let entry = state.filteredEntries.first(where: { $0.id == state.selectedID }) { state.copy(entry) }
                }.buttonStyle(.borderless).disabled(!state.filteredEntries.contains(where: { $0.id == state.selectedID }))
                if let message = state.message {
                    Text(message).lineLimit(1).help(message).foregroundStyle(.secondary)
                    Button { state.message = nil } label: { Image(systemName: "xmark.circle") }.buttonStyle(.borderless).accessibilityLabel("关闭提示")
                }
                Spacer()
                Label("仅本机", systemImage: "internaldrive").foregroundStyle(.secondary)
                if state.isPaused { Label("已暂停", systemImage: "pause.circle").foregroundStyle(.secondary) }
                else { Text(state.isReady ? "正在记录" : "正在准备").foregroundStyle(.secondary) }
            }.font(.system(size: 11)).padding(.horizontal, 20).padding(.vertical, 12)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(.primary.opacity(0.1)))
        .frame(minWidth: 680, minHeight: 320)
        .onChange(of: state.query) { _, _ in reconcileSelection() }
        .onChange(of: state.contentFilter) { _, _ in reconcileSelection() }
        .onChange(of: state.favoritesOnly) { _, _ in reconcileSelection() }
    }

    private func reconcileSelection() {
        if !state.filteredEntries.contains(where: { $0.id == state.selectedID }) { state.selectedID = state.filteredEntries.first?.id }
    }
}
