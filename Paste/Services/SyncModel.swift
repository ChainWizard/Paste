import Foundation

/// Immutable operations are retried with the same ID. Lamport ordering never depends on device clocks.
struct SyncOperation: Codable, Equatable, Sendable, Identifiable {
    var schema = 1
    var id = UUID()
    var entityID: UUID
    var deviceID: UUID
    var deviceName: String
    var clock: Int64
    var generation: String?
    var fields: Set<String>
    var entry: ClipboardEntry?
    var board: Pinboard?
    var boardOrder: [UUID]?
    var parents: Set<UUID> = []
    var deleted = false
    var boardDeleted = false

    enum CodingKeys: String, CodingKey { case schema, id, entityID, deviceID, deviceName, clock, generation, fields, entry, board, boardOrder, parents, deleted, boardDeleted }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(schema, forKey: .schema); try c.encode(id, forKey: .id); try c.encode(entityID, forKey: .entityID)
        try c.encode(deviceID, forKey: .deviceID); try c.encode(deviceName, forKey: .deviceName); try c.encode(clock, forKey: .clock)
        try c.encodeIfPresent(generation, forKey: .generation); try c.encode(fields.sorted(), forKey: .fields)
        try c.encodeIfPresent(entry, forKey: .entry); try c.encodeIfPresent(board, forKey: .board); try c.encodeIfPresent(boardOrder, forKey: .boardOrder)
        try c.encode(parents.sorted { $0.uuidString < $1.uuidString }, forKey: .parents)
        try c.encode(deleted, forKey: .deleted); try c.encode(boardDeleted, forKey: .boardDeleted)
    }
    static func precedes(_ a: Self, _ b: Self) -> Bool {
        if a.clock != b.clock { return a.clock < b.clock }
        if a.deviceID != b.deviceID { return a.deviceID.uuidString < b.deviceID.uuidString }
        return a.id.uuidString < b.id.uuidString
    }
    func validate() throws {
        guard [1, 2].contains(schema) else { throw SyncFailure.newerVersion }
        guard clock > 0, clock < Int64.max - 1, deviceName.count <= 100,
              fields.count <= 1000, parents.count <= 10000 else { throw SyncFailure.invalidData }
        if let entry {
            guard entry.id == entityID, entry.kind != .files, entry.filePaths.isEmpty,
                  entry.text.utf8.count <= 1_048_576, (entry.richTextData?.count ?? 0) <= 1_048_576,
                  entry.byteCount >= 0, entry.byteCount <= 100_000_000,
                  (entry.customTitle?.count ?? 0) <= 160 else { throw SyncFailure.invalidData }
        }
        if let board {
            guard board.id == entityID, !board.name.isEmpty, board.name.count <= 60,
                  Pinboard.colors.contains(board.color), board.rule?.isValid != false,
                  (board.rule == nil || (schema == 2 && board.order.isEmpty)), Set(board.order).count == board.order.count else { throw SyncFailure.invalidData }
        }
    }
}

struct SyncTransfer: Sendable {
    var operation: SyncOperation
    var image: Data?
}

struct SyncPage: Sendable {
    var changes: [SyncTransfer]
    var token: Data
    var more: Bool
}

struct SyncLedger: Codable, Sendable {
    var deviceID = UUID()
    var deviceName = "Mac"
    var clock: Int64 = 0
    var accountID: String?
    var generation: String?
    var token: Data?
    var autoEnroll = false
    var eligible = Set<UUID>()
    var operations: [UUID: SyncOperation] = [:]
    var pending = Set<UUID>()
    var evicted = Set<UUID>()
    var lastSuccess: Date?
    static let orderID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!

    mutating func append(entity: UUID, fields: Set<String>, entry: ClipboardEntry? = nil,
                         board: Pinboard? = nil, order: [UUID]? = nil, deleted: Bool = false, boardDeleted: Bool = false) {
        clock += 1
        let parents = Set(operations.values.filter { $0.entityID == entity && $0.fields.contains("content") }.map(\.id))
        var payload = entry
        if !fields.contains("content") { payload?.text = ""; payload?.richTextData = nil }
        let op = SyncOperation(schema: board?.rule != nil || fields.contains("rule") ? 2 : 1, entityID: entity, deviceID: deviceID, deviceName: deviceName, clock: clock,
                               generation: generation, fields: fields, entry: payload, board: board,
                               boardOrder: order, parents: parents, deleted: deleted, boardDeleted: boardDeleted)
        operations[op.id] = op; pending.insert(op.id)
    }
    mutating func record(before: [ClipboardEntry], after: [ClipboardEntry], oldBoards: [Pinboard], boards: [Pinboard], explicitDeletes: Set<UUID>) {
        let old = Dictionary(uniqueKeysWithValues: before.map { ($0.id, $0) })
        for entry in after where entry.kind != .files {
            let previous = old[entry.id]
            if previous == nil && autoEnroll { eligible.insert(entry.id) }
            guard eligible.contains(entry.id) else { continue }
            var fields = Set<String>()
            let first = !operations.values.contains { $0.entityID == entry.id && $0.entry != nil }
            if first || previous?.fingerprint != entry.fingerprint { fields.insert("content") }
            if first || previous?.customTitle != entry.customTitle { fields.insert("title") }
            if first || previous?.isFavorite != entry.isFavorite { fields.insert("favorite") }
            if first || previous?.capturedAt != entry.capturedAt || previous?.source != entry.source { fields.insert("capture") }
            let oldPins = Set(previous?.pinboardIDs ?? []), newPins = Set(entry.pinboardIDs ?? [])
            for id in (first ? newPins : oldPins.symmetricDifference(newPins)) { fields.insert("pin:\(id.uuidString)") }
            if !fields.isEmpty { append(entity: entry.id, fields: fields, entry: entry) }
        }
        for id in explicitDeletes where eligible.contains(id) { append(entity: id, fields: [], deleted: true) }
        // Boards carry no clipboard payload. Their metadata is synchronized when auto-enrollment is on,
        // or when the board has already participated in this account's journal.
        for board in boards {
            let previous = oldBoards.first { $0.id == board.id }
            let known = operations.values.contains { $0.entityID == board.id && $0.board != nil }
            let referenced = after.contains { eligible.contains($0.id) && ($0.pinboardIDs ?? []).contains(board.id) }
            guard known || (autoEnroll && (previous == nil || referenced)) else { continue }
            var fields = Set<String>()
            if !known || previous?.name != board.name { fields.insert("name") }
            if !known || previous?.color != board.color { fields.insert("color") }
            if (!known && board.rule != nil) || previous?.rule != board.rule { fields.insert("rule") }
            if !known || previous?.order != board.order { fields.insert("order") }
            if !fields.isEmpty { append(entity: board.id, fields: fields, board: board) }
        }
        for board in oldBoards where !boards.contains(where: { $0.id == board.id }) {
            if operations.values.contains(where: { $0.entityID == board.id && $0.board != nil }) {
                append(entity: board.id, fields: [], boardDeleted: true)
            }
        }
        if oldBoards.map(\.id) != boards.map(\.id),
           autoEnroll || operations.values.contains(where: { $0.board != nil }) {
            append(entity: Self.orderID, fields: ["boardOrder"], order: boards.filter { board in operations.values.contains { $0.board?.id == board.id } }.map(\.id))
        }
    }
    mutating func ingest(_ op: SyncOperation) throws {
        try op.validate()
        guard op.generation == generation else { return }
        if let existing = operations[op.id] {
            guard existing == op else { throw SyncFailure.invalidData }; return
        }
        operations[op.id] = op
        clock = max(clock, op.clock)
        if op.entry != nil { eligible.insert(op.entityID) }
    }
    func contentHeads(for id: UUID) -> [SyncOperation] {
        let versions = operations.values.filter { $0.entityID == id && $0.fields.contains("content") }
        let superseded = versions.reduce(into: Set<UUID>()) { $0.formUnion($1.parents) }
        return versions.filter { !superseded.contains($0.id) }.sorted(by: SyncOperation.precedes)
    }
    var versions: [SyncOperation] {
        operations.values.filter { $0.entry?.kind == .text || $0.entry?.kind == .link }
            .filter { $0.fields.contains("content") }.sorted { SyncOperation.precedes($1, $0) }
    }
    func materialized(local: [ClipboardEntry], localBoards: [Pinboard]) -> (entries: [ClipboardEntry], boards: [Pinboard]) {
        let ordered = operations.values.sorted(by: SyncOperation.precedes)
        let deleted = Set(ordered.filter(\.deleted).map(\.entityID))
        let removedBoards = Set(ordered.filter(\.boardDeleted).map(\.entityID))
        var entries = Dictionary(uniqueKeysWithValues: local.filter { !deleted.contains($0.id) }.map { ($0.id, $0) })
        var boards = Dictionary(uniqueKeysWithValues: localBoards.filter { !removedBoards.contains($0.id) }.map { ($0.id, $0) })
        var order = localBoards.map(\.id)
        for op in ordered {
            if let source = op.entry, !deleted.contains(op.entityID) {
                // The first content operation supplies a complete base; patches merge by field.
                guard let base = entries[op.entityID] ?? ordered.first(where: { $0.entityID == op.entityID && $0.fields.contains("content") })?.entry else { continue }
                var value = base
                if op.fields.contains("content") {
                    value.kind = source.kind; value.text = source.text; value.richTextData = source.richTextData
                    value.fingerprint = source.fingerprint; value.byteCount = source.byteCount
                    value.pixelWidth = source.pixelWidth; value.pixelHeight = source.pixelHeight
                }
                if op.fields.contains("title") { value.customTitle = source.customTitle }
                if op.fields.contains("favorite") { value.isFavorite = source.isFavorite }
                if op.fields.contains("capture") {
                    value.capturedAt = source.capturedAt; value.source = source.source
                    value.originDeviceName = op.deviceName
                }
                var pins = Set(value.pinboardIDs ?? [])
                for field in op.fields where field.hasPrefix("pin:") {
                    guard let id = UUID(uuidString: String(field.dropFirst(4))) else { continue }
                    if (source.pinboardIDs ?? []).contains(id) { pins.insert(id) } else { pins.remove(id) }
                }
                value.pinboardIDs = pins.subtracting(removedBoards).sorted { $0.uuidString < $1.uuidString }
                entries[value.id] = value
            }
            if let source = op.board, !removedBoards.contains(op.entityID) {
                var value = boards[op.entityID] ?? source
                if op.fields.contains("name") { value.name = source.name }
                if op.fields.contains("color") { value.color = source.color }
                if op.fields.contains("rule") { value.rule = source.rule }
                if op.fields.contains("order") { value.order = source.order }
                boards[value.id] = value
            }
            if let value = op.boardOrder { order = value }
        }
        // A record page can arrive before its board page. The journal keeps the relationship;
        // only the current UI projection filters dangling references.
        let boardIDs = Set(boards.values.filter { $0.rule == nil }.map(\.id))
        for id in entries.keys { let pins = entries[id]?.pinboardIDs ?? []; entries[id]?.pinboardIDs = pins.filter { boardIDs.contains($0) } }
        for id in boards.keys {
            let members = Set(entries.values.filter { ($0.pinboardIDs ?? []).contains(id) }.map(\.id))
            let valid = (boards[id]?.order ?? []).filter { members.contains($0) }
            boards[id]?.order = valid + members.subtracting(valid).sorted { $0.uuidString < $1.uuidString }
        }
        let ids = order.filter { boards[$0] != nil } + boards.keys.filter { !order.contains($0) }.sorted { $0.uuidString < $1.uuidString }
        return (entries.values.sorted { $0.capturedAt == $1.capturedAt ? $0.id.uuidString < $1.id.uuidString : $0.capturedAt > $1.capturedAt }, ids.compactMap { boards[$0] })
    }
}

enum SyncFailure: Error, LocalizedError, Equatable {
    case configuration, signedOut, restricted, accountChanged, offline, quota, unavailable, invalidData, newerVersion, cancelled, retry
    var errorDescription: String? {
        switch self {
        case .configuration: L("需要配置 iCloud 容器和开发者签名，本地功能可正常使用。")
        case .signedOut: L("请先在系统设置中登录 iCloud。")
        case .restricted: L("此账户不允许使用 iCloud。")
        case .accountChanged: L("iCloud 账户已变化。旧账户记录和待同步任务已隔离，请确认后使用新账户。")
        case .offline: L("等待网络连接，本地修改已保存。")
        case .quota: L("iCloud 空间不足，请释放空间后重试。")
        case .unavailable: L("iCloud 暂时不可用，将自动重试。")
        case .invalidData: L("同步数据无法验证，已停止本次同步以保护本地记录。")
        case .newerVersion: L("云端数据来自较新版本，请更新 Paste 后继续同步。")
        case .cancelled: L("同步已停止，本地内容保留。")
        case .retry: L("同步未完成，本地修改已保留，请重试。")
        }
    }
}

protocol SyncTransport: Sendable {
    func account() async throws -> String
    func prepare(account: String) async throws -> String
    func fetch(account: String, token: Data?) async throws -> SyncPage
    func send(account: String, changes: [SyncTransfer]) async throws -> Set<UUID>
    func reset(account: String, generation: String) async throws -> String
}
