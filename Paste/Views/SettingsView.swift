import SwiftUI

struct SettingsView: View {
    @ObservedObject var state: AppState
    @State var section = "通用"
    private let sections = [("通用", "slider.horizontal.3"), ("存储", "internaldrive"), ("隐私", "lock.shield"), ("外观", "circle.lefthalf.filled")]

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 5) {
                ForEach(sections, id: \.0) { title, icon in
                    Button { section = title; state.settingsMessage = nil } label: {
                        Label(title, systemImage: icon).frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10).background(section == title ? Color.primary.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 7))
                    }.buttonStyle(.plain)
                }
                Spacer()
            }.padding(12).frame(width: 138).background(.quaternary.opacity(0.25))
            Divider()
            VStack(spacing: 0) {
            ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(section).font(.title3.weight(.semibold))
                if section == "外观" {
                    Text("安静、清晰，跟随你的 Mac。").foregroundStyle(.secondary)
                    Picker("颜色模式", selection: $state.appearance) {
                        Text("跟随系统").tag("system")
                        Text("浅色").tag("light")
                        Text("深色").tag("dark")
                    }
                    Picker("面板位置", selection: $state.panelPlacement) {
                        ForEach(PanelPlacement.allCases, id: \.self) { placement in
                            Text(placement.title).tag(placement)
                        }
                    }.pickerStyle(.segmented)
                    Text("面板横向铺满可用屏幕。底部向上滑入，顶部向下滑入。").font(.footnote).foregroundStyle(.secondary)
                    Text("动态效果跟随系统辅助功能设置。").font(.footnote).foregroundStyle(.secondary)
                } else if section == "通用" {
                    Text("让 Paste 自然融入你的工作习惯。").foregroundStyle(.secondary)
                    Toggle("暂停记录", isOn: $state.isPaused)
                    LabeledContent("唤起快捷键") {
                        ShortcutRecorder(shortcut: state.shortcut, onRecording: state.setShortcutRecording, onChange: state.setShortcut)
                            .frame(width: 150, height: 28)
                    }
                    HStack {
                        Text(state.shortcutRegistered ? "快捷键已启用" : "可从菜单栏打开面板").font(.footnote).foregroundStyle(.secondary)
                        Spacer()
                        Button("恢复默认") { state.setShortcut(.standard) }.controlSize(.small)
                    }
                    if let error = state.shortcutError { Text(error).font(.footnote).foregroundStyle(.orange) }
                    Text("点击组合键后录制，Esc 取消。其他应用的菜单快捷键可能仍有冲突。").font(.footnote).foregroundStyle(.secondary)
                    Divider()
                    LoginItemSettingsView(controller: state.loginItem)
                    LabeledContent("版本", value: "0.1.0")
                } else if section == "存储" {
                    StorageSettingsView(state: state)
                } else {
                    Label("本机剪贴板历史", systemImage: "lock.shield")
                    Text("Paste 不使用账号或跨设备同步。").foregroundStyle(.secondary)
                    Divider()
                    Label(state.accessibilityGranted ? "辅助功能已授权" : "辅助功能尚未授权",
                          systemImage: state.accessibilityGranted ? "checkmark.circle" : "hand.raised")
                    Text("仅直接粘贴需要此权限。未授权时，搜索、预览和复制仍可使用。").font(.footnote).foregroundStyle(.secondary)
                    HStack {
                        if !state.accessibilityGranted { Button("启用辅助功能…") { state.requestAccessibility() } }
                        Button("刷新状态") { state.refreshAccessibility() }
                    }
                    Text("在系统设置 → 隐私与安全性 → 辅助功能中允许 Paste，返回后刷新状态。").font(.footnote).foregroundStyle(.secondary)
                    Divider()
                    HStack {
                        Text("忽略这些应用").font(.headline)
                        Spacer()
                        Button("添加应用…") { state.chooseExcludedApplications() }
                    }
                    if state.excludedApplications.isEmpty {
                        Text("尚未添加。可以选择不希望记录的应用。").font(.footnote).foregroundStyle(.secondary)
                    }
                    ForEach(state.excludedApplications) { app in
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(app.name).font(.system(size: 12, weight: .medium))
                                Text(app.bundleID).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).help(app.bundleID)
                            }
                            Spacer()
                            Button { state.removeExcludedApplication(app) } label: { Image(systemName: "minus.circle") }
                                .buttonStyle(.borderless).accessibilityLabel("移除 \(app.name)")
                        }.padding(.vertical, 4)
                    }
                    Text("仅影响新增记录，已有历史不变。默认忽略 1Password、Bitwarden 和“密码”；跳过可识别的敏感与临时剪贴板内容，但无法识别所有敏感信息。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Spacer()
            }.padding(28).frame(maxWidth: .infinity, alignment: .leading)
            }
            if let message = state.settingsMessage {
                Divider()
                HStack(alignment: .top) {
                    Text(message).font(.footnote).foregroundStyle(.secondary).lineLimit(3).help(message).textSelection(.enabled)
                    Spacer(minLength: 8)
                    Button { state.settingsMessage = nil } label: { Image(systemName: "xmark.circle") }
                        .buttonStyle(.borderless).accessibilityLabel("关闭设置提示")
                }.padding(14)
            }
            }
        }.frame(width: 640, height: 440)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear { state.refreshAccessibility(); state.loginItem.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in state.refreshAccessibility(); state.loginItem.refresh() }
    }
}
