import Foundation
import Combine
import AppKit
import CloudKit

@MainActor
final class SyncCoordinator: ObservableObject {
    enum Status: Equatable { case off, preparing, syncing, synced, problem(SyncFailure) }
    @Published private(set) var enabled: Bool
    @Published private(set) var status: Status = .preparing
    @Published private(set) var lastSuccess: Date?
    @Published private(set) var pendingCount = 0
    @Published private(set) var versions: [SyncOperation] = []
    @Published private(set) var syncedIDs = Set<UUID>()
    @Published private(set) var hasBoundAccount = false
    @Published var deviceName: String
    var onSnapshot: ((HistorySnapshot) -> Void)?
    private let repository: HistoryRepository
    private let defaults: UserDefaults
    private let transport: (any SyncTransport)?
    private var task: Task<Void, Never>?
    private var timer: Timer?
    private var notifications: [NSObjectProtocol] = []
    private var attempt = 0
    private var retryAt = Date.distantPast
    private var running = false
    private var retryRequested = false
    private var active = false
    private var requestGeneration = 0

    init(repository: HistoryRepository, defaults: UserDefaults, transport: (any SyncTransport)?) {
        self.repository = repository; self.defaults = defaults; self.transport = transport
        enabled = defaults.object(forKey: "iCloudSyncEnabled") as? Bool ?? true
        deviceName = defaults.string(forKey: "syncDeviceName") ?? "Mac"
        status = enabled ? (transport == nil ? .problem(.configuration) : .preparing) : .off
    }
    var title: String {
        switch status {
        case .off: L("同步已关闭")
        case .preparing: L("正在准备同步…")
        case .syncing: L("正在同步…")
        case .synced: L("当前设备已同步")
        case .problem(let error): error.localizedDescription
        }
    }
    var isConfigured: Bool { transport != nil }
    var canRestore: Bool { !running }
    var canOperate: Bool { enabled && transport != nil && !running && status != .problem(.accountChanged) }
    var canEnroll: Bool { enabled && transport != nil && !running && status != .problem(.accountChanged) }
    func start() {
        guard !active else { return }; active = true
        notifications = [Notification.Name.CKAccountChanged, NSApplication.didBecomeActiveNotification].map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    if name == .CKAccountChanged {
                        self?.requestGeneration += 1; self?.task?.cancel()
                        if self?.enabled == true { self?.status = .preparing }
                    }
                    self?.retry()
                }
            }
        }
        let timer = Timer(timeInterval: 30, repeats: true) { [weak self] _ in Task { @MainActor in self?.schedule() } }
        timer.tolerance = 5; RunLoop.main.add(timer, forMode: .common); self.timer = timer
        schedule()
    }
    func stop() {
        active = false; requestGeneration += 1; task?.cancel(); timer?.invalidate(); timer = nil
        notifications.forEach(NotificationCenter.default.removeObserver); notifications = []
    }
    func setEnabled(_ value: Bool) {
        enabled = value; defaults.set(value, forKey: "iCloudSyncEnabled")
        requestGeneration += 1; task?.cancel()
        status = value ? .preparing : .off
        let request = requestGeneration
        Task {
            guard request == requestGeneration else { return }
            do {
                publish(try await repository.configureSync(enabled: value && transport != nil, deviceName: deviceName))
                await refresh()
                guard request == requestGeneration else { return }
                if value { retry() }
            } catch { if request == requestGeneration && enabled { status = .problem(.retry) } }
        }
    }
    func saveDeviceName() {
        deviceName = String(deviceName.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60))
        if deviceName.isEmpty { deviceName = "Mac" }
        defaults.set(deviceName, forKey: "syncDeviceName")
        Task { _ = try? await repository.configureSync(enabled: enabled && transport != nil, deviceName: deviceName) }
    }
    func retry() { retryAt = .distantPast; if running { retryRequested = true } else { schedule() } }
    func localChanges() { schedule() }
    private func valid(_ generation: Int) throws {
        try Task.checkCancellation()
        guard active, enabled, generation == requestGeneration else { throw SyncFailure.cancelled }
    }
    private func schedule() {
        guard active, enabled, !running, Date() >= retryAt else { return }
        guard let transport else { status = .problem(.configuration); return }
        running = true
        let request = requestGeneration
        task = Task { [weak self] in
            guard let self else { return }
            defer {
                running = false
                if retryRequested { retryRequested = false; retry() }
            }
            do {
                status = .preparing
                let account = try await transport.account()
                let ledger = try await repository.syncLedger()
                if let old = ledger.accountID, old != account { throw SyncFailure.accountChanged }
                try valid(request)
                let generation = try await transport.prepare(account: account)
                try valid(request)
                publish(try await repository.bindSyncAccount(account, generation: generation))
                status = .syncing
                try await download(account: account, generation: generation, request: request, transport: transport)
                while true {
                    try valid(request)
                    let pending = try await repository.syncPending(account: account, generation: generation)
                    if pending.isEmpty { break }
                    // Recheck the reset generation before every upload batch.
                    guard try await transport.prepare(account: account) == generation else { throw SyncFailure.retry }
                    let saved = try await transport.send(account: account, changes: pending).intersection(Set(pending.map { $0.operation.id }))
                    try valid(request)
                    guard !saved.isEmpty else { throw SyncFailure.retry }
                    publish(try await repository.acknowledgeSync(saved, account: account, generation: generation))
                }
                try await download(account: account, generation: generation, request: request, transport: transport)
                try valid(request)
                guard try await transport.prepare(account: account) == generation else { throw SyncFailure.retry }
                publish(try await repository.finishSync(account: account, generation: generation))
                await refresh(); status = .synced; attempt = 0; retryAt = Date().addingTimeInterval(30)
            } catch {
                guard enabled, active, request == requestGeneration else { return }
                let failure = Self.failure(error)
                status = .problem(failure); attempt = min(8, attempt + 1)
                let serverDelay = (error as? CKError)?.retryAfterSeconds ?? 0
                retryAt = Date().addingTimeInterval(max(serverDelay, min(900, pow(2, Double(attempt)) * 5)))
                if let cloud = error as? CKError, cloud.code == .changeTokenExpired {
                    _ = try? await repository.resetSyncToken()
                }
                await refresh()
            }
        }
    }
    private func download(account: String, generation: String, request: Int, transport: any SyncTransport) async throws {
        while true {
            try valid(request)
            let token = try await repository.syncLedger().token
            let page = try await transport.fetch(account: account, token: token)
            try valid(request)
            publish(try await repository.applySyncPage(page, account: account, generation: generation))
            if !page.more { break }
        }
    }
    private func publish(_ snapshot: HistorySnapshot) { onSnapshot?(snapshot) }
    func refresh() async {
        guard let ledger = try? await repository.syncLedger() else { return }
        lastSuccess = ledger.lastSuccess; pendingCount = ledger.pending.count
        versions = ledger.versions; syncedIDs = ledger.eligible
        hasBoundAccount = ledger.accountID != nil && ledger.generation != nil
    }
    func mergeExisting() { mutate { try await $0.enrollExisting() } }
    func useCurrentAccount() { mutate { try await $0.detachSyncAccount() } }
    func restoreVersion(_ id: UUID) { mutate { try await $0.restoreSyncVersion(id) } }
    private func mutate(_ action: @escaping @Sendable (HistoryRepository) async throws -> HistorySnapshot) {
        guard !running else { return }
        running = true
        Task {
            defer { running = false; if retryRequested { retryRequested = false; retry() } }
            do { publish(try await action(repository)); await refresh(); retry() }
            catch { status = .problem(.retry) }
        }
    }
    func clearCloud() {
        guard canOperate, hasBoundAccount, let transport else { return }
        running = true; let request = requestGeneration
        task = Task {
            defer {
                running = false
                if retryRequested { retryRequested = false; retry() }
            }
            do {
                status = .syncing
                let account = try await transport.account()
                let ledger = try await repository.syncLedger()
                guard ledger.accountID == account, let generation = ledger.generation else { throw SyncFailure.accountChanged }
                let next = try await transport.reset(account: account, generation: generation)
                try valid(request)
                publish(try await repository.bindSyncAccount(account, generation: next))
                await refresh(); status = .preparing; retryAt = .distantPast; retryRequested = true
            } catch { if enabled && request == requestGeneration { status = .problem(Self.failure(error)) } }
        }
    }
    static func failure(_ error: Error) -> SyncFailure {
        if let value = error as? SyncFailure { return value }
        guard let cloud = error as? CKError else { return error is CancellationError ? .cancelled : .retry }
        switch cloud.code {
        case .notAuthenticated: return .signedOut
        case .networkUnavailable, .networkFailure: return .offline
        case .quotaExceeded: return .quota
        case .permissionFailure, .badContainer, .badDatabase, .missingEntitlement: return .configuration
        case .serviceUnavailable, .requestRateLimited, .accountTemporarilyUnavailable: return .unavailable
        default: return .retry
        }
    }
}
