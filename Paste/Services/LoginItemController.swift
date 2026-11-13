import Foundation
import Combine
import ServiceManagement

enum LoginItemStatus: Equatable {
    case disabled, enabled, requiresApproval, unavailable
    var isRequested: Bool { self == .enabled || self == .requiresApproval }
    var description: String {
        switch self {
        case .disabled: L("未启用")
        case .enabled: L("已启用，将在登录 Mac 时启动")
        case .requiresApproval: L("等待在系统设置中批准")
        case .unavailable: L("系统未找到可注册的应用")
        }
    }
}

@MainActor
protocol LoginItemService: AnyObject {
    var status: LoginItemStatus { get }
    func enable() throws
    func disable() async throws
    func openSettings()
}

@MainActor
final class SystemLoginItemService: LoginItemService {
    var status: LoginItemStatus {
        switch SMAppService.mainApp.status {
        case .enabled: .enabled
        case .notRegistered: .disabled
        case .requiresApproval: .requiresApproval
        case .notFound: .unavailable
        @unknown default: .unavailable
        }
    }
    func enable() throws { try SMAppService.mainApp.register() }
    func disable() async throws { try await SMAppService.mainApp.unregister() }
    func openSettings() { SMAppService.openSystemSettingsLoginItems() }
}

@MainActor
final class LoginItemController: ObservableObject {
    @Published private(set) var status: LoginItemStatus
    @Published private(set) var isChanging = false
    @Published private(set) var errorMessage: String?
    private let service: any LoginItemService
    private let readOnly: Bool
    private(set) var pendingChange: Task<Void, Never>?

    init(service: any LoginItemService = SystemLoginItemService(), readOnly: Bool = false) {
        self.service = service; self.readOnly = readOnly; status = service.status
    }
    func refresh() { status = service.status }
    func openSettings() { if !readOnly { service.openSettings() } }
    func setEnabled(_ enabled: Bool) {
        guard !isChanging else { return }
        guard !readOnly else { errorMessage = L("测试模式不会修改系统登录项。"); return }
        refresh()
        if enabled == status.isRequested { return }
        isChanging = true; errorMessage = nil
        pendingChange = Task { [self] in
            defer { refresh(); isChanging = false; pendingChange = nil }
            do {
                if enabled { try service.enable() }
                else { try await service.disable() }
            } catch { errorMessage = L("未能更新登录项：\(error.localizedDescription)") }
        }
    }
}
