import SwiftUI

private struct RulePreview: Equatable {
    let rule: SmartRule
    let entries: [ClipboardEntry]
}
struct SmartBoardEditor: View {
    @ObservedObject var state: AppState
    @State private var board: Pinboard
    @State private var matcher = HistorySearchIndex()
    @State private var matches = 0
    @State private var matching = true
    @FocusState private var nameFocused: Bool
    init(state: AppState, board: Pinboard) { self.state = state; _board = State(initialValue: board) }
    private var rule: SmartRule { board.rule ?? SmartRule() }
    private var valid: Bool { !board.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && rule.isValid }
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Label(L("智能分类板"), systemImage: "line.3.horizontal.decrease.circle").font(.title2.bold())
            TextField(L("名称"), text: $board.name).textFieldStyle(.roundedBorder).focused($nameFocused)
            Picker(L("匹配内容"), selection: Binding(get: { rule.kind }, set: { board.rule?.kind = $0 })) {
                ForEach(SmartRule.Kind.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            if rule.kind == .domain {
                TextField("example.com", text: Binding(get: { rule.domain }, set: { board.rule?.domain = $0 }))
                    .textFieldStyle(.roundedBorder).environment(\.layoutDirection, .leftToRight).accessibilityLabel(L("网站域名"))
                Toggle(L("包含子域名"), isOn: Binding(get: { rule.includesSubdomains }, set: { board.rule?.includesSubdomains = $0 }))
                if !rule.isValid { Text(L("请输入完整域名，例如 example.com，不包含路径或端口。")) .font(.caption).foregroundStyle(.secondary) }
            }
            HStack(spacing: 12) {
                ForEach(Pinboard.colors, id: \.self) { value in
                    Button { board.color = value } label: {
                        Circle().fill(tint(value)).frame(width: 24, height: 24)
                            .overlay { if board.color == value { Image(systemName: "checkmark").foregroundStyle(.white).font(.caption.bold()) } }
                    }.buttonStyle(.plain).accessibilityLabel(L10n.string(["blue":"蓝色", "red":"红色", "orange":"橙色", "green":"绿色", "purple":"紫色", "pink":"粉色"][value] ?? value))
                }
            }
            if matching { ProgressView().controlSize(.small) }
            else { Text(L("当前匹配：\(matches) 条记录")).foregroundStyle(.secondary) }
            Text(L("自动汇总符合规则的历史，不创建副本、不自动收藏。历史过期或删除后，匹配结果也会更新。"))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let message = state.message { Text(message).font(.caption).foregroundStyle(.secondary) }
            HStack {
                Button(L("取消")) { state.smartBoardEditor = nil }.keyboardShortcut(.cancelAction)
                Spacer()
                Button(L("保存")) { state.savePinboard(board) }.keyboardShortcut(.defaultAction).disabled(!valid || matching)
            }
        }.padding(24).frame(width: 440).background(Color(nsColor: .windowBackgroundColor)).localizedInterface()
            .onAppear { nameFocused = true }
            .task(id: RulePreview(rule: rule, entries: state.entries)) {
                matching = true
                let entries = state.entries, rule = rule
                let result = try? await matcher.filter(entries, order: nil, query: "", favoritesOnly: false, kind: "all", rule: rule)
                let count = result?.count ?? 0
                guard !Task.isCancelled else { return }; matches = count; matching = false
            }
    }
    private func tint(_ value: String) -> Color {
        switch value { case "red": .red; case "orange": .orange; case "green": .green; case "purple": .purple; case "pink": .pink; default: .blue }
    }
}
