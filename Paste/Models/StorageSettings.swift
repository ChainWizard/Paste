import Foundation

struct StorageSettingsDraft {
    var retentionDays: String
    var commandRetentionDays: String
    var maximumItems: String
    var maximumMegabytes: String
    init(policy: HistoryPolicy) {
        commandRetentionDays = L10n.number(policy.commandRetentionDays)
        retentionDays = L10n.number(policy.retentionDays)
        maximumItems = L10n.number(policy.maximumItems)
        maximumMegabytes = L10n.number(max(1, (policy.maximumBytes + 1_048_575) / 1_048_576))
    }
    func validated() throws -> HistoryPolicy {
        guard let days = L10n.integer(retentionDays),
              let commandDays = L10n.integer(commandRetentionDays),
              let items = L10n.integer(maximumItems),
              let megabytes = L10n.integer(maximumMegabytes),
              (1...476_837).contains(megabytes) else { throw HistoryFailure.invalidPolicy }
        let policy = HistoryPolicy(retentionDays: days, commandRetentionDays: commandDays, maximumItems: items, maximumBytes: megabytes * 1_048_576)
        try policy.validate()
        return policy
    }
}

struct PolicyChangeRequest: Identifiable {
    let id = UUID()
    let policy: HistoryPolicy
    let removalCount: Int
}

enum HistoryRetention {
    static func retained(_ input: [ClipboardEntry], policy: HistoryPolicy, now: Date) -> [ClipboardEntry] {
        let cutoff = now.addingTimeInterval(-Double(policy.retentionDays) * 86400)
        let commandCutoff = now.addingTimeInterval(-Double(policy.commandRetentionDays) * 86400)
        var next = input.filter { entry in
            if entry.isProtected { return true }
            let keep = policy.retentionDays == 0 || entry.capturedAt >= cutoff
            let keepCommand = policy.commandRetentionDays == 0 || entry.capturedAt >= commandCutoff
            // Only classify when the two deadlines give different answers.
            guard keep != keepCommand, entry.kind == .text else { return keep }
            return CommandDetector.tool(in: entry.text) == nil ? keep : keepCommand
        }.sorted { $0.capturedAt == $1.capturedAt ? $0.id.uuidString < $1.id.uuidString : $0.capturedAt > $1.capturedAt }
        var bytes = next.reduce(Int64(0)) { $0 + Int64($1.byteCount) }
        // Mark removals first; removing many array elements one by one is quadratic.
        var removals = Set<UUID>()
        for entry in next.reversed() where !entry.isProtected {
            if next.count - removals.count <= policy.maximumItems && bytes <= Int64(policy.maximumBytes) { break }
            removals.insert(entry.id); bytes -= Int64(entry.byteCount)
        }
        next.removeAll { removals.contains($0.id) }
        return next
    }
    static func validateFavorites(_ entries: [ClipboardEntry], policy: HistoryPolicy) throws {
        let favorites = entries.filter(\.isFavorite)
        guard favorites.count <= policy.maximumItems,
              favorites.reduce(Int64(0), { $0 + Int64($1.byteCount) }) <= Int64(policy.maximumBytes) else {
            throw HistoryFailure.favoritesExceedPolicy
        }
    }
}
