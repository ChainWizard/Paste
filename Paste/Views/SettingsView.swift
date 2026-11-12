import SwiftUI

struct SettingsView: View {
    @ObservedObject var state: AppState
    @State var section = "通用"
    private let sections = [("通用", "gearshape"), ("外观", "rectangle.bottomthird.inset.filled"), ("隐私", "hand.raised"), ("键盘快捷键", "keyboard"), ("存储", "internaldrive")]

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) { BrandIcon(size: 32); Text("Paste").font(.system(size: 17, weight: .semibold)) }
                    .padding(.horizontal, 10).padding(.top, 20).padding(.bottom, 22)
                ForEach(sections, id: \.0) { title, icon in
                    Button { section = title; state.settingsMessage = nil } label: {
                        Label(title, systemImage: icon).font(.system(size: 13, weight: section == title ? .semibold : .regular))
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).padding(.vertical, 11)
                            .foregroundStyle(section == title ? .white : .primary)
                            .background(section == title ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 10))
                    }.buttonStyle(.plain).accessibilityAddTraits(section == title ? .isSelected : [])
                }
                Spacer()
                Label("仅保存在这台 Mac", systemImage: "lock.shield").font(.system(size: 11)).foregroundStyle(.secondary).padding(12)
            }.padding(12).frame(width: 184).frame(maxHeight: .infinity)
                .background(Color.primary.opacity(0.025), in: RoundedRectangle(cornerRadius: 20)).padding(10)
            VStack(alignment: .leading, spacing: 0) {
                Text(section).font(.system(size: 22, weight: .bold)).padding(.horizontal, 28).padding(.top, 30).padding(.bottom, 24)
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        switch section {
                        case "外观": appearance
                        case "隐私": privacy
                        case "键盘快捷键": keyboard
                        case "存储": PreferenceGroup { StorageSettingsView(state: state) }
                        default: general
                        }
                    }.padding(.horizontal, 28).padding(.bottom, 28).frame(maxWidth: .infinity, alignment: .leading)
                }
                if let message = state.settingsMessage {
                    HStack(alignment: .top) {
                        Text(message).font(.footnote).foregroundStyle(.secondary).lineLimit(3).help(message).textSelection(.enabled)
                        Spacer(minLength: 8)
                        Button { state.settingsMessage = nil } label: { Image(systemName: "xmark.circle") }
                            .buttonStyle(.borderless).accessibilityLabel("关闭设置提示")
                    }.padding(18)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }.frame(width: 780, height: 600)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear { state.refreshAccessibility(); state.loginItem.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in state.refreshAccessibility(); state.loginItem.refresh() }
    }

    private var general: some View {
        VStack(alignment: .leading, spacing: 22) {
            PreferenceGroup {
                LoginItemSettingsView(controller: state.loginItem).toggleStyle(.switch)
                Divider()
                PreferenceRow(title: "暂停记录") { Toggle("暂停记录", isOn: $state.isPaused).toggleStyle(.switch) }
                Text("暂停期间仍可搜索和使用已有内容。").font(.footnote).foregroundStyle(.secondary)
            }
            Text("粘贴内容").font(.headline)
            PreferenceGroup {
                Picker("使用所选内容", selection: $state.copyOnly) {
                    Text("到当前活动应用").tag(false)
                    Text("到剪贴板").tag(true)
                }.pickerStyle(.radioGroup)
                Text(state.copyOnly ? "回车或 ⌘1–9 复制所选内容并收起面板，再由你手动粘贴。" : "回车或 ⌘1–9 将所选内容粘贴到唤起面板前的应用。")
                    .font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if !state.copyOnly && !state.accessibilityGranted {
                    Button("允许直接粘贴…") { state.requestAccessibility() }.buttonStyle(.bordered)
                    Text("未授权时仍可使用 ⌘C 复制并收起。").font(.footnote).foregroundStyle(.secondary)
                }
                Divider()
                Text("文本以纯文本输出，保留文字与换行。").font(.footnote).foregroundStyle(.secondary)
            }
            HStack { Text("Paste 0.1.0"); Spacer(); Text("本地剪贴板管理") }.font(.footnote).foregroundStyle(.tertiary)
        }
    }
    private var appearance: some View {
        VStack(alignment: .leading, spacing: 22) {
            PreferenceGroup {
                PreferenceRow(title: "颜色模式") {
                    Picker("颜色模式", selection: $state.appearance) {
                        Text("跟随系统").tag("system"); Text("浅色").tag("light"); Text("深色").tag("dark")
                    }
                }
                Divider()
                Text("面板位置").font(.system(size: 13, weight: .medium))
                Picker("面板位置", selection: $state.panelPlacement) {
                    ForEach(PanelPlacement.allCases, id: \.self) { Text($0.title).tag($0) }
                }.pickerStyle(.segmented).labelsHidden()
                PanelPlacementIllustration(placement: state.panelPlacement)
                Text("横向铺满屏幕，底部贴边覆盖 Dock，顶部避开菜单栏。").font(.footnote).foregroundStyle(.secondary)
            }
            Text("透明度与动态效果跟随 macOS 辅助功能设置。").font(.footnote).foregroundStyle(.secondary)
        }
    }
    private var keyboard: some View {
        VStack(alignment: .leading, spacing: 22) {
            PreferenceGroup {
                PreferenceRow(title: "唤起面板") {
                    ShortcutRecorder(shortcut: state.shortcut, onRecording: state.setShortcutRecording, onChange: state.setShortcut).frame(width: 150, height: 30)
                }
                if let error = state.shortcutError { Text(error).font(.footnote).foregroundStyle(.orange) }
                Text("点击录制组合键，Esc 取消。其他应用的菜单快捷键可能仍有冲突。").font(.footnote).foregroundStyle(.secondary)
            }
            Text("面板操作").font(.headline)
            PreferenceGroup {
                shortcutRow("选择卡片", "←  →")
                Divider(); shortcutRow("复制并收起", "⌘ C")
                Divider(); shortcutRow("删除所选记录", "⌘ ⌫")
                Divider(); shortcutRow("粘贴 / 未授权时复制", "↩")
                Divider(); shortcutRow("快速使用前九项", "⌘ 1…9")
                Divider(); shortcutRow("切换分类板", "⌘ ← / →")
                Divider(); shortcutRow("新文本 / 新分类板", "⌘ N / ⇧⌘ N")
                Divider(); shortcutRow("预览", "Space")
                Divider(); shortcutRow("搜索 / 关闭", "⌘ F  /  Esc")
            }
            Text("搜索时，方向键、⌘C 和 ⌘⌫ 返回卡片并执行操作；⌘A / ⌘V 继续编辑搜索文字，输入法组词不受影响。")
                .font(.footnote).foregroundStyle(.secondary)
            HStack { Spacer(); Button("恢复默认唤起快捷键") { state.setShortcut(.standard) } }
        }
    }
    private func shortcutRow(_ title: String, _ keys: String) -> some View {
        HStack { Text(title); Spacer(); Text(keys).font(.system(size: 13, weight: .medium, design: .monospaced)).foregroundStyle(.secondary) }
    }
    private var privacy: some View {
        VStack(alignment: .leading, spacing: 22) {
            PreferenceGroup {
                Label("你的内容，留在你的 Mac", systemImage: "lock.shield").font(.headline)
                Text("无需账号，不进行跨设备同步。图片保存本地副本，文件只保留引用。").font(.system(size: 12)).foregroundStyle(.secondary)
            }
            PreferenceGroup {
                Label(state.accessibilityGranted ? "辅助功能已授权" : "辅助功能尚未授权", systemImage: state.accessibilityGranted ? "checkmark.circle" : "hand.raised")
                Text("仅直接粘贴需要此权限。未授权时，搜索、预览和复制仍可使用。").font(.footnote).foregroundStyle(.secondary)
                HStack {
                    if !state.accessibilityGranted { Button("打开系统设置…") { state.requestAccessibility() } }
                    Button("刷新状态") { state.refreshAccessibility() }
                }
            }
            HStack { Text("忽略这些应用").font(.headline); Spacer(); Button("添加应用…") { state.chooseExcludedApplications() } }
            PreferenceGroup {
                if state.excludedApplications.isEmpty { Text("尚未添加应用").foregroundStyle(.secondary) }
                ForEach(state.excludedApplications) { app in
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(app.name).font(.system(size: 12, weight: .medium))
                            Text(app.bundleID).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).help(app.bundleID)
                        }
                        Spacer()
                        Button { state.removeExcludedApplication(app) } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless).accessibilityLabel("移除 \(app.name)")
                    }
                }
                Text("仅影响新增记录，已有历史不变。默认忽略常见密码管理器，跳过可识别的敏感与临时内容，但无法识别所有敏感信息。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }
}

struct PanelPlacementIllustration: View {
    let placement: PanelPlacement
    var body: some View {
        ZStack(alignment: placement == .bottom ? .bottom : .top) {
            RoundedRectangle(cornerRadius: 12).fill(LinearGradient(colors: [Color.blue.opacity(0.16), Color.purple.opacity(0.12)], startPoint: .topLeading, endPoint: .bottomTrailing))
            HStack(spacing: 6) {
                ForEach(0..<5) { index in
                    RoundedRectangle(cornerRadius: 4).fill(.white.opacity(0.85)).frame(height: 36)
                        .overlay(alignment: .top) { UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4).fill([Color.blue, .green, .pink, .purple, .orange][index].opacity(0.7)).frame(height: 10) }
                }
            }.padding(8).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8)).padding(8)
        }.frame(height: 120).accessibilityHidden(true)
    }
}
