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
    static let size = NSSize(width: 540, height: 680)
    @ObservedObject var state: AppState
    @ObservedObject var flow: OnboardingFlow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var title: String {
        switch flow.step {
        case .welcome: L("一种更好的复制和粘贴方法")
        case .setup: L("快速启动")
        case .permission: L("粘贴到任何应用")
        case .ready: L("一切就绪")
        }
    }
    private var subtitle: String {
        switch flow.step {
        case .welcome: L("找回曾经复制过的文字、链接、图片和文件，\n在需要时再次使用。")
        case .setup: L("设置并开始使用 Paste")
        case .permission: L("要直接粘贴到其他应用，请在系统设置中\n允许 Paste 使用这台 Mac 的辅助功能。")
        case .ready: L("无需额外账户。iCloud 同步可随时在设置中关闭。")
        }
    }
    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 12)
            VStack(spacing: flow.step == .welcome ? 24 : 20) {
                if flow.step == .ready { ReadyIllustration().padding(.bottom, 8) }
                else { BrandIcon(size: flow.step == .welcome ? 128 : 64).padding(.bottom, 4) }
                VStack(spacing: 12) {
                    Text(title).font(.system(size: 22, weight: .bold)).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    Text(subtitle).font(.system(size: 14)).foregroundStyle(flow.step == .ready ? .secondary : .primary)
                        .multilineTextAlignment(.center).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
                }
                content
                actions.padding(.top, 10)
            }.frame(maxWidth: 400).id(flow.step)
                .transition(.opacity.combined(with: .offset(y: 8)))
            Spacer(minLength: 16)
        }.frame(width: Self.size.width, height: Self.size.height)
            .background(Color(nsColor: .windowBackgroundColor))
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: flow.step)
            .onAppear { state.refreshAccessibility(); state.loginItem.refresh(); flow.retentionDays = state.policy.retentionDays }
            .onChange(of: state.isReady) { _, ready in if ready { flow.retentionDays = state.policy.retentionDays } }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                state.refreshAccessibility(); state.loginItem.refresh()
            }
            .localizedInterface()
            .alert(L("保存并清理历史？"), isPresented: Binding(get: { state.policyChangeRequest != nil }, set: { if !$0 { state.policyChangeRequest = nil } }), presenting: state.policyChangeRequest) { request in
                Button(L("取消"), role: .cancel) {}
                Button(L("保存并清理"), role: .destructive) { flow.confirmPolicy(request.policy) }
            } message: { request in
                Text(L("按新规则预计清理 \(request.removalCount) 条普通记录，删除不可撤销。收藏与原文件保留。"))
            }
    }
    @ViewBuilder private var content: some View {
        switch flow.step {
        case .welcome: EmptyView()
        case .setup:
            ScrollView {
            VStack(alignment: .leading, spacing: 12) {
            SyncSettingsView(state: state, compact: true)
            PreferenceGroup {
                VStack(alignment: .leading, spacing: 3) {
                    LoginItemSettingsView(controller: state.loginItem).toggleStyle(.switch)
                    Text(L("当 Mac 重新启动时，自动启动 Paste。")).foregroundStyle(.secondary)
                }
                Divider()
                PreferenceRow(title: L("激活快捷键")) {
                    ShortcutRecorder(shortcut: state.shortcut, onRecording: state.setShortcutRecording, onChange: state.setShortcut, enabled: state.shortcutEnabled, onClear: state.clearShortcut).frame(width: 120, height: 24)
                }
                Text(L("在任何应用中即时访问 Paste。")).foregroundStyle(.secondary)
                if let error = state.shortcutError { Text(error).font(.system(size: 11)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
                Divider()
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(L("剪贴板历史记录"))
                        Text(L("复制的内容要保留多长时间")).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 12)
                    VStack(spacing: 0) {
                        Slider(value: Binding(get: { Double([1, 7, 30, 365, 0].firstIndex(of: flow.retentionDays) ?? 2) }, set: { flow.retentionDays = [1, 7, 30, 365, 0][Int($0)] }), in: 0...4, step: 1)
                        Text(flow.retentionDays == 0 ? L("永久") : flow.retentionDays == 30 ? L("1 个月") : flow.retentionDays == 365 ? L("1 年") : L10n.count(flow.retentionDays, .days)).foregroundStyle(.secondary)
                    }.frame(width: 120)
                }
            }.font(.system(size: 13))
            if !state.isReady {
                Text(state.message ?? L("正在读取本地历史…")).font(.footnote).foregroundStyle(.secondary)
            } else if let message = state.settingsMessage {
                Text(message).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
            }
            }
            }.frame(maxHeight: 370)
        case .permission:
            PermissionIllustration(granted: state.accessibilityGranted).padding(.top, 8)
        case .ready:
            if !state.shortcutRegistered {
                Text(L("可从菜单栏打开面板，或在设置中更换快捷键。")).font(.footnote).foregroundStyle(.secondary)
            }
        }

    }
    @ViewBuilder private var actions: some View {
        if flow.step == .permission && !state.accessibilityGranted {
            HStack(spacing: 16) {
                Button(L("暂不")) { flow.advance() }.buttonStyle(SecondaryActionStyle())
                Button(L("打开系统设置")) { state.requestAccessibility() }.buttonStyle(PrimaryActionStyle())
            }
        } else {
            Button(flow.step == .welcome ? L("开始使用") : flow.step == .ready ? L("开始使用 Paste") : L("继续")) { flow.advance() }
                .buttonStyle(PrimaryActionStyle(minimumWidth: flow.step == .ready ? 164 : 0))
                .disabled(flow.saving || (flow.step == .setup && (!state.isReady || state.loginItem.isChanging)))
                .opacity(flow.saving || (flow.step == .setup && !state.isReady) ? 0.5 : 1)
        }
    }
}
