import AppKit
import Combine
import ApplicationServices
import UniformTypeIdentifiers

enum PanelPlacement: String, CaseIterable {
    case bottom, top
    var title: String { self == .bottom ? L("底部") : L("顶部") }
}

@MainActor
final class AppState: ObservableObject {
    @Published var isPaused = false {
        didSet {
            pauseTimer?.invalidate(); pauseTimer = nil; pauseUntil = nil
            defaults.set(isPaused, forKey: "capturePaused"); monitor?.setPaused(isPaused)
        }
    }
    @Published private(set) var pauseUntil: Date? { didSet { defaults.set(pauseUntil, forKey: "pauseUntil") } }
    private var pauseTimer: Timer?
    @Published private(set) var shortcutEnabled: Bool
    @Published private(set) var panelShortcuts: [PanelShortcutAction: KeyboardShortcut]
    @Published private(set) var panelShortcutsEnabled: [PanelShortcutAction: Bool]
    var nextBoardShortcutEnabled: Bool { isPanelShortcutEnabled(.nextBoard) }
    var previousBoardShortcutEnabled: Bool { isPanelShortcutEnabled(.previousBoard) }
    @Published var settingsSection = "general"
    @Published var linkPreviewsEnabled: Bool { didSet { defaults.set(linkPreviewsEnabled, forKey: "linkPreviewsEnabled") } }
    var canFetchLinkPreviews: Bool { linkPreviewsEnabled && allowsSystemChanges }
    @Published var soundEffects: Bool { didSet { defaults.set(soundEffects, forKey: "soundEffects") } }
    @Published var alwaysPlainText: Bool { didSet { defaults.set(alwaysPlainText, forKey: "alwaysPlainText") } }
    @Published var ignoreConfidential: Bool { didSet { defaults.set(ignoreConfidential, forKey: "ignoreConfidential"); monitor?.ignoreConfidential = ignoreConfidential } }
    @Published var ignoreTransient: Bool { didSet { defaults.set(ignoreTransient, forKey: "ignoreTransient"); monitor?.ignoreTransient = ignoreTransient } }
    @Published var quickPasteModifier: PasteModifier { didSet { defaults.set(quickPasteModifier.rawValue, forKey: "quickPasteModifier") } }
    @Published var plainTextModifier: PasteModifier { didSet { defaults.set(plainTextModifier.rawValue, forKey: "plainTextModifier") } }
    var nextBoardShortcut: KeyboardShortcut { panelShortcut(for: .nextBoard) }
    var previousBoardShortcut: KeyboardShortcut { panelShortcut(for: .previousBoard) }
    @Published var searchExpanded = false
    @Published var searchFocused = false
    @Published var showQuickNumbers = false
    @Published var query = "" { didSet { refreshSearch(debounce: true) } }
    @Published var favoritesOnly = false { didSet { refreshSearch() } }
    @Published private(set) var pinboards: [Pinboard] = []
    private enum Scope: Equatable { case history, commands, board(UUID) }
    @Published private var scope = Scope.history { didSet { refreshSearch() } }
    var selectedPinboardID: UUID? {
        if case .board(let id) = scope { return id }
        return nil
    }
    var commandsOnly: Bool { scope == .commands }
    @Published var showCommands: Bool {
        didSet {
            defaults.set(showCommands, forKey: "showCommands")
            if !showCommands && commandsOnly { selectScope() }
        }
    }
    @Published var sourceFilter: String? { didSet { refreshSearch() } }
    @Published var dateFilter = "anyTime" { didSet { refreshSearch() } }
    @Published var smartBoardEditor: Pinboard?
    @Published private(set) var analyses: [UUID: ContentAnalysis] = [:]
    @Published var boardEditor: Pinboard?
    @Published var boardRemoval: Pinboard?
    @Published var textEditor: TextEditRequest?
    @Published var renameEntry: ClipboardEntry?
    @Published var contentFilter = "all" { didSet { refreshSearch() } }
    @Published private(set) var entries: [ClipboardEntry] = []
    @Published private(set) var isReady = false
    @Published var message: String?
    private var removingIDs = Set<UUID>()
    private var removalSelection: (id: UUID, neighbors: [UUID])?
    @Published var selectedID: UUID?
    @Published var visibleOrder: [UUID]?
    @Published private(set) var filteredEntries: [ClipboardEntry] = []
    @Published private(set) var isSearching = false
    @Published private(set) var isCopying = false
    @Published var previewID: UUID?
    @Published var clearRequest: ClearHistoryRequest?
    private var searchTask: Task<Void, Never>?
    private var indexingTask: Task<Void, Never>?
    private let searchIndex = HistorySearchIndex()
    private var searchGeneration = 0
    @Published private(set) var shortcut: KeyboardShortcut
    @Published private(set) var shortcutRegistered = false
    @Published var shortcutError: String?
    @Published private(set) var accessibilityGranted = AXIsProcessTrusted()
    @Published var pasteTarget: PasteTarget?
    var onShowAbout: (() -> Void)?
    var onShowGuide: (() -> Void)?
    var onHideForPaste: (() -> Void)?
    var onPasteFeedback: ((PasteOutcome) -> Void)?
    private var globalHotKey: GlobalHotKey?
    private lazy var pasteCoordinator = PasteCoordinator(environment: SystemPasteEnvironment(onWrite: { [weak self] in
        self?.monitor?.discardCurrentChange()
    }))
    @Published var copyOnly: Bool {
        didSet { defaults.set(copyOnly, forKey: "copyOnly") }
    }
    @Published var panelPlacement: PanelPlacement {
        didSet { defaults.set(panelPlacement.rawValue, forKey: "panelPlacement") }
    }
    private let copyPasteboard: NSPasteboard
    @Published var appearance: String {
        didSet {
            defaults.set(appearance, forKey: "appearance")
            applyAppearance()
        }
    }
    let cloudSync: SyncCoordinator
    let repository: HistoryRepository
    private var monitor: ClipboardMonitor?
    private var cleanupTimer: Timer?
    private var writes: [UUID: Task<HistorySnapshot, Error>] = [:]
    private var observers: [UUID: Task<Void, Never>] = [:]
    private var lastTransaction: Task<HistorySnapshot, Error>?
    private var revision = -1
    private var stopped = false
    private let defaults: UserDefaults
    private let observesClipboard: Bool
    @Published private(set) var policy = HistoryPolicy()
    @Published private(set) var isApplyingPolicy = false
    @Published var policyChangeRequest: PolicyChangeRequest?
    @Published var settingsMessage: String?
    @Published private(set) var excludedApplications: [ExcludedApplication]
    let loginItem: LoginItemController
    private let allowsSystemChanges: Bool

    init(directory: URL? = nil, observesClipboard: Bool = true, defaults: UserDefaults = .standard, allowsSystemChanges: Bool = true, copyPasteboard: NSPasteboard = .general) {
        self.copyPasteboard = copyPasteboard
        self.allowsSystemChanges = allowsSystemChanges
        loginItem = LoginItemController(readOnly: !allowsSystemChanges)
        self.defaults = defaults
        showCommands = defaults.object(forKey: "showCommands") as? Bool ?? true
        self.observesClipboard = observesClipboard
        shortcutEnabled = defaults.object(forKey: "shortcutEnabled") as? Bool ?? true
        panelShortcuts = Dictionary(uniqueKeysWithValues: PanelShortcutAction.allCases.map {
            ($0, Self.savedShortcut(defaults, key: $0.shortcutKey, fallback: $0.defaultShortcut))
        })
        panelShortcutsEnabled = Dictionary(uniqueKeysWithValues: PanelShortcutAction.allCases.map {
            ($0, defaults.object(forKey: $0.enabledKey) as? Bool ?? true)
        })
        linkPreviewsEnabled = defaults.bool(forKey: "linkPreviewsEnabled")
        soundEffects = defaults.object(forKey: "soundEffects") as? Bool ?? false
        alwaysPlainText = defaults.object(forKey: "alwaysPlainText") as? Bool ?? false
        ignoreConfidential = defaults.object(forKey: "ignoreConfidential") as? Bool ?? true
        ignoreTransient = defaults.object(forKey: "ignoreTransient") as? Bool ?? true
        quickPasteModifier = PasteModifier(rawValue: defaults.string(forKey: "quickPasteModifier") ?? "") ?? .command
        plainTextModifier = PasteModifier(rawValue: defaults.string(forKey: "plainTextModifier") ?? "") ?? .shift
        pauseUntil = defaults.object(forKey: "pauseUntil") as? Date
        copyOnly = defaults.bool(forKey: "copyOnly")
        isPaused = defaults.bool(forKey: "capturePaused")
        if let data = defaults.data(forKey: "excludedApplications"),
           let saved = try? JSONDecoder().decode([ExcludedApplication].self, from: data) {
            excludedApplications = ExcludedApplication.normalized(saved)
        } else { excludedApplications = [] }
        if let data = defaults.data(forKey: "globalShortcut"),
           let saved = try? JSONDecoder().decode(KeyboardShortcut.self, from: data), saved.isValid { shortcut = saved }
        else { shortcut = .standard }
        panelPlacement = PanelPlacement(rawValue: defaults.string(forKey: "panelPlacement") ?? "") ?? .bottom
        appearance = defaults.string(forKey: "appearance") ?? "system"
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        repository = HistoryRepository(directory: directory ?? support.appendingPathComponent("Paste", isDirectory: true))
        let containerID = allowsSystemChanges ? CloudKitTransport.configuredContainer() : nil
        cloudSync = SyncCoordinator(repository: repository, defaults: defaults, transport: containerID.map { CloudKitTransport(containerID: $0) })
        cloudSync.onSnapshot = { [weak self] snapshot in self?.apply(snapshot) }
    }

    private static func savedShortcut(_ defaults: UserDefaults, key: String, fallback: KeyboardShortcut) -> KeyboardShortcut {
        guard let data = defaults.data(forKey: key), let value = try? JSONDecoder().decode(KeyboardShortcut.self, from: data), value.isValid else { return fallback }
        return value
    }
    func panelShortcut(for action: PanelShortcutAction) -> KeyboardShortcut {
        panelShortcuts[action] ?? action.defaultShortcut
    }
    func isPanelShortcutEnabled(_ action: PanelShortcutAction) -> Bool {
        panelShortcutsEnabled[action] ?? true
    }
    func matchesPanelShortcut(_ action: PanelShortcutAction, event: NSEvent) -> Bool {
        guard isPanelShortcutEnabled(action) else { return false }
        let assigned = panelShortcut(for: action)
        if assigned.matches(event) { return true }
        // Forward Delete (keyCode 117) also triggers a Backspace (keyCode 51) delete shortcut.
        if action == .delete && assigned.keyCode == 51 {
            let candidate = KeyboardShortcut.from(event)
            return candidate.keyCode == 117 && candidate.modifiers == assigned.modifiers
        }
        return false
    }
    func setPanelShortcut(_ value: KeyboardShortcut, for action: PanelShortcutAction) {
        let conflictsGlobal = shortcutEnabled && value == shortcut
        let conflictsPanel = PanelShortcutAction.allCases.contains { other in
            other != action && isPanelShortcutEnabled(other) && panelShortcut(for: other) == value
        }
        guard value.isValid, !conflictsGlobal, !conflictsPanel else {
            settingsMessage = L("这个快捷键无效或已被占用。"); return
        }
        panelShortcuts[action] = value
        panelShortcutsEnabled[action] = true
        defaults.set(true, forKey: action.enabledKey)
        defaults.set(try? JSONEncoder().encode(value), forKey: action.shortcutKey)
        settingsMessage = nil
    }
    func clearPanelShortcut(_ action: PanelShortcutAction) {
        panelShortcutsEnabled[action] = false
        defaults.set(false, forKey: action.enabledKey)
    }
    func setBoardShortcut(_ value: KeyboardShortcut, forward: Bool) {
        setPanelShortcut(value, for: forward ? .nextBoard : .previousBoard)
    }
    func clearShortcut() {
        globalHotKey?.suspend(); shortcutRegistered = false; shortcutEnabled = false; shortcutError = nil
        defaults.set(false, forKey: "shortcutEnabled")
    }
    func clearBoardShortcut(forward: Bool) {
        clearPanelShortcut(forward ? .nextBoard : .previousBoard)
    }
    func resetPanelShortcuts() {
        for action in PanelShortcutAction.allCases {
            panelShortcuts[action] = action.defaultShortcut
            panelShortcutsEnabled[action] = true
            defaults.removeObject(forKey: action.shortcutKey)
            defaults.removeObject(forKey: action.enabledKey)
        }
        quickPasteModifier = .command; plainTextModifier = .shift
        setShortcut(.standard)
    }
    func pause(for duration: TimeInterval, now: Date = .now) {
        isPaused = true
        pauseUntil = now.addingTimeInterval(duration)
        restorePauseTimer(now: now)
    }
    func restorePauseTimer(now: Date = .now) {
        pauseTimer?.invalidate(); pauseTimer = nil
        guard isPaused, let until = pauseUntil else { return }
        guard until > now else { isPaused = false; return }
        let timer = Timer(timeInterval: until.timeIntervalSince(now), repeats: false) { [weak self] _ in
            Task { @MainActor in self?.restorePauseTimer() }
        }
        RunLoop.main.add(timer, forMode: .common); pauseTimer = timer
    }
    private func playFeedback() {
        if soundEffects && allowsSystemChanges { NSSound(named: "Pop")?.play() }
    }

    var selectedEntry: ClipboardEntry? { filteredEntries.first { $0.id == selectedID } }
    var previewEntry: ClipboardEntry? { entries.first { $0.id == previewID } }

    private func refreshSearch(debounce: Bool = false) {
        searchGeneration += 1
        let generation = searchGeneration
        searchTask?.cancel()
        indexingTask?.cancel()
        let allEntries = entries
        let board = pinboards.first { $0.id == selectedPinboardID }
        let rule = board?.rule
        var entries = entries
        if let boardID = selectedPinboardID, rule == nil { entries = entries.filter { ($0.pinboardIDs ?? []).contains(boardID) } }
        if let sourceFilter { entries = entries.filter { ($0.source.bundleID ?? $0.source.name) == sourceFilter } }
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: .now)
        switch dateFilter {
        case "today": entries = entries.filter { $0.capturedAt >= start }
        case "yesterday":
            let yesterday = calendar.date(byAdding: .day, value: -1, to: start)!
            entries = entries.filter { $0.capturedAt >= yesterday && $0.capturedAt < start }
        case "thisWeek":
            let week = calendar.dateInterval(of: .weekOfYear, for: .now)!.start
            entries = entries.filter { $0.capturedAt >= week }
        default: break
        }
        let order = rule == nil ? (board?.order ?? visibleOrder) : visibleOrder
        let query = query
        let favorites = favoritesOnly, kind = contentFilter, commands = commandsOnly
        indexingTask = Task(priority: .utility) { [weak self, searchIndex] in
            guard let analysis = try? await searchIndex.analyze(allEntries), !Task.isCancelled, let self, generation == self.searchGeneration else { return }
            self.analyses = analysis
        }
        if !commands && rule == nil && !["color", "code", "json"].contains(kind) && query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            setSearchResults(HistorySearch.filter(entries, order: order, query: "", favoritesOnly: favorites, kind: kind))
            isSearching = false
            return
        }
        isSearching = true
        searchTask = Task { [weak self] in
            if debounce { try? await Task.sleep(for: .milliseconds(100)) }
            guard !Task.isCancelled else { return }
            guard let searchIndex = self?.searchIndex else { return }
            guard let result = try? await searchIndex.filter(entries, order: order, query: query, favoritesOnly: favorites, kind: kind, rule: rule, commandsOnly: commands) else { return }
            guard !Task.isCancelled, let self, generation == self.searchGeneration else { return }
            self.setSearchResults(result)
            self.isSearching = false
        }
    }

    private func setSearchResults(_ result: [ClipboardEntry]) {
        filteredEntries = result
        if let removal = removalSelection, !entries.contains(where: { $0.id == removal.id }) {
            if selectedID == removal.id {
                let available = Set(result.map(\.id))
                selectedID = removal.neighbors.first(where: { available.contains($0) }) ?? result.first?.id
            }
            removalSelection = nil
        }
        if !result.contains(where: { $0.id == selectedID }) { selectedID = result.first?.id }
    }

    func moveSelection(by offset: Int) {
        guard !filteredEntries.isEmpty else { return }
        let index = filteredEntries.firstIndex { $0.id == selectedID } ?? 0
        selectedID = filteredEntries[max(0, min(filteredEntries.count - 1, index + offset))].id
    }

    func previewSelected() { previewID = selectedEntry?.id }

    func start() {
        restorePauseTimer()
        stopped = false
        let syncEnabled = cloudSync.enabled && cloudSync.isConfigured
        let deviceName = cloudSync.deviceName
        submit({ [repository, policy] in
            _ = try await repository.load(policy: policy)
            return try await repository.configureSync(enabled: syncEnabled, deviceName: deviceName)
        }, onSuccess: { [self] in
            if visibleOrder != nil { beginBrowsing() }
            guard !stopped else { return }
            isReady = true
            installMonitoring()
            cloudSync.start()
        })
    }

    private func installMonitoring() {
        guard observesClipboard else { return }
        monitor?.stop()
        cleanupTimer?.invalidate()
        let monitor = ClipboardMonitor(onCapture: { [weak self] in self?.receive($0) }, onError: { [weak self] in self?.message = $0 })
        monitor.ignoreConfidential = ignoreConfidential
        monitor.ignoreTransient = ignoreTransient
        monitor.excludedBundleIDs = Set(excludedApplications.map(\.bundleID))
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
        if isReady { installMonitoring(); cloudSync.start() }
    }

    func receive(_ capture: ClipboardCapture) {
        guard !stopped else { return }
        let enroll = cloudSync.enabled && cloudSync.isConfigured
        submit { [repository] in try await repository.insert(capture, enrollForSync: enroll) }
    }

    private func submit(_ action: @escaping @Sendable () async throws -> HistorySnapshot,
                        onFailure: (@MainActor (Error) -> Void)? = nil,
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
            } catch { self?.message = error.localizedDescription; onFailure?(error) }
            self?.writes[id] = nil
            self?.observers[id] = nil
        }
    }

    private func apply(_ snapshot: HistorySnapshot) {
        guard snapshot.revision > revision else { return }
        pinboards = snapshot.pinboards
        if let id = selectedPinboardID, !pinboards.contains(where: { $0.id == id }) { scope = .history }
        entries = snapshot.entries
        policy = snapshot.policy
        revision = snapshot.revision
        Task { await cloudSync.refresh() }
        cloudSync.localChanges()
        if let previewID, !entries.contains(where: { $0.id == previewID }) { self.previewID = nil }
        refreshSearch()
    }

    func beginBrowsing() {
        visibleOrder = entries.map(\.id)
        refreshSearch()
        selectedID = filteredEntries.first?.id
    }
    func endBrowsing() { visibleOrder = nil; previewID = nil; refreshSearch() }

    var unseenCount: Int {
        guard let visibleOrder else { return 0 }
        let visible = Set(visibleOrder)
        return entries.filter { !visible.contains($0.id) }.count
    }

    func selectScope(_ id: UUID? = nil, favorites: Bool = false) {
        setScope(id.map(Scope.board) ?? .history, favorites: favorites)
    }
    func selectCommands() {
        if showCommands { setScope(.commands) }
    }
    private func setScope(_ target: Scope, favorites: Bool = false) {
        if favoritesOnly != favorites { favoritesOnly = favorites }
        scope = target
    }
    func cycleScope(by offset: Int) {
        let tabs: [(Scope, Bool)] = [(.history, false)] + (showCommands ? [(.commands, false)] : [])
            + [(.history, true)] + pinboards.map { (.board($0.id), false) }
        let index = tabs.firstIndex { $0.0 == scope && ($0.0 != .history || $0.1 == favoritesOnly) } ?? 0
        let tab = tabs[(index + offset + tabs.count) % tabs.count]
        setScope(tab.0, favorites: tab.1)
    }
    func beginSmartBoardCreation() {
        message = nil
        commitBoardEditing()
        smartBoardEditor = Pinboard(name: L("智能分类板"), color: "purple", rule: SmartRule())
    }
    func copyRepresentation(_ text: String, of entry: ClipboardEntry) {
        var value = entry; value.kind = .text; value.text = text; value.richTextData = nil
        copy(value)
    }
    func beginBoardCreation() {
        commitBoardEditing()
        searchExpanded = false; query = ""
        boardEditor = Pinboard(name: L("未命名"), color: Pinboard.colors[pinboards.count % Pinboard.colors.count])
    }
    func commitBoardEditing() {
        guard var board = boardEditor else { return }
        board.name = board.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if board.name.isEmpty { board.name = L("未命名") }
        boardEditor = nil
        savePinboard(board)
    }
    func savePinboard(_ board: Pinboard) {
        submit({ [repository] in try await repository.savePinboard(board) }, onSuccess: { [weak self] in
            self?.smartBoardEditor = nil
            self?.selectScope(board.id)
        })
    }
    func removePinboard(_ board: Pinboard) {
        submit({ [repository] in try await repository.removePinboard(board.id) }, onSuccess: { [weak self] in self?.boardRemoval = nil })
    }
    func movePinboard(_ board: Pinboard, by offset: Int) {
        submit { [repository] in try await repository.movePinboard(board.id, by: offset) }
    }
    static let pinboardDragType = UTType(exportedAs: "local.paste.pinboard-id", conformingTo: .data)
    func pinboardDragProvider(_ board: Pinboard) -> NSItemProvider {
        let provider = NSItemProvider()
        let data = Data(board.id.uuidString.utf8)
        provider.registerDataRepresentation(forTypeIdentifier: Self.pinboardDragType.identifier, visibility: .ownProcess) { completion in
            completion(data, nil); return nil
        }
        return provider
    }
    func acceptPinboardDrop(_ providers: [NSItemProvider], relativeTo targetID: UUID, after: Bool) -> Bool {
        guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(Self.pinboardDragType.identifier) }) else { return false }
        provider.loadDataRepresentation(forTypeIdentifier: Self.pinboardDragType.identifier) { [weak self] data, _ in
            guard let data, data.count == 36, let text = String(data: data, encoding: .utf8), let id = UUID(uuidString: text), id != targetID else { return }
            Task { @MainActor in
                guard let self else { return }
                self.submit { [repository = self.repository] in try await repository.movePinboard(id, relativeTo: targetID, after: after) }
            }
        }
        return true
    }
    func pin(_ entry: ClipboardEntry, to board: Pinboard, before: UUID? = nil, remove: Bool = false) {
        submit { [repository] in try await repository.pin(entry.id, to: board.id, before: before, remove: remove) }
    }
    func acceptCardDrop(_ providers: [NSItemProvider], to board: Pinboard, before: UUID? = nil) -> Bool {
        guard board.rule == nil else { return false }
        guard let provider = providers.first(where: { $0.canLoadObject(ofClass: NSString.self) }) else { return false }
        _ = provider.loadObject(ofClass: NSString.self) { [weak self] object, _ in
            guard let text = object as? String, let id = UUID(uuidString: text) else { return }
            Task { @MainActor in
                guard let self, let entry = self.entries.first(where: { $0.id == id }), id != before else { return }
                self.pin(entry, to: board, before: before)
            }
        }
        return true
    }
    func saveText(_ request: TextEditRequest, text: String) {
        if let id = request.entryID {
            submit({ [repository] in try await repository.editText(id, text: text) }, onSuccess: { [weak self] in self?.textEditor = nil })
        } else {
            let boardID = pinboards.first { $0.id == selectedPinboardID && $0.rule == nil }?.id
            let enroll = cloudSync.enabled && cloudSync.isConfigured
            submit({ [repository] in
                var snapshot = try await repository.insert(ClipboardCapture(content: .text(text), source: CaptureSource(name: "Paste", bundleID: Bundle.main.bundleIdentifier)), enrollForSync: enroll)
                if let boardID, let entry = snapshot.entries.first(where: { $0.text == text }) {
                    snapshot = try await repository.pin(entry.id, to: boardID)
                }
                return snapshot
            }, onSuccess: { [weak self] in self?.textEditor = nil; self?.beginBrowsing() })
        }
    }
    func rename(_ entry: ClipboardEntry, title: String) {
        submit({ [repository] in try await repository.rename(entry.id, title: title) }, onSuccess: { [weak self] in self?.renameEntry = nil })
    }

    func toggleFavorite(_ entry: ClipboardEntry, feedback: Bool = false) {
        let willFavorite = !entry.isFavorite
        submit({ [repository] in try await repository.toggleFavorite(entry.id) }, onSuccess: { [weak self] in
            guard feedback, let self else { return }
            self.playFeedback()
            self.message = willFavorite ? L("已保存到收藏，不会随时间自动清理。") : L("已移出收藏。")
        })
    }
    func remove(_ entry: ClipboardEntry) {
        guard removingIDs.insert(entry.id).inserted else { return }
        if selectedID == entry.id, let index = filteredEntries.firstIndex(where: { $0.id == entry.id }) {
            removalSelection = (entry.id, Array(filteredEntries.dropFirst(index + 1).map(\.id)) + filteredEntries.prefix(index).reversed().map(\.id))
        }
        submit({ [repository] in try await repository.remove(entry.id) }, onFailure: { [weak self] _ in
            self?.removingIDs.remove(entry.id)
            if self?.removalSelection?.id == entry.id { self?.removalSelection = nil }
        }, onSuccess: { [weak self] in self?.removingIDs.remove(entry.id) })
    }
    func clear(includeFavorites: Bool) {
        submit({ [repository] in try await repository.clear(includeFavorites: includeFavorites) }, onSuccess: { [weak self] in
            self?.settingsMessage = includeFavorites ? L("已清空全部历史。原文件未被删除。") : L("已清空普通历史，收藏、分类板内容和原文件已保留。")
        })
    }
    func cleanExpired() {
        guard isReady, !stopped else { return }
        submit { [repository] in try await repository.enforce() }
    }

    var contentBytes: Int64 { entries.reduce(0) { $0 + Int64($1.byteCount) } }
    var favoriteCount: Int { entries.filter(\.isFavorite).count }

    func requestPolicyChange(_ candidate: HistoryPolicy) {
        guard isReady, !isApplyingPolicy else { return }
        do {
            try candidate.validate()
            try HistoryRetention.validateFavorites(entries, policy: candidate)
            let count = entries.count - HistoryRetention.retained(entries, policy: candidate, now: .now).count
            settingsMessage = nil
            if count > 0 { policyChangeRequest = PolicyChangeRequest(policy: candidate, removalCount: count) }
            else { applyPolicy(candidate) }
        } catch { settingsMessage = error.localizedDescription }
    }
    func applyPolicy(_ candidate: HistoryPolicy) {
        guard isReady, !isApplyingPolicy else { return }
        isApplyingPolicy = true
        submit({ [repository] in try await repository.updatePolicy(candidate) }, onFailure: { [weak self] error in
            self?.isApplyingPolicy = false; self?.settingsMessage = L("设置未保存：\(error.localizedDescription)")
        }, onSuccess: { [weak self] in
            self?.isApplyingPolicy = false; self?.settingsMessage = L("存储设置已保存。")
        })
    }
    func showDataDirectory() {
        if !NSWorkspace.shared.open(repository.directory) { settingsMessage = L("暂时无法打开数据文件夹，可以在访达中使用上方路径查看。") }
    }

    func addExcludedApplications(_ applications: [ExcludedApplication]) {
        persistExcludedApplications(ExcludedApplication.normalized(excludedApplications + applications))
    }
    func removeExcludedApplication(_ application: ExcludedApplication) {
        persistExcludedApplications(excludedApplications.filter { $0.id != application.id })
    }
    private func persistExcludedApplications(_ applications: [ExcludedApplication]) {
        do {
            let data = try JSONEncoder().encode(applications)
            defaults.set(data, forKey: "excludedApplications")
            excludedApplications = applications
            monitor?.excludedBundleIDs = Set(applications.map(\.bundleID))
            settingsMessage = L("忽略列表已保存，仅影响之后的复制记录。")
        } catch { settingsMessage = error.localizedDescription }
    }
    func chooseExcludedApplications() {
        let picker = NSOpenPanel()
        picker.title = L("选择要忽略的应用")
        picker.allowedContentTypes = [.applicationBundle]
        picker.canChooseDirectories = false
        picker.allowsMultipleSelection = true
        picker.directoryURL = URL(fileURLWithPath: "/Applications")
        picker.begin { [weak self] response in
            guard response == .OK else { return }
            let urls = picker.urls
            Task { @MainActor in
                do {
                    let applications = try await Task.detached { try urls.map { try ExcludedApplication.read(at: $0) } }.value
                    self?.addExcludedApplications(applications)
                } catch { self?.settingsMessage = error.localizedDescription }
            }
        }
    }

    func copy(_ entry: ClipboardEntry, plainText: Bool = false, onSuccess: (() -> Void)? = nil) {
        guard !isCopying else { return }
        isCopying = true
        Task { [weak self] in
            guard let self else { return }
            defer { self.isCopying = false }
            do {
                let payload = try await ClipboardPayload.prepare(entry, imageURL: self.repository.imageURL(for: entry.id), plainText: plainText || self.alwaysPlainText)
                try payload.write(to: self.copyPasteboard)
                self.monitor?.discardCurrentChange()
                self.playFeedback()
                self.message = L("已复制，可回到原应用按 ⌘V 粘贴。")
                onSuccess?()
            } catch { self.message = error.localizedDescription }
        }
    }

    func installGlobalShortcut(action: @escaping () -> Void) {
        do {
            globalHotKey = try GlobalHotKey(action: action)
            guard shortcutEnabled else { return }
            try globalHotKey?.replace(with: shortcut)
            shortcutRegistered = true; shortcutError = nil
        } catch { shortcutRegistered = false; shortcutError = error.localizedDescription; message = error.localizedDescription }
    }

    func setShortcut(_ value: KeyboardShortcut) {
        do {
            guard let globalHotKey else { throw HotKeyFailure.registration(-1) }
            try globalHotKey.replace(with: value)
            shortcut = value; shortcutEnabled = true; shortcutRegistered = true; shortcutError = nil
            defaults.set(true, forKey: "shortcutEnabled")
            defaults.set(try JSONEncoder().encode(value), forKey: "globalShortcut")
        } catch { shortcutError = error.localizedDescription }
    }

    func setShortcutRecording(_ recording: Bool) {
        if recording { globalHotKey?.suspend(); shortcutRegistered = false; return }
        guard shortcutEnabled, let globalHotKey else { return }
        do { try globalHotKey.replace(with: shortcut); shortcutRegistered = true }
        catch { shortcutRegistered = false; shortcutError = error.localizedDescription }
    }

    func stopGlobalShortcut() { globalHotKey?.stop(); globalHotKey = nil; shortcutRegistered = false }
    func refreshAccessibility() { accessibilityGranted = AXIsProcessTrusted() }
    func requestAccessibility() {
        guard allowsSystemChanges else { settingsMessage = L("测试模式不会修改系统权限。"); return }
        // Public AX option key; a literal avoids importing its mutable C global into Swift 6.
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        accessibilityGranted = AXIsProcessTrustedWithOptions(options)
        if !accessibilityGranted,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"),
           !NSWorkspace.shared.open(url) {
            settingsMessage = L("请在系统设置 → 隐私与安全性 → 辅助功能中开启 Paste。")
        }
    }
    func cancelPendingPaste() { pasteCoordinator.cancel() }

    func paste(_ entry: ClipboardEntry, plainText: Bool = false) {
        guard !isCopying, !isSearching else { return }
        if copyOnly {
            copy(entry, plainText: plainText, onSuccess: { [weak self] in self?.onHideForPaste?() })
            return
        }
        refreshAccessibility()
        isCopying = true
        let target = pasteTarget
        Task { [weak self] in
            guard let self else { return }
            defer { self.isCopying = false }
            do {
                let result = try await self.pasteCoordinator.paste(entry, imageURL: self.repository.imageURL(for: entry.id), target: target, plainText: plainText || self.alwaysPlainText,
                                                                  closePanel: { [weak self] in self?.onHideForPaste?() })
                if result != .cancelled { self.playFeedback() }
                if let message = result.message { self.message = message }
                self.onPasteFeedback?(result)
            } catch { self.message = error.localizedDescription; self.onPasteFeedback?(.copied(error.localizedDescription)) }
        }
    }

    var pendingTransactions: [Task<HistorySnapshot, Error>] { Array(writes.values) }

    func stopCapture() {
        cloudSync.stop()
        pauseTimer?.invalidate(); pauseTimer = nil
        stopped = true
        searchTask?.cancel(); indexingTask?.cancel()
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

struct ClearHistoryRequest: Identifiable {
    let includeFavorites: Bool
    var id: Bool { includeFavorites }
    var title: String { includeFavorites ? L("清空全部历史？") : L("清空普通历史？") }
    var explanation: String {
        (includeFavorites ? L("所有历史、收藏和分类板中的记录将被删除。原文件不受影响，此操作无法撤销。") : L("未收藏且未固定的历史记录将被删除。收藏、分类板内容和原文件会保留，此操作无法撤销。")) + "\n" + L("已参与同步的记录也会从其他设备删除。")
    }
}

struct TextEditRequest: Identifiable {
    let id = UUID()
    var entryID: UUID?
    var text = ""
}
