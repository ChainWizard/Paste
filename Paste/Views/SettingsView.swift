import SwiftUI

struct SettingsView: View {
    @ObservedObject var state: AppState
    @State var section = "通用"
    private let sections = [("通用", "slider.horizontal.3"), ("存储", "internaldrive"), ("隐私", "lock.shield"), ("外观", "circle.lefthalf.filled")]

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 5) {
                ForEach(sections, id: \.0) { title, icon in
                    Button { section = title } label: {
                        Label(title, systemImage: icon).frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10).background(section == title ? Color.primary.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 7))
                    }.buttonStyle(.plain)
                }
                Spacer()
            }.padding(12).frame(width: 138).background(.quaternary.opacity(0.25))
            Divider()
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
                    LabeledContent("版本", value: "0.1.0")
                } else if section == "存储" {
                    Label("历史仅保存在本机", systemImage: "internaldrive")
                    Text("收藏内容不随普通历史过期。").foregroundStyle(.secondary)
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
                }
                Spacer()
            }.padding(28).frame(maxWidth: .infinity, alignment: .leading)
            }
        }.frame(width: 640, height: 440)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear { state.refreshAccessibility() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in state.refreshAccessibility() }
    }
}
