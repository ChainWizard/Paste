import Foundation
@preconcurrency import CloudKit
import CryptoKit
import Security

/// Private database only. Immutable operation IDs make partial-success retries idempotent.
actor CloudKitTransport: SyncTransport {
    private let container: CKContainer
    private let containerID: String
    private var database: CKDatabase { container.privateCloudDatabase }
    private let metadataName = "generation"

    nonisolated static func configuredContainer() -> String? {
        guard let id = Bundle.main.object(forInfoDictionaryKey: "PasteCloudKitContainerIdentifier") as? String,
              id.hasPrefix("iCloud."), !id.contains("$("),
              let task = SecTaskCreateFromSelf(nil),
              let containers = SecTaskCopyValueForEntitlement(task, "com.apple.developer.icloud-container-identifiers" as CFString, nil) as? [String],
              containers.contains(id),
              let services = SecTaskCopyValueForEntitlement(task, "com.apple.developer.icloud-services" as CFString, nil) as? [String],
              services.contains("CloudKit") else { return nil }
        return id
    }
    init(containerID: String) { self.containerID = containerID; container = CKContainer(identifier: containerID) }
    func account() async throws -> String {
        switch try await container.accountStatus() {
        case .available: break
        case .noAccount: throw SyncFailure.signedOut
        case .restricted: throw SyncFailure.restricted
        default: throw SyncFailure.unavailable
        }
        let id = try await container.userRecordID().recordName
        return SHA256.hash(data: Data((containerID + ":" + id).utf8)).map { String(format: "%02x", $0) }.joined()
    }
    private func zone(_ account: String) -> CKRecordZone.ID { .init(zoneName: "Paste-v1-" + account, ownerName: CKCurrentUserDefaultName) }
    private func check(_ expected: String) async throws {
        try Task.checkCancellation()
        guard try await account() == expected else { throw SyncFailure.accountChanged }
    }
    func prepare(account expected: String) async throws -> String {
        try await check(expected)
        _ = try await database.save(CKRecordZone(zoneID: zone(expected)))
        try await check(expected)
        let id = CKRecord.ID(recordName: metadataName, zoneID: zone(expected))
        do {
            var record = try await database.record(for: id)
            guard let generation = record["value"] as? String else { throw SyncFailure.invalidData }
            if record["cleanup"] as? Int == 1 {
                try await cleanOldGenerations(account: expected, keeping: generation)
                record["cleanup"] = 0 as CKRecordValue
                record = try await database.save(record)
            }
            return generation
        } catch let error as CKError where error.code == .unknownItem {
            let record = CKRecord(recordType: "PasteGeneration", recordID: id)
            let generation = UUID().uuidString
            record["value"] = generation as CKRecordValue
            do { _ = try await database.save(record); return generation }
            catch let error as CKError where error.code == .serverRecordChanged {
                guard let current = error.serverRecord?["value"] as? String else { throw SyncFailure.retry }
                return current
            }
        }
    }
    func fetch(account expected: String, token: Data?) async throws -> SyncPage {
        try await check(expected)
        let cursor = try token.flatMap { try NSKeyedUnarchiver.unarchivedObject(ofClass: CKServerChangeToken.self, from: $0) }
        let metadata = try await database.record(for: .init(recordName: metadataName, zoneID: zone(expected)))
        guard let generation = metadata["value"] as? String else { throw SyncFailure.invalidData }
        let page = try await database.recordZoneChanges(inZoneWith: zone(expected), since: cursor, resultsLimit: 10)
        try await check(expected)
        var changes: [SyncTransfer] = []
        for (_, result) in page.modificationResultsByID {
            let record = try result.get().record
            if record.recordID.recordName == metadataName { continue }
            if let old = record["generation"] as? String, old != generation {
                let latest = try await database.record(for: .init(recordName: metadataName, zoneID: zone(expected)))
                guard latest["value"] as? String == generation else { throw SyncFailure.retry }
                let deleted = try await database.modifyRecords(saving: [], deleting: [record.recordID], atomically: false)
                for outcome in deleted.deleteResults.values { try outcome.get() }
                continue
            }
            guard record.recordType == "PasteOperation", [1, 2].contains(record["schema"] as? Int ?? 0) else { throw SyncFailure.newerVersion }
            guard let asset = record["payload"] as? CKAsset, let url = asset.fileURL else { throw SyncFailure.invalidData }
            let data = try readAsset(url, maximum: 12 * 1_048_576)
            guard let hash = record["digest"] as? String, Self.digest(data) == hash else { throw SyncFailure.invalidData }
            let op = try JSONDecoder().decode(SyncOperation.self, from: data)
            try op.validate()
            guard op.generation == generation, record["generation"] as? String == generation,
                  op.generation.map({ $0 + "_" + op.id.uuidString }) == record.recordID.recordName else { throw SyncFailure.invalidData }
            let image = try (record["image"] as? CKAsset)?.fileURL.map { try readAsset($0, maximum: 24 * 1_048_576) }
            changes.append(SyncTransfer(operation: op, image: image))
        }
        // App clients never delete individual journal records. A console deletion must not silently
        // advance past missing history; a new generation is required to reset the journal.
        if page.deletions.contains(where: { $0.recordID.recordName.hasPrefix(generation + "_") }) { throw SyncFailure.invalidData }
        return SyncPage(changes: changes, token: try NSKeyedArchiver.archivedData(withRootObject: page.changeToken, requiringSecureCoding: true), more: page.moreComing)
    }
    private func readAsset(_ url: URL, maximum: Int) throws -> Data {
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? maximum + 1
        guard size <= maximum else { throw SyncFailure.invalidData }
        return try Data(contentsOf: url)
    }
    func send(account expected: String, changes: [SyncTransfer]) async throws -> Set<UUID> {
        try await check(expected)
        let current = try await database.record(for: .init(recordName: metadataName, zoneID: zone(expected)))
        guard let generation = current["value"] as? String, changes.allSatisfy({ $0.operation.generation == generation }) else { throw SyncFailure.retry }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("PasteCloud-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: directory) }
        let encoder = JSONEncoder(); encoder.outputFormatting = .sortedKeys
        var digests: [String: String] = [:]
        let records = try changes.map { transfer in
            let operation = transfer.operation
            try operation.validate()
            let data = try encoder.encode(operation)
            let payload = directory.appendingPathComponent(operation.id.uuidString + ".json")
            try data.write(to: payload, options: .atomic)
            let record = CKRecord(recordType: "PasteOperation", recordID: .init(recordName: generation + "_" + operation.id.uuidString, zoneID: zone(expected)))
            record["schema"] = operation.schema as CKRecordValue
            record["generation"] = generation as CKRecordValue
            record["payload"] = CKAsset(fileURL: payload)
            let hash = Self.digest(data); record["digest"] = hash as CKRecordValue; digests[record.recordID.recordName] = hash
            if let image = transfer.image {
                let url = directory.appendingPathComponent(operation.id.uuidString + ".png")
                try image.write(to: url, options: .atomic)
                record["image"] = CKAsset(fileURL: url)
            }
            return record
        }
        let result = try await database.modifyRecords(saving: records, deleting: [], savePolicy: .ifServerRecordUnchanged, atomically: false)
        try await check(expected)
        var saved = Set<UUID>()
        for (id, outcome) in result.saveResults {
            switch outcome {
            case .success:
                if let value = UUID(uuidString: String(id.recordName.suffix(36))) { saved.insert(value) }
            case .failure(let error):
                if let cloud = error as? CKError, cloud.code == .serverRecordChanged,
                   cloud.serverRecord?["digest"] as? String == digests[id.recordName], let value = UUID(uuidString: String(id.recordName.suffix(36))) {
                    saved.insert(value)
                }
            }
        }
        // Acknowledge successful records before retrying the remainder.
        if saved.isEmpty, let failure = result.saveResults.values.compactMap({ if case .failure(let error) = $0 { return error }; return nil }).first { throw failure }
        return saved
    }
    func reset(account expected: String, generation: String) async throws -> String {
        try await check(expected)
        let record = try await database.record(for: .init(recordName: metadataName, zoneID: zone(expected)))
        guard record["value"] as? String == generation else { throw SyncFailure.retry }
        let next = UUID().uuidString
        record["value"] = next as CKRecordValue
        record["cleanup"] = 1 as CKRecordValue
        var saved = try await database.save(record)
        try await cleanOldGenerations(account: expected, keeping: next)
        saved["cleanup"] = 0 as CKRecordValue
        saved = try await database.save(saved)
        try await check(expected)
        return next
    }
    private func cleanOldGenerations(account: String, keeping generation: String) async throws {
        var token: CKServerChangeToken?
        while true {
            try await check(account)
            let page = try await database.recordZoneChanges(inZoneWith: zone(account), since: token, desiredKeys: ["generation"], resultsLimit: 100)
            let ids = try page.modificationResultsByID.values.compactMap { result -> CKRecord.ID? in
                let record = try result.get().record
                return record.recordType == "PasteOperation" && record["generation"] as? String != generation ? record.recordID : nil
            }
            if !ids.isEmpty {
                let latest = try await database.record(for: .init(recordName: metadataName, zoneID: zone(account)))
                guard latest["value"] as? String == generation else { throw SyncFailure.retry }
                let result = try await database.modifyRecords(saving: [], deleting: ids, atomically: false)
                for outcome in result.deleteResults.values { try outcome.get() }
            }
            token = page.changeToken
            if !page.moreComing { break }
        }
    }
    private static func digest(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
}
