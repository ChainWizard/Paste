import Foundation

/// The actor serializes all decoding and disk operations. Failed commits leave memory and prior history intact.
actor HistoryRepository {
    private struct Archive: Codable {
        var version = 4
        var entries: [ClipboardEntry]
        var policy: HistoryPolicy?
        var pinboards: [Pinboard]?
        var sync: SyncLedger?
    }
    nonisolated let directory: URL
    nonisolated var assetsDirectory: URL { directory.appendingPathComponent("Images", isDirectory: true) }
    private var archiveURL: URL { directory.appendingPathComponent("history.json") }
    private var entries: [ClipboardEntry] = []
    private var pinboards: [Pinboard] = []
    private var sync = SyncLedger()
    private var revision = 0
    private var loaded = false
    private var currentPolicy = HistoryPolicy()
    private let fileManager = FileManager.default

    init(directory: URL) { self.directory = directory }

    nonisolated func imageURL(for id: UUID, thumbnail: Bool = false) -> URL {
        assetsDirectory.appendingPathComponent(id.uuidString + (thumbnail ? ".thumb.png" : ".png"))
    }

    func load(policy: HistoryPolicy, now: Date = Date()) throws -> HistorySnapshot {
        try policy.validate()
        // Do not rewrite or "repair" an archive whose contents cannot be trusted.
        let archive: Archive
        if fileManager.fileExists(atPath: archiveURL.path) {
            archive = try JSONDecoder().decode(Archive.self, from: Data(contentsOf: archiveURL))
            guard [1, 2, 3, 4].contains(archive.version) else { throw HistoryFailure.unsupportedVersion }
            guard Set(archive.entries.map(\.id)).count == archive.entries.count,
                  archive.entries.allSatisfy({ $0.byteCount >= 0 && $0.byteCount <= 100_000_000 }) else {
                throw HistoryFailure.invalidArchive
            }
        } else { archive = Archive(entries: [], policy: nil) }
        let restoredPolicy = archive.policy ?? policy
        try restoredPolicy.validate()
        try fileManager.createDirectory(at: assetsDirectory, withIntermediateDirectories: true)
        try fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        try fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: assetsDirectory.path)
        let restoredBoards = archive.pinboards ?? []
        guard Set(restoredBoards.map(\.id)).count == restoredBoards.count && restoredBoards.allSatisfy({ $0.rule?.isValid != false }) else { throw HistoryFailure.invalidArchive }
        let boardIDs = Set(restoredBoards.filter { $0.rule == nil }.map(\.id))
        guard archive.entries.allSatisfy({ Set($0.pinboardIDs ?? []).isSubset(of: boardIDs) }) else { throw HistoryFailure.invalidArchive }
        guard restoredBoards.allSatisfy({ board in
            let members = Set(archive.entries.filter { ($0.pinboardIDs ?? []).contains(board.id) }.map(\.id))
            return Set(board.order).count == board.order.count && Set(board.order) == members
        }) else { throw HistoryFailure.invalidArchive }
        if archive.version == 1, fileManager.fileExists(atPath: archiveURL.path) {
            let backup = directory.appendingPathComponent("history-v1-backup.json")
            if !fileManager.fileExists(atPath: backup.path) {
                try fileManager.copyItem(at: archiveURL, to: backup)
                try fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: backup.path)
            }
        }
        if archive.version < 3, fileManager.fileExists(atPath: archiveURL.path) {
            let backup = directory.appendingPathComponent("history-before-icloud.json")
            if !fileManager.fileExists(atPath: backup.path) {
                try fileManager.copyItem(at: archiveURL, to: backup)
                try fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: backup.path)
            }
        }
        if archive.version < 4, fileManager.fileExists(atPath: archiveURL.path) {
            let backup = directory.appendingPathComponent("history-before-recognition.json")
            if !fileManager.fileExists(atPath: backup.path) {
                try fileManager.copyItem(at: archiveURL, to: backup)
                try fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: backup.path)
            }
        }
        sync = archive.sync ?? SyncLedger()
        pinboards = restoredBoards
        entries = archive.entries
        currentPolicy = restoredPolicy
        loaded = true
        do {
            let snapshot = try commit(retained(entries, policy: restoredPolicy, now: now))
            cleanOrphanImages()
            return snapshot
        } catch { loaded = false; throw error }
    }

    func insert(_ capture: ClipboardCapture, policy override: HistoryPolicy? = nil, now: Date = Date(), enrollForSync: Bool? = nil) throws -> HistorySnapshot {
        let policy = override ?? currentPolicy
        guard loaded else { throw HistoryFailure.notLoaded }
        try policy.validate()
        var entry: ClipboardEntry
        var image: ImageProcessor.Result?
        switch capture.content {
        case let .text(text):
            let data = Data(text.utf8)
            guard data.count <= 1_048_576 else { throw HistoryFailure.contentTooLarge }
            let kind = ClipboardEntry.textKind(text)
            entry = ClipboardEntry(kind: kind, text: text, capturedAt: capture.date, source: capture.source,
                                   fingerprint: ClipboardEntry.digest(kind: kind, data: data), byteCount: data.count)
        case let .files(paths):
            let data = try JSONEncoder().encode(paths)
            guard paths.count <= 1000, data.count <= 1_048_576 else { throw HistoryFailure.contentTooLarge }
            entry = ClipboardEntry(kind: .files, filePaths: paths, capturedAt: capture.date, source: capture.source,
                                   fingerprint: ClipboardEntry.digest(kind: .files, data: data), byteCount: data.count)
        case let .image(data):
            let result = try ImageProcessor.process(data)
            image = result
            entry = ClipboardEntry(kind: .image, capturedAt: capture.date, source: capture.source,
                                   fingerprint: ClipboardEntry.digest(kind: .image, data: result.original),
                                   byteCount: result.original.count + result.thumbnail.count,
                                   pixelWidth: result.width, pixelHeight: result.height)
        }
        if [.text, .link].contains(entry.kind), let rtf = capture.richTextData {
            guard rtf.count <= 1_048_576 else { throw HistoryFailure.contentTooLarge }
            entry.richTextData = rtf
            entry.byteCount += rtf.count
            var content = Data(entry.text.utf8); content.append(0); content.append(rtf)
            entry.fingerprint = ClipboardEntry.digest(kind: entry.kind, data: content)
        }
        var next = entries
        if let index = next.firstIndex(where: { $0.fingerprint == entry.fingerprint }) {
            var existing = next.remove(at: index)
            existing.capturedAt = entry.capturedAt
            existing.source = entry.source
            next.append(existing)
            return try commit(retained(next, policy: policy, now: now), enrollForSync: enrollForSync)
        }
        next.append(entry)
        next = retained(next, policy: policy, now: now)
        guard next.contains(where: { $0.id == entry.id }) else { throw HistoryFailure.storageFull }
        do {
            if let image {
                try writeImage(image.original, to: imageURL(for: entry.id))
                try writeImage(image.thumbnail, to: imageURL(for: entry.id, thumbnail: true))
            }
            return try commit(next, enrollForSync: enrollForSync)
        } catch {
            if image != nil { removeImages(for: entry.id) }
            throw error
        }
    }

    func toggleFavorite(_ id: UUID, policy override: HistoryPolicy? = nil) throws -> HistorySnapshot {
        let policy = override ?? currentPolicy
        try policy.validate()
        var next = entries
        if let index = next.firstIndex(where: { $0.id == id }) { next[index].isFavorite.toggle() }
        // Capture the unfavorite before retention can evict an expired item. Keep its
        // payload until that change is acknowledged, including images.
        var ledger = sync
        ledger.record(before: entries, after: next, oldBoards: pinboards, boards: pinboards, explicitDeletes: [])
        let visible = retained(next, policy: policy, now: Date(), pendingLedger: ledger)
        ledger.evicted.formUnion(Set(next.map(\.id)).subtracting(visible.map(\.id)))
        return try commit(visible, ledger: ledger)
    }

    func remove(_ id: UUID) throws -> HistorySnapshot { try commit(entries.filter { $0.id != id }, explicitDeletes: [id]) }
    func clear(includeFavorites: Bool) throws -> HistorySnapshot {
        let removed = entries.filter { includeFavorites || !$0.isProtected }
        return try commit(entries.filter { !removed.contains($0) }, explicitDeletes: Set(removed.map(\.id)))
    }
    func enforce(_ override: HistoryPolicy? = nil, now: Date = Date()) throws -> HistorySnapshot {
        let policy = override ?? currentPolicy
        guard loaded else { throw HistoryFailure.notLoaded }
        try policy.validate()
        let next = retained(entries, policy: policy, now: now)
        return next == entries ? HistorySnapshot(entries: entries, revision: revision, policy: currentPolicy, pinboards: pinboards) : try commit(next)
    }

    func updatePolicy(_ policy: HistoryPolicy, now: Date = Date()) throws -> HistorySnapshot {
        guard loaded else { throw HistoryFailure.notLoaded }
        try policy.validate()
        try HistoryRetention.validateFavorites(entries, policy: policy)
        let next = retained(entries, policy: policy, now: now)
        return try commit(next, policy: policy)
    }

    func savePinboard(_ board: Pinboard) throws -> HistorySnapshot {
        var value = board
        value.name = String(board.name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60))
        guard !value.name.isEmpty, Pinboard.colors.contains(value.color), value.rule?.isValid != false else { throw HistoryFailure.invalidArchive }
        if let old = pinboards.first(where: { $0.id == value.id }), (old.rule == nil) != (value.rule == nil) { throw HistoryFailure.invalidArchive }
        if value.rule != nil { value.order = [] }
        var next = pinboards
        if let index = next.firstIndex(where: { $0.id == value.id }) { value.order = next[index].order; next[index] = value }
        else { next.append(value) }
        return try commit(entries, boards: next)
    }

    func removePinboard(_ id: UUID) throws -> HistorySnapshot {
        let next = entries.map { entry in
            var value = entry; value.pinboardIDs?.removeAll { $0 == id }; return value
        }
        // Removing a board preserves its contents in history until normal retention runs.
        return try commit(next, boards: pinboards.filter { $0.id != id })
    }

    func movePinboard(_ id: UUID, by offset: Int) throws -> HistorySnapshot {
        var next = pinboards
        if let index = next.firstIndex(where: { $0.id == id }) {
            let item = next.remove(at: index)
            next.insert(item, at: max(0, min(next.count, index + offset)))
        }
        return try commit(entries, boards: next)
    }

    func movePinboard(_ id: UUID, relativeTo targetID: UUID, after: Bool) throws -> HistorySnapshot {
        var next = pinboards
        if id != targetID, let source = next.firstIndex(where: { $0.id == id }), next.contains(where: { $0.id == targetID }) {
            let board = next.remove(at: source)
            let target = next.firstIndex(where: { $0.id == targetID })!
            next.insert(board, at: target + (after ? 1 : 0))
        }
        guard next != pinboards else { return HistorySnapshot(entries: entries, revision: revision, policy: currentPolicy, pinboards: pinboards) }
        return try commit(entries, boards: next)
    }

    func pin(_ id: UUID, to boardID: UUID, before: UUID? = nil, remove: Bool = false) throws -> HistorySnapshot {
        guard let boardIndex = pinboards.firstIndex(where: { $0.id == boardID && $0.rule == nil }),
              let entryIndex = entries.firstIndex(where: { $0.id == id }) else { throw HistoryFailure.invalidArchive }
        var next = entries, boards = pinboards
        var ids = next[entryIndex].pinboardIDs ?? []
        ids.removeAll { $0 == boardID }
        boards[boardIndex].order.removeAll { $0 == id }
        if !remove {
            ids.append(boardID)
            let position = before.flatMap { boards[boardIndex].order.firstIndex(of: $0) } ?? boards[boardIndex].order.count
            boards[boardIndex].order.insert(id, at: position)
        }
        next[entryIndex].pinboardIDs = ids
        return try commit(next, boards: boards)
    }

    func rename(_ id: UUID, title: String) throws -> HistorySnapshot {
        var next = entries
        if let index = next.firstIndex(where: { $0.id == id }) {
            next[index].customTitle = String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(160))
        }
        return try commit(next)
    }

    func editText(_ id: UUID, text: String) throws -> HistorySnapshot {
        guard let index = entries.firstIndex(where: { $0.id == id }), [.text, .link].contains(entries[index].kind) else { throw HistoryFailure.invalidArchive }
        let data = Data(text.utf8)
        guard !text.isEmpty, data.count <= 1_048_576 else { throw HistoryFailure.contentTooLarge }
        var next = entries
        next[index].richTextData = nil
        next[index].text = text
        next[index].kind = ClipboardEntry.textKind(text)
        next[index].byteCount = data.count
        next[index].fingerprint = ClipboardEntry.digest(kind: next[index].kind, data: data)
        try HistoryRetention.validateFavorites(next, policy: currentPolicy)
        let retained = retained(next, policy: currentPolicy, now: .now)
        guard retained.contains(where: { $0.id == id }) else { throw HistoryFailure.storageFull }
        return try commit(retained)
    }

    private func commit(_ next: [ClipboardEntry], policy: HistoryPolicy? = nil, boards: [Pinboard]? = nil, explicitDeletes: Set<UUID> = [], ledger: SyncLedger? = nil, enrollForSync: Bool? = nil) throws -> HistorySnapshot {
        guard loaded else { throw HistoryFailure.notLoaded }
        let nextPolicy = policy ?? currentPolicy
        let survivingIDs = Set(next.map(\.id))
        let nextBoards = (boards ?? pinboards).map { board in
            var clean = board
            clean.order = board.order.filter { survivingIDs.contains($0) }
            return clean
        }
        var nextSync = ledger ?? sync
        if ledger == nil {
            let originalEnrollment = nextSync.autoEnroll
            nextSync.autoEnroll = enrollForSync ?? originalEnrollment
            nextSync.record(before: entries, after: next, oldBoards: pinboards, boards: nextBoards, explicitDeletes: explicitDeletes)
            nextSync.autoEnroll = originalEnrollment
            let removed = Set(entries.map(\.id)).subtracting(next.map(\.id)).subtracting(explicitDeletes)
            nextSync.evicted.formUnion(removed)
        }
        let data = try JSONEncoder().encode(Archive(entries: next, policy: nextPolicy, pinboards: nextBoards, sync: nextSync))
        try data.write(to: archiveURL, options: .atomic)
        try? fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: archiveURL.path)
        sync = nextSync
        let surviving = Set(next.map(\.id))
        for entry in entries where entry.kind == .image && !surviving.contains(entry.id) && !pendingImageIDs.contains(entry.id) { removeImages(for: entry.id) }
        entries = next
        pinboards = nextBoards
        currentPolicy = nextPolicy
        revision += 1
        return HistorySnapshot(entries: entries, revision: revision, policy: currentPolicy, pinboards: pinboards)
    }

    // Outbox, change token and materialized history share one atomic archive commit.
    func syncLedger() throws -> SyncLedger {
        guard loaded else { throw HistoryFailure.notLoaded }; return sync
    }
    func resetSyncToken() throws -> HistorySnapshot {
        var next = sync; next.token = nil; return try commit(entries, ledger: next)
    }
    func configureSync(enabled: Bool, deviceName: String) throws -> HistorySnapshot {
        var next = sync; next.autoEnroll = enabled; next.deviceName = String(deviceName.prefix(60))
        if next.deviceName.isEmpty { next.deviceName = "Mac" }
        return try commit(entries, ledger: next)
    }
    func bindSyncAccount(_ account: String, generation: String) throws -> HistorySnapshot {
        if let bound = sync.accountID, bound != account { throw SyncFailure.accountChanged }
        var next = sync
        next.accountID = account
        var values = entries
        var boards = pinboards
        if let previous = next.generation, previous != generation {
            // Cloud reset wins over all work created in the old generation, including offline edits.
            values.removeAll { next.eligible.contains($0.id) }
            let syncedBoards = Set(next.operations.values.compactMap { $0.board?.id })
            boards.removeAll { syncedBoards.contains($0.id) }
            values = values.map { value in var item = value; item.pinboardIDs?.removeAll { syncedBoards.contains($0) }; return item }
            next.operations = [:]; next.pending = []; next.eligible = []; next.evicted = []; next.token = nil; next.lastSuccess = nil
        }
        next.generation = generation
        for id in next.pending where next.operations[id]?.generation == nil { next.operations[id]?.generation = generation }
        return try commit(values, boards: boards, ledger: next)
    }
    func detachSyncAccount() throws -> HistorySnapshot {
        guard loaded else { throw HistoryFailure.notLoaded }
        // Keep the previous account's durable journal for recovery, never upload it to a new account.
        if sync.accountID != nil {
            let backup = directory.appendingPathComponent("SyncAccountBackup-\(UUID().uuidString).json")
            try JSONEncoder().encode(sync).write(to: backup, options: .atomic)
            try fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: backup.path)
        }
        var next = SyncLedger(); next.deviceID = sync.deviceID; next.deviceName = sync.deviceName; next.autoEnroll = sync.autoEnroll
        return try commit(entries, ledger: next)
    }
    func enrollExisting() throws -> HistorySnapshot {
        var next = sync
        next.eligible.formUnion(entries.filter { $0.kind != .files }.map(\.id))
        next.record(before: entries, after: entries, oldBoards: [], boards: pinboards, explicitDeletes: [])
        return try commit(entries, ledger: next)
    }
    func restoreSyncVersion(_ id: UUID) throws -> HistorySnapshot {
        guard var entry = sync.operations[id]?.entry, [.text, .link].contains(entry.kind) else { throw SyncFailure.invalidData }
        entry.id = UUID(); entry.capturedAt = .now; entry.pinboardIDs = []; entry.isFavorite = false
        entry.originDeviceName = sync.deviceName
        let values = retained(entries + [entry], policy: currentPolicy, now: .now)
        guard values.contains(where: { $0.id == entry.id }) else { throw HistoryFailure.storageFull }
        return try commit(values)
    }
    func syncPending(account: String, generation: String, limit: Int = 10) throws -> [SyncTransfer] {
        try checkSyncIdentity(account, generation)
        return try sync.pending.compactMap { sync.operations[$0] }.sorted(by: SyncOperation.precedes).prefix(limit).map { operation in
            var image: Data?
            if operation.entry?.kind == .image {
                image = try Data(contentsOf: imageURL(for: operation.entityID))
            }
            return SyncTransfer(operation: operation, image: image)
        }
    }
    func applySyncPage(_ page: SyncPage, account: String, generation: String) throws -> HistorySnapshot {
        try checkSyncIdentity(account, generation)
        var next = sync
        for transfer in page.changes where transfer.operation.generation == generation {
            let op = transfer.operation
            try next.ingest(op)
            next.evicted.remove(op.entityID)
            if op.entry?.kind == .image {
                guard let data = transfer.image else { throw SyncFailure.invalidData }
                let image = try ImageProcessor.process(data)
                guard ClipboardEntry.digest(kind: .image, data: data) == op.entry?.fingerprint, image.width == op.entry?.pixelWidth, image.height == op.entry?.pixelHeight else { throw SyncFailure.invalidData }
                try writeImage(data, to: imageURL(for: op.entityID))
                try writeImage(image.thumbnail, to: imageURL(for: op.entityID, thumbnail: true))
            }
        }
        let merged = next.materialized(local: entries, localBoards: pinboards)
        next.token = page.token
        let candidates = merged.entries.filter { !next.evicted.contains($0.id) }
        let visible = retained(candidates, policy: currentPolicy, now: .now)
        next.evicted.formUnion(Set(candidates.map(\.id)).subtracting(visible.map(\.id)))
        let snapshot = try commit(visible, boards: merged.boards, ledger: next)
        cleanOrphanImages()
        return snapshot
    }
    func acknowledgeSync(_ ids: Set<UUID>, account: String, generation: String) throws -> HistorySnapshot {
        try checkSyncIdentity(account, generation)
        var next = sync; next.pending.subtract(ids)
        let snapshot = try commit(entries, ledger: next); cleanOrphanImages(); return snapshot
    }
    func finishSync(account: String, generation: String) throws -> HistorySnapshot {
        try checkSyncIdentity(account, generation)
        var next = sync
        guard next.pending.isEmpty else { throw SyncFailure.retry }
        next.lastSuccess = .now
        return try commit(entries, ledger: next)
    }
    private func checkSyncIdentity(_ account: String, _ generation: String) throws {
        guard loaded else { throw HistoryFailure.notLoaded }
        guard sync.accountID == account, sync.generation == generation else { throw SyncFailure.accountChanged }
    }
    private var pendingImageIDs: Set<UUID> {
        Set(sync.pending.compactMap { sync.operations[$0] }.filter { $0.entry?.kind == .image }.map(\.entityID))
    }
    private func retained(_ values: [ClipboardEntry], policy: HistoryPolicy, now: Date, pendingLedger: SyncLedger? = nil) -> [ClipboardEntry] {
        let journal = pendingLedger ?? sync
        let unsent = Set(journal.pending.compactMap { journal.operations[$0]?.entry?.id })
        let original = Dictionary(uniqueKeysWithValues: values.map { ($0.id, $0) })
        let protected = values.map { item in var copy = item; if unsent.contains(item.id) { copy.isFavorite = true }; return copy }
        return HistoryRetention.retained(protected, policy: policy, now: now).compactMap { original[$0.id] }
    }

    private func writeImage(_ data: Data, to url: URL) throws {
        try data.write(to: url, options: .atomic)
        try? fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    private func removeImages(for id: UUID) {
        try? fileManager.removeItem(at: imageURL(for: id))
        try? fileManager.removeItem(at: imageURL(for: id, thumbnail: true))
    }

    private func cleanOrphanImages() {
        let retained = Set(entries.filter { $0.kind == .image }.flatMap { [imageURL(for: $0.id).lastPathComponent, imageURL(for: $0.id, thumbnail: true).lastPathComponent] })
        for url in (try? fileManager.contentsOfDirectory(at: assetsDirectory, includingPropertiesForKeys: nil)) ?? [] {
            let name = url.lastPathComponent
            let stem = name.replacingOccurrences(of: ".thumb.png", with: "").replacingOccurrences(of: ".png", with: "")
            if name.hasSuffix(".png"), UUID(uuidString: stem) != nil, !retained.contains(name), !pendingImageIDs.contains(where: { $0.uuidString == stem }) { try? fileManager.removeItem(at: url) }
        }
    }
}
