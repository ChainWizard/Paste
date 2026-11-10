import AppKit
import Combine

@MainActor
final class AppState: ObservableObject {
    @Published var isPaused = false { didSet { monitor?.setPaused(isPaused) } }
    @Published var query = ""
    @Published var favoritesOnly = false
    @Published var contentFilter = "全部"
    @Published private(set) var entries: [ClipboardEntry] = []
    @Published private(set) var isReady = false
    @Published var message: String?
    @Published var selectedID: UUID?
    @Published var visibleOrder: [UUID]?
    @Published var appearance: String {
        didSet {
            UserDefaults.standard.set(appearance, forKey: "appearance")
            applyAppearance()
        }
    }
    let repository: HistoryRepository
    private var monitor: ClipboardMonitor?
    private var cleanupTimer: Timer?
    private var writes: [UUID: Task<HistorySnapshot, Error>] = [:]
    private var observers: [UUID: Task<Void, Never>] = [:]
    private var lastTransaction: Task<HistorySnapshot, Error>?
    private var revision = -1
    private var stopped = false
    private let observesClipboard: Bool
    var policy = HistoryPolicy()

    init(directory: URL? = nil, observesClipboard: Bool = true) {
        self.observesClipboard = observesClipboard
        appearance = UserDefaults.standard.string(forKey: "appearance") ?? "system"
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        repository = HistoryRepository(directory: directory ?? support.appendingPathComponent("Paste", isDirectory: true))
    }

    var filteredEntries: [ClipboardEntry] {
        let ordered: [ClipboardEntry]
        if let visibleOrder {
            let byID = Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0) })
            ordered = visibleOrder.compactMap { byID[$0] }
        } else { ordered = entries }
        return ordered.filter {
            (!favoritesOnly || $0.isFavorite) && (contentFilter == "全部" || $0.kind.title == contentFilter) && $0.matches(query)
        }
    }

    func start() {
        stopped = false
        submit({ [repository, policy] in try await repository.load(policy: policy) }) { [self] in
            if visibleOrder != nil { beginBrowsing() }
            guard !stopped else { return }
            isReady = true
            installMonitoring()
        }
    }

    private func installMonitoring() {
        guard observesClipboard else { return }
        monitor?.stop()
        cleanupTimer?.invalidate()
        let monitor = ClipboardMonitor(onCapture: { [weak self] in self?.receive($0) }, onError: { [weak self] in self?.message = $0 })
        monitor.setPaused(isPaused)
        monitor.start()
        self.monitor = monitor
        let cleanup = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.cleanExpired() }
        }
        cleanup.tolerance = 5
        RunLoop.main.add(cleanup, forMode: .common)
        cleanupTimer = cleanup
    }

    func didCancelTermination() {
        stopped = false
        isPaused = true
        if isReady { installMonitoring() }
    }

    func receive(_ capture: ClipboardCapture) {
        guard !stopped else { return }
        let policy = policy
        submit { [repository] in try await repository.insert(capture, policy: policy) }
    }

    private func submit(_ action: @escaping @Sendable () async throws -> HistorySnapshot,
                        onSuccess: (@MainActor () -> Void)? = nil) {
        let id = UUID()
        let previous = lastTransaction
        // Transactions retain UI command ordering but never depend on the main run loop.
        let transaction = Task.detached {
            _ = await previous?.result
            return try await action()
        }
        lastTransaction = transaction
        writes[id] = transaction
        observers[id] = Task { [weak self] in
            do {
                let snapshot = try await transaction.value
                self?.apply(snapshot)
                onSuccess?()
            } catch { self?.message = error.localizedDescription }
            self?.writes[id] = nil
            self?.observers[id] = nil
        }
    }

    private func apply(_ snapshot: HistorySnapshot) {
        guard snapshot.revision > revision else { return }
        entries = snapshot.entries
        revision = snapshot.revision
        if selectedID == nil || !filteredEntries.contains(where: { $0.id == selectedID }) {
            selectedID = filteredEntries.first?.id
        }
    }

    func beginBrowsing() {
        visibleOrder = entries.map(\.id)
        selectedID = filteredEntries.first?.id
    }
    func endBrowsing() { visibleOrder = nil }

    var unseenCount: Int {
        guard let visibleOrder else { return 0 }
        let visible = Set(visibleOrder)
        return entries.filter { !visible.contains($0.id) }.count
    }

    func toggleFavorite(_ entry: ClipboardEntry) {
        let policy = policy
        submit { [repository] in try await repository.toggleFavorite(entry.id, policy: policy) }
    }
    func remove(_ entry: ClipboardEntry) {
        submit { [repository] in try await repository.remove(entry.id) }
    }
    func clear(includeFavorites: Bool) {
        submit { [repository] in try await repository.clear(includeFavorites: includeFavorites) }
    }
    func cleanExpired() {
        guard isReady, !stopped else { return }
        let policy = policy
        submit { [repository] in try await repository.enforce(policy) }
    }

    func copy(_ entry: ClipboardEntry) {
        let board = NSPasteboard.general
        // Load and validate before clearing the current pasteboard.
        switch entry.kind {
        case .text, .link:
            board.clearContents()
            guard board.setString(entry.text, forType: .string) else { message = "无法写入剪贴板。"; return }
        case .image:
            let url = repository.imageURL(for: entry.id)
            Task { [weak self] in
                do {
                    let data = try await Task.detached { try Data(contentsOf: url) }.value
                    board.clearContents()
                    guard board.setData(data, forType: .png) else { self?.message = "无法写入剪贴板。"; return }
                    self?.monitor?.discardCurrentChange()
                    self?.message = "已复制，可回到原应用粘贴。"
                } catch { self?.message = error.localizedDescription }
            }
            return
        case .files:
            guard entry.filePaths.allSatisfy({ FileManager.default.fileExists(atPath: $0) }) else {
                message = "原文件已移动或删除，无法复制。"; return
            }
            let urls = entry.filePaths.map { NSURL(fileURLWithPath: $0) }
            board.clearContents()
            guard board.writeObjects(urls) else { message = "无法写入剪贴板。"; return }
        }
        monitor?.discardCurrentChange()
        message = "已复制，可回到原应用粘贴。"
    }

    var pendingTransactions: [Task<HistorySnapshot, Error>] { Array(writes.values) }

    func stopCapture() {
        stopped = true
        monitor?.stop()
        cleanupTimer?.invalidate()
        cleanupTimer = nil
    }

    func stopAndFlush() async {
        stopCapture()
        await waitForPendingOperations()
    }

    func waitForPendingOperations() async {
        for task in Array(observers.values) { await task.value }
    }

    func applyAppearance() {
        switch appearance {
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        default: NSApp.appearance = nil
        }
    }
}
