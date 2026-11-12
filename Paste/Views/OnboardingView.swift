import SwiftUI

@MainActor
final class OnboardingFlow: ObservableObject {
    static let completedKey = "hasCompletedOnboardingV1"
    enum Step: Int, CaseIterable { case welcome, setup, permission, ready }
    @Published var step: Step = .welcome
    @Published var retentionDays = 30
    @Published private(set) var saving = false
    let state: AppState
    let finish: () -> Void
    init(state: AppState, finish: @escaping () -> Void) {
        self.state = state; self.finish = finish
        retentionDays = state.policy.retentionDays
    }
    func advance() {
        switch step {
        case .welcome: step = .setup
        case .setup:
            guard state.isReady, !saving, !state.loginItem.isChanging else { return }
            var policy = state.policy; policy.retentionDays = retentionDays
            if policy == state.policy { step = .permission; return }
            state.requestPolicyChange(policy)
            if state.policyChangeRequest == nil, state.isApplyingPolicy { waitForSave(policy) }
        case .permission: step = .ready
        case .ready: finish()
        }
    }
    func confirmPolicy(_ policy: HistoryPolicy) { state.applyPolicy(policy); waitForSave(policy) }
    private func waitForSave(_ policy: HistoryPolicy) {
        saving = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            await state.waitForPendingOperations()
            saving = false
            if state.policy == policy { step = .permission }
        }
    }
}

struct OnboardingView: View {
    @ObservedObject var state: AppState
    @ObservedObject var flow: OnboardingFlow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var title: String {
        switch flow.step {
        case .welcome: "复制过的，随时找回"
        case .setup: "按你的习惯开始"
        case .permission: "粘贴回正在使用的应用"
        case .ready: "准备好了"
        }
    }
    private var subtitle: String {
        switch flow.step {
        case .welcome: "文字、链接、图片和文件，\n在这台 Mac 上井然有序。"
        case .setup: "几个简单设置，让 Paste 更顺手。"
        case .permission: "允许辅助功能后，选中内容即可直接粘贴。\n你也可以稍后设置，继续使用复制功能。"
        case .ready: "复制一段文字，按下快捷键，\n让刚才的内容回到手边。"
        }
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                if flow.step != .welcome {
                    Button { flow.step = OnboardingFlow.Step(rawValue: flow.step.rawValue - 1) ?? .welcome } label: {
                        Label("返回", systemImage: "chevron.left").font(.system(size: 12))
                    }.buttonStyle(.plain).disabled(flow.saving)
                }
                Spacer()
                HStack(spacing: 6) {
                    ForEach(OnboardingFlow.Step.allCases, id: \.rawValue) { step in
                        Capsule().fill(step == flow.step ? Color.accentColor : Color.primary.opacity(0.12))
                            .frame(width: step == flow.step ? 20 : 6, height: 6)
                    }
                }.accessibilityLabel("第 \(flow.step.rawValue + 1) 步，共 4 步")
            }.frame(height: 32).padding(.horizontal, 28).padding(.top, 16)
            Spacer(minLength: 12)
            VStack(spacing: flow.step == .welcome ? 26 : 18) {
                BrandIcon(size: flow.step == .welcome ? 150 : 76)
                VStack(spacing: 12) {
                    Text(title).font(.system(size: 28, weight: .bold))
                    Text(subtitle).font(.system(size: 14)).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
                }
                content
                actions.padding(.top, 10)
            }.frame(maxWidth: 460).id(flow.step)
                .transition(.opacity.combined(with: .offset(y: 8)))
            Spacer(minLength: 16)
            Label("无需账号 · 仅保存在这台 Mac", systemImage: "lock.shield")
                .font(.system(size: 11)).foregroundStyle(.tertiary).padding(.bottom, 24)
        }.frame(width: 640, height: 660)
            .background(Color(nsColor: .windowBackgroundColor))
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: flow.step)
            .onAppear { state.refreshAccessibility(); state.loginItem.refresh(); flow.retentionDays = state.policy.retentionDays }
            .onChange(of: state.isReady) { _, ready in if ready { flow.retentionDays = state.policy.retentionDays } }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                state.refreshAccessibility(); state.loginItem.refresh()
            }
            .alert("保存并清理历史？", isPresented: Binding(get: { state.policyChangeRequest != nil }, set: { if !$0 { state.policyChangeRequest = nil } }), presenting: state.policyChangeRequest) { request in
                Button("取消", role: .cancel) {}
                Button("保存并清理", role: .destructive) { flow.confirmPolicy(request.policy) }
            } message: { request in
                Text("按新规则预计清理 \(request.removalCount) 条普通记录，删除不可撤销。收藏与原文件保留。")
            }
    }
    @ViewBuilder private var content: some View {
        switch flow.step {
        case .welcome: EmptyView()
        case .setup:
            PreferenceGroup {
                LoginItemSettingsView(controller: state.loginItem).toggleStyle(.switch)
                Divider()
                PreferenceRow(title: "唤起快捷键") {
                    ShortcutRecorder(shortcut: state.shortcut, onRecording: state.setShortcutRecording, onChange: state.setShortcut).frame(width: 140, height: 28)
                }
                if let error = state.shortcutError { Text(error).font(.system(size: 11)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
                Divider()
                PreferenceRow(title: "保留历史") {
                Picker("保留历史", selection: $flow.retentionDays) {
                    Text("一天").tag(1); Text("一周").tag(7); Text("一个月").tag(30); Text("一年").tag(365); Text("不过期").tag(0)
                    if ![0, 1, 7, 30, 365].contains(flow.retentionDays) { Text("\(flow.retentionDays) 天").tag(flow.retentionDays) }
                }
                }
                Divider()
                PreferenceRow(title: "面板位置") {
                Picker("面板位置", selection: $state.panelPlacement) {
                    ForEach(PanelPlacement.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                }
            }.font(.system(size: 13))
            if !state.isReady {
                Text(state.message ?? "正在读取本地历史…").font(.footnote).foregroundStyle(.secondary)
            } else if let message = state.settingsMessage {
                Text(message).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
            }
        case .permission:
            VStack(alignment: .leading, spacing: 16) {
                Label("系统设置", systemImage: "gearshape").font(.system(size: 14, weight: .semibold))
                HStack(spacing: 6) {
                    Text("隐私与安全性"); Image(systemName: "chevron.right"); Text("辅助功能")
                }.font(.system(size: 12)).foregroundStyle(.secondary)
                HStack {
                    BrandIcon(size: 42)
                    Text("Paste").font(.system(size: 15, weight: .medium))
                    Spacer()
                    Image(systemName: state.accessibilityGranted ? "checkmark.circle.fill" : "hand.raised.circle")
                        .font(.system(size: 26)).foregroundStyle(state.accessibilityGranted ? Color.green : Color.accentColor)
                }.padding(12).background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
                Text(state.accessibilityGranted ? "已授权，可以直接粘贴。" : "找到 Paste 并开启权限，返回这里后会自动检查。")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
            }.padding(24).frame(maxWidth: .infinity)
                .background(LinearGradient(colors: [.blue.opacity(0.10), .purple.opacity(0.08)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 18))
        case .ready:
            VStack(spacing: 22) {
                Text(state.shortcut.display).font(.system(size: 32, weight: .medium, design: .rounded))
                    .padding(.horizontal, 36).padding(.vertical, 18)
                    .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 14))
                if !state.shortcutRegistered {
                    Text("快捷键尚未启用，可从菜单栏打开面板，或在设置中更换组合键。")
                        .font(.footnote).foregroundStyle(.orange).multilineTextAlignment(.center)
                }
                HStack(spacing: 22) {
                    Label("选择", systemImage: "arrow.left.arrow.right")
                    Text("⌘C  复制并收起")
                    Text("空格  预览")
                }.font(.system(size: 12)).foregroundStyle(.secondary)
            }.padding(.vertical, 16)
        }
    }
    @ViewBuilder private var actions: some View {
        if flow.step == .permission && !state.accessibilityGranted {
            HStack(spacing: 16) {
                Button("稍后") { flow.advance() }.buttonStyle(.bordered).controlSize(.large)
                Button("打开系统设置") { state.requestAccessibility() }.buttonStyle(PrimaryActionStyle())
            }
        } else {
            Button(flow.step == .welcome ? "开始使用" : flow.step == .ready ? "打开剪贴板" : "继续") { flow.advance() }
                .buttonStyle(PrimaryActionStyle())
                .disabled(flow.saving || (flow.step == .setup && (!state.isReady || state.loginItem.isChanging)))
                .opacity(flow.saving || (flow.step == .setup && !state.isReady) ? 0.5 : 1)
        }
    }
}
