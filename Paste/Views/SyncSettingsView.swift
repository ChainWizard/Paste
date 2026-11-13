import SwiftUI

struct SyncSettingsView: View {
    @ObservedObject var state: AppState
    @ObservedObject private var sync: SyncCoordinator
    var compact = false
    @State private var merge = false
    @State private var changeAccount = false
    @State private var clear = false
    @State private var versions = false
    init(state: AppState, compact: Bool = false) { self.state = state; self.sync = state.cloudSync; self.compact = compact }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            PreferenceRow(title: L("iCloud 同步")) {
                Toggle(L("iCloud 同步"), isOn: Binding(get: { sync.enabled }, set: { sync.setEnabled($0) })).toggleStyle(.switch).controlSize(.mini)
            }
            Text(sync.title).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("icloud-status")
            Text(L("默认同步新保存的文本、链接、富文本、图片和分类信息，同一 Apple 账户的设备可见。旧历史需手动合并，文件路径留在本机。"))
                .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if !compact {
                if let date = sync.lastSuccess { Text(L("上次完成：\(L10n.date(date))")).font(.footnote).foregroundStyle(.secondary) }
                if sync.pendingCount > 0 { Text(L("待同步变更：\(sync.pendingCount)")).font(.footnote).foregroundStyle(.secondary) }
                HStack {
                    Button(L("立即同步")) { sync.retry() }.disabled(!sync.canOperate)
                    Button(L("合并已有历史…")) { merge = true }.disabled(!sync.canEnroll)
                }
                if sync.status == .problem(.accountChanged) {
                    Button(L("使用当前 iCloud 账户…")) { changeAccount = true }
                }
                Divider()
                TextField(L("此设备的名称"), text: $sync.deviceName).textFieldStyle(.roundedBorder).onSubmit { sync.saveDeviceName() }
                HStack {
                    Button(L("保存设备名称")) { sync.saveDeviceName() }
                    Button(L("文本版本与冲突…")) { versions = true }.disabled(sync.versions.isEmpty)
                }
                Text(L("关闭同步会保留本机和云端内容。关闭期间的新记录保持本地；已参与同步的记录在重新开启后继续合并修改。"))
                    .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Text(L("删除已同步记录会影响其他设备。保留期和容量仅清理本机，未上传内容会保留；云端历史需手动删除或清空。"))
                    .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Button(L("清空 iCloud 同步数据…"), role: .destructive) { clear = true }.disabled(!sync.canOperate || !sync.hasBoundAccount)
            }
        }
        .alert(L("合并已有历史？"), isPresented: $merge) {
            Button(L("取消"), role: .cancel) {}
            Button(L("合并")) { sync.mergeExisting() }
        } message: {
            let candidates = state.entries.filter { $0.kind != .files && !sync.syncedIDs.contains($0.id) }
            Text(L("将上传 \(candidates.count) 条本地记录，内容约 \(ByteCountFormatter.string(fromByteCount: candidates.reduce(Int64(0)) { $0 + Int64($1.byteCount) }, countStyle: .file))。同一 Apple 账户的设备可以访问这些内容；文件路径不上传。"))
        }
        .alert(L("切换同步账户？"), isPresented: $changeAccount) {
            Button(L("取消"), role: .cancel) {}
            Button(L("使用当前账户")) { sync.useCurrentAccount() }
        } message: { Text(L("旧账户内容保留在本机，待同步任务存入隔离备份，不会上传到新账户。之后新保存的内容参与新账户同步。")) }
        .alert(L("清空 iCloud 同步数据？"), isPresented: $clear) {
            Button(L("取消"), role: .cancel) {}
            Button(L("清空"), role: .destructive) { sync.clearCloud() }
        } message: { Text(L("将删除此 Apple 账户的云端历史、版本和分类信息，并在设备重新连接时移除对应同步记录。仅本地记录保留。此操作无法撤销。")) }
        .sheet(isPresented: $versions) { SyncVersionsView(sync: sync) }
    }
}

struct SyncVersionsView: View {
    @ObservedObject var sync: SyncCoordinator
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(L("文本版本与冲突")).font(.headline)
            Text(L("并发文本修改保留可恢复的版本。恢复会新建一条记录，原版本仍然保留。"))
                .font(.footnote).foregroundStyle(.secondary)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    ForEach(sync.versions) { version in
                        if let entry = version.entry {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack { Text(version.deviceName).font(.caption); Spacer(); Text(L10n.date(entry.capturedAt)).font(.caption) }
                                DisclosureGroup {
                                    Text(entry.text).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                                } label: { Text(entry.text).lineLimit(2) }
                                Button(L("恢复为新记录")) { sync.restoreVersion(version.id) }.disabled(!sync.canRestore)
                            }
                            Divider()
                        }
                    }
                }
            }
            HStack { Spacer(); Button(L("完成")) { dismiss() }.keyboardShortcut(.cancelAction) }
        }.padding(20).frame(width: 560, height: 440).localizedInterface()
    }
}
