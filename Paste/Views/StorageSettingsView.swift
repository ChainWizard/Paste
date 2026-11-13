import SwiftUI

struct StorageSettingsView: View {
    @ObservedObject var state: AppState
    @State private var draft = StorageSettingsDraft(policy: HistoryPolicy())
    @State private var clearRequest: ClearHistoryRequest?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("\(L10n.count(state.entries.count, .items)) · \(L10n.count(state.favoriteCount, .favorites))")
                Spacer()
                Text(ByteCountFormatter.string(fromByteCount: state.contentBytes, countStyle: .memory)).foregroundStyle(.secondary)
            }.font(.system(size: 12))
            ProgressView(value: min(1, Double(state.contentBytes) / Double(state.policy.maximumBytes)))
                .accessibilityLabel(L("内容容量使用情况"))
            Text(L("内容占用为估算，包含图片和缩略图、文本及文件路径，不包含原文件大小和索引开销。"))
                .font(.footnote).foregroundStyle(.secondary)
            Divider()
            setting(L("保留天数"), value: $draft.retentionDays, unit: L("天"))
            setting(L("条目上限"), value: $draft.maximumItems, unit: L("条"))
            setting(L("容量上限"), value: $draft.maximumMegabytes, unit: "MB")
            Text(L("0 天表示不过期。收藏和分类板中的内容不会自动过期或删除，但占用条目和容量额度。"))
                .font(.footnote).foregroundStyle(.secondary)
            HStack {
                Button(L("恢复默认值")) { draft = StorageSettingsDraft(policy: HistoryPolicy()) }
                Spacer()
                if state.isApplyingPolicy { ProgressView().controlSize(.small) }
                Button(L("保存设置")) {
                    do { state.requestPolicyChange(try draft.validated()) }
                    catch { state.settingsMessage = error.localizedDescription }
                }.disabled(!state.isReady || state.isApplyingPolicy || (try? draft.validated()) == state.policy)
            }
            Divider()
            Label(L("数据仅保存在这台 Mac"), systemImage: "internaldrive")
            Text(state.repository.directory.path).environment(\.layoutDirection, .leftToRight).font(.system(size: 11)).foregroundStyle(.secondary).textSelection(.enabled)
            Button(L("在访达中打开数据文件夹")) { state.showDataDirectory() }
            Divider()
            HStack {
                Button(L("清空普通历史…"), role: .destructive) { clearRequest = ClearHistoryRequest(includeFavorites: false) }
                    .disabled(!state.isReady || state.entries.allSatisfy(\.isProtected))
                Button(L("清空全部历史…"), role: .destructive) { clearRequest = ClearHistoryRequest(includeFavorites: true) }
                    .disabled(!state.isReady || state.entries.isEmpty)
            }
            Text(L("只清理 Paste 的记录与图片副本，不删除用户原文件。")).font(.footnote).foregroundStyle(.secondary)
        }
        .onAppear { draft = StorageSettingsDraft(policy: state.policy) }
        .onChange(of: state.policy) { _, policy in draft = StorageSettingsDraft(policy: policy) }
        .alert(L("保存并清理历史？"), isPresented: Binding(get: { state.policyChangeRequest != nil }, set: { if !$0 { state.policyChangeRequest = nil } }), presenting: state.policyChangeRequest) { request in
            Button(L("取消"), role: .cancel) {}
            Button(L("保存并清理"), role: .destructive) { state.applyPolicy(request.policy) }
        } message: { request in
            Text(L("按新规则预计清理 \(request.removalCount) 条普通记录。收藏、分类板内容和原文件保留，删除不可撤销；之后的新记录也将遵循此规则。"))
        }
        .alert(clearRequest?.title ?? L("清空历史？"), isPresented: Binding(get: { clearRequest != nil }, set: { if !$0 { clearRequest = nil } }), presenting: clearRequest) { request in
            Button(L("取消"), role: .cancel) {}
            Button(L("清空"), role: .destructive) { state.clear(includeFavorites: request.includeFavorites) }
        } message: { request in Text(request.explanation) }
    }

    private func setting(_ title: String, value: Binding<String>, unit: String) -> some View {
        PreferenceRow(title: title) {
            HStack(spacing: 8) {
                TextField(title, text: value).labelsHidden().multilineTextAlignment(.trailing).frame(width: 100).textFieldStyle(.roundedBorder)
                Text(unit).foregroundStyle(.secondary).frame(minWidth: 26, alignment: .leading)
            }
        }
    }
}

struct LoginItemSettingsView: View {
    @ObservedObject var controller: LoginItemController
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            PreferenceRow(title: L("登录时打开")) {
                Toggle(L("登录时打开"), isOn: Binding(get: { controller.status.isRequested }, set: { controller.setEnabled($0) }))
                    .toggleStyle(.switch).controlSize(.mini).disabled(controller.isChanging)
            }
            if controller.status == .requiresApproval || controller.status == .unavailable || controller.isChanging {
            HStack {
                Text(controller.status.description).font(.footnote).foregroundStyle(.secondary)
                if controller.isChanging { ProgressView().controlSize(.mini) }
                Spacer()
                if controller.status == .requiresApproval || controller.status == .unavailable {
                    Button(L("系统设置")) { controller.openSettings() }.controlSize(.small)
                }
            }
            }
            if let error = controller.errorMessage { Text(error).font(.footnote).foregroundStyle(.orange) }
        }.onAppear { controller.refresh() }
    }
}
