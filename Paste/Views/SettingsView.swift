import SwiftUI

struct SettingsView: View {
    static let size = NSSize(width: 648, height: 600)
    @ObservedObject var state: AppState
    var section: String? = nil
    @State private var retentionIndex = 2.0
    @State private var clearRequest: ClearHistoryRequest?
    @State private var resetShortcuts = false
    @State private var selectedExcludedID: String?
    private let sections = [("general", "gearshape"), ("privacy", "hand.raised"), ("shortcuts", "keyboard")]
    private let retentionDays = [1, 7, 30, 365, 0]

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Spacer().frame(height: 32)
                ForEach(sections, id: \.0) { title, icon in
                    Button { state.settingsSection = title; state.settingsMessage = nil } label: {
                        HStack(spacing: 10) {
                            Image(systemName: icon).font(.system(size: 16)).frame(width: 20)
                            Text(L10n.string(title)).font(.system(size: 13, weight: state.settingsSection == title ? .semibold : .regular))
                            Spacer(minLength: 0)
                        }.padding(.horizontal, 12).padding(.vertical, 8)
                            .foregroundStyle(state.settingsSection == title ? .white : .primary)
                            .background(state.settingsSection == title ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 10))
                    }.buttonStyle(.plain).accessibilityAddTraits(state.settingsSection == title ? .isSelected : [])
                }
                Spacer()
                Button { state.onShowGuide?() } label: { Label(L("帮助中心"), systemImage: "questionmark.circle") }
                    .buttonStyle(.plain).foregroundStyle(.secondary).padding(12)
            }.padding(10).frame(width: 200).frame(maxHeight: .infinity)
                .background(Color.primary.opacity(0.025), in: RoundedRectangle(cornerRadius: 22)).padding(8)
            VStack(alignment: .leading, spacing: 0) {
                Text(L10n.string(state.settingsSection)).font(.system(size: 14, weight: .semibold))
                    .padding(.horizontal, 22).padding(.top, 18).padding(.bottom, 18)
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        switch state.settingsSection {
                        case "privacy": privacy
                        case "shortcuts": keyboard
                        default: general
                        }
                    }.padding(.horizontal, 12).padding(.bottom, 24).frame(maxWidth: .infinity, alignment: .leading)
                }.scrollIndicators(.hidden)
                if let message = state.settingsMessage {
                    HStack(alignment: .top) {
                        Text(message).font(.footnote).foregroundStyle(.secondary).textSelection(.enabled)
                        Spacer(minLength: 8)
                        Button { state.settingsMessage = nil } label: { Image(systemName: "xmark.circle") }.buttonStyle(.borderless)
                    }.padding(16)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }.frame(width: Self.size.width, height: Self.size.height)
        .localizedInterface()
        .background(Color(nsColor: .textBackgroundColor)).font(.system(size: 13))
        .onAppear {
            if let section { state.settingsSection = section }
            syncRetention(); state.refreshAccessibility(); state.loginItem.refresh()
        }
        .onChange(of: state.policy) { _, _ in syncRetention() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in state.refreshAccessibility(); state.loginItem.refresh() }
        .alert(L("保存并清理历史？"), isPresented: Binding(get: { state.policyChangeRequest != nil }, set: { if !$0 { state.policyChangeRequest = nil; syncRetention() } }), presenting: state.policyChangeRequest) { request in
            Button(L("取消"), role: .cancel) { syncRetention() }
            Button(L("保存并清理"), role: .destructive) { state.applyPolicy(request.policy) }
        } message: { request in Text(L("将清理 \(request.removalCount) 条普通历史。收藏、分类板中的内容和原文件保留。")) }
        .alert(clearRequest?.title ?? L("删除历史？"), isPresented: Binding(get: { clearRequest != nil }, set: { if !$0 { clearRequest = nil } }), presenting: clearRequest) { request in
            Button(L("取消"), role: .cancel) {}
            Button(L("删除"), role: .destructive) { state.clear(includeFavorites: request.includeFavorites) }
        } message: { request in Text(request.explanation) }
        .alert(L("重置键盘快捷键？"), isPresented: $resetShortcuts) {
            Button(L("取消"), role: .cancel) {}
            Button(L("重置")) { state.resetPanelShortcuts() }
        } message: { Text(L("唤起快捷键、分类板切换、快速复制和纯文本修饰键将恢复默认。")) }
    }

    private var general: some View {
        VStack(alignment: .leading, spacing: 20) {
            SettingsGroup {
                LoginItemSettingsView(controller: state.loginItem)
                Divider()
                PreferenceRow(title: L("音效")) { Toggle(L("音效"), isOn: $state.soundEffects).toggleStyle(.switch).controlSize(.mini) }
            }
            SettingsGroup { SyncSettingsView(state: state) }
            Text(L("粘贴项目")).font(.system(size: 13, weight: .semibold)).padding(.leading, 10).padding(.top, 8)
            SettingsGroup {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 16) {
                        pasteOption(title: L("到当前活动应用"), detail: L("将选定的项目直接粘贴到你当前正在使用的应用程序中。"), copyOnly: false)
                        if !state.copyOnly && !state.accessibilityGranted {
                            Button { state.requestAccessibility() } label: { Label(L("允许访问辅助功能"), systemImage: "exclamationmark.circle.fill") }
                                .buttonStyle(.bordered).tint(.orange).padding(.leading, 22)
                        }
                        pasteOption(title: L("到剪贴板"), detail: L("将选定的项目复制到系统剪贴板，以便稍后手动粘贴。"), copyOnly: true)
                    }
                    PasteDestinationIllustration(copyOnly: state.copyOnly).frame(width: 96, height: 64)
                }
                Divider()
                Toggle(L("显示命令标签页"), isOn: $state.showCommands)
                Divider()
                Toggle(L("始终以纯文本粘贴"), isOn: $state.alwaysPlainText)
            }
            Text(L("保留历史")).font(.system(size: 13, weight: .semibold)).padding(.leading, 10).padding(.top, 8)
            SettingsGroup {
                Slider(value: $retentionIndex, in: 0...4, step: 1, onEditingChanged: { editing in
                    if !editing {
                        var candidate = state.policy
                        candidate.retentionDays = retentionDays[Int(retentionIndex)]
                        state.requestPolicyChange(candidate)
                    }
                }).disabled(!state.isReady || state.isApplyingPolicy).accessibilityLabel(L("历史保留时间"))
                HStack { ForEach(Array([L("天"), L("周"), L("个月"), L("年"), L("永久")].enumerated()), id: \.offset) { index, label in Text(label); if index < 4 { Spacer() } } }
                    .font(.system(size: 12))
                if !retentionDays.contains(state.policy.retentionDays) { Text(L("当前自定义：\(L10n.count(state.policy.retentionDays, .days))")).font(.footnote).foregroundStyle(.secondary) }
                Text(L("命令独立保留：\(state.policy.commandRetentionDays == 0 ? L("永久") : L10n.count(state.policy.commandRetentionDays, .days))（可在高级存储设置中调整）"))
                    .font(.footnote).foregroundStyle(.secondary)
                Divider()
                HStack {
                    Spacer()
                    Menu(L("删除历史…")) {
                        Button(L("删除普通历史…")) { clearRequest = ClearHistoryRequest(includeFavorites: false) }
                        Button(L("删除全部历史…")) { clearRequest = ClearHistoryRequest(includeFavorites: true) }
                    }.fixedSize().disabled(!state.isReady)
                }
            }
            DisclosureGroup(L("面板外观")) { appearance.padding(.top, 12) }
            DisclosureGroup(L("高级存储设置")) { StorageSettingsView(state: state).padding(.top, 12) }

        }
    }

    private func pasteOption(title: String, detail: String, copyOnly: Bool) -> some View {
        Button { state.copyOnly = copyOnly } label: {
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: state.copyOnly == copyOnly ? "largecircle.fill.circle" : "circle")
                    .font(.system(size: 16)).foregroundStyle(state.copyOnly == copyOnly ? Color.accentColor : .secondary)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.system(size: 13, weight: .medium))
                    Text(detail).font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(state.copyOnly == copyOnly ? .isSelected : [])
    }
    private func syncRetention() { retentionIndex = Double(retentionDays.firstIndex(of: state.policy.retentionDays) ?? 2) }
    private var appearance: some View {
        SettingsGroup {
            PreferenceRow(title: L("颜色模式")) {
                Picker(L("颜色模式"), selection: $state.appearance) { Text(L("跟随系统")).tag("system"); Text(L("浅色")).tag("light"); Text(L("深色")).tag("dark") }
            }
            Divider()
            Picker(L("面板位置"), selection: $state.panelPlacement) { ForEach(PanelPlacement.allCases, id: \.self) { Text($0.title).tag($0) } }.pickerStyle(.segmented)
            PanelPlacementIllustration(placement: state.panelPlacement)
            Text(L("从所在边缘滑入，点击面板外收起。")).font(.footnote).foregroundStyle(.secondary)
        }
    }
    private var keyboard: some View {
        VStack(alignment: .leading, spacing: 20) {
            SettingsGroup {
                PreferenceRow(title: L("启动 Paste")) {
                    ShortcutRecorder(shortcut: state.shortcut, onRecording: state.setShortcutRecording, onChange: state.setShortcut, enabled: state.shortcutEnabled, onClear: state.clearShortcut).frame(width: 120, height: 24)
                }
                if let error = state.shortcutError { Text(error).font(.footnote).foregroundStyle(.orange) }
            }
            SettingsGroup {
                panelShortcutRow(L("显示下一个 Pinboard"), action: .nextBoard)
                Divider()
                panelShortcutRow(L("显示上一个 Pinboard"), action: .previousBoard)
            }
            SettingsGroup {
                panelShortcutRow(L("收藏 / 移出收藏"), action: .favorite)
                Divider()
                panelShortcutRow(L("搜索"), action: .search)
                Divider()
                panelShortcutRow(L("复制并收起"), action: .copy)
                Divider()
                panelShortcutRow(L("删除所选记录"), action: .delete)
                Divider()
                panelShortcutRow(L("新文本项"), action: .newText)
                Divider()
                panelShortcutRow(L("新建分类板"), action: .newBoard)
            }
            SettingsGroup {
                PreferenceRow(title: L("快速复制")) {
                    HStack {
                        Picker(L("快速复制修饰键"), selection: $state.quickPasteModifier) { ForEach([PasteModifier.command, .option, .control].filter { $0 != state.plainTextModifier }, id: \.self) { Text($0.title).tag($0) } }
                        Text("+ 1…9")
                    }
                }
                Divider()
                PreferenceRow(title: L("纯文本模式")) {
                    Picker(L("纯文本模式修饰键"), selection: $state.plainTextModifier) { ForEach([PasteModifier.shift, .option, .control].filter { $0 != state.quickPasteModifier }, id: \.self) { Text($0.title).tag($0) } }
                }
            }
            HStack { Spacer(); Button(L("将快捷方式重置为默认…")) { resetShortcuts = true } }
            DisclosureGroup(L("更多面板操作")) {
                VStack(spacing: 12) {
                    shortcutRow(L("选择 / 预览"), "← → / Space")
                    shortcutRow(L("粘贴 / 关闭"), "Return / Esc")
                }.padding(.top, 12)
            }
        }
    }
    private func panelShortcutRow(_ title: String, action: PanelShortcutAction) -> some View {
        PreferenceRow(title: title) {
            ShortcutRecorder(shortcut: state.panelShortcut(for: action),
                             onRecording: state.setShortcutRecording,
                             onChange: { state.setPanelShortcut($0, for: action) },
                             enabled: state.isPanelShortcutEnabled(action),
                             onClear: { state.clearPanelShortcut(action) })
                .frame(width: 120, height: 24)
        }
    }
    private func shortcutRow(_ title: String, _ keys: String) -> some View {
        HStack { Text(title); Spacer(); Text(keys).font(.system(size: 12, design: .monospaced)).foregroundStyle(.secondary) }.font(.system(size: 12))
    }
    private var privacy: some View {
        VStack(alignment: .leading, spacing: 18) {
            SettingsGroup {
                privacyToggle(L("生成链接预览"), detail: L("可能影响一次性和带访问统计的链接。"), value: $state.linkPreviewsEnabled)
            }
            SettingsGroup {
                privacyToggle(L("忽略机密内容"), detail: L("在检测到时不保存密码和敏感数据。"), value: $state.ignoreConfidential)
                Divider()
                privacyToggle(L("忽略瞬时内容"), detail: L("不保存其他应用程序生成的临时数据。"), value: $state.ignoreTransient)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(L("忽略应用程序")).font(.system(size: 13, weight: .semibold))
                Text(L("不保存从以下应用程序复制的内容。")).foregroundStyle(.secondary)
            }.padding(.leading, 10).padding(.top, 12)
            VStack(spacing: 0) {
                excludedRow(L("密码"), bundleID: "com.apple.Passwords", removable: false)
                Divider().padding(.leading, 46)
                excludedRow(L("钥匙串访问"), bundleID: "com.apple.keychainaccess", removable: false)
                ForEach(state.excludedApplications) { app in
                    Divider().padding(.leading, 46)
                    excludedRow(app.name, bundleID: app.bundleID, removable: true)
                }
                Divider()
                HStack(spacing: 0) {
                    Button { state.chooseExcludedApplications() } label: { Image(systemName: "plus").frame(width: 26, height: 24) }.help(L("添加忽略的应用"))
                    Divider().frame(height: 16)
                    Button {
                        if let app = state.excludedApplications.first(where: { $0.bundleID == selectedExcludedID }) {
                            state.removeExcludedApplication(app); selectedExcludedID = nil
                        }
                    } label: { Image(systemName: "minus").frame(width: 26, height: 24) }
                    .disabled(!state.excludedApplications.contains { $0.bundleID == selectedExcludedID }).help(L("移除忽略的应用"))
                    Spacer()
                }.buttonStyle(.plain).foregroundStyle(.secondary).background(Color.primary.opacity(0.035))
            }.background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 12)).clipShape(RoundedRectangle(cornerRadius: 12))
            Text(L("排除的内容不会进入历史或同步。链接预览默认关闭，开启后才访问网址；密码管理器始终排除。"))
                .font(.system(size: 11)).foregroundStyle(.secondary).padding(.horizontal, 10)
        }
    }
    private func privacyToggle(_ title: String, detail: String, value: Binding<Bool>) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 3) { Text(title); Text(detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            Spacer(minLength: 8)
            Toggle(title, isOn: value).toggleStyle(.switch).labelsHidden().controlSize(.mini)
        }
    }
    private func excludedRow(_ name: String, bundleID: String, removable: Bool) -> some View {
        Button { selectedExcludedID = removable ? bundleID : nil } label: {
            HStack(spacing: 10) {
                if let icon = SourceIconCache.shared.icon(for: CaptureSource(name: name, bundleID: bundleID)) {
                    Image(nsImage: icon).resizable().frame(width: 28, height: 28)
                } else { Image(systemName: "app.fill").font(.system(size: 24)).frame(width: 28) }
                Text(name); Spacer()
            }.padding(.horizontal, 10).frame(height: 40).contentShape(Rectangle())
                .background(selectedExcludedID == bundleID ? Color.accentColor.opacity(0.14) : .clear)
        }.buttonStyle(.plain)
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

private struct SettingsGroup<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .padding(10).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 12))
    }
}
