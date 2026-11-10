import Foundation

/// The actor serializes all decoding and disk operations. Failed commits leave memory and prior history intact.
actor HistoryRepository {
    private struct Archive: Codable {
        var version = 1
        var entries: [ClipboardEntry]
        var policy: HistoryPolicy?
    }
    nonisolated let directory: URL
    nonisolated var assetsDirectory: URL { directory.appendingPathComponent("Images", isDirectory: true) }
    private var archiveURL: URL { directory.appendingPathComponent("history.json") }
    private var entries: [ClipboardEntry] = []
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
            guard archive.version == 1 else { throw HistoryFailure.unsupportedVersion }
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
        entries = archive.entries
        currentPolicy = restoredPolicy
        loaded = true
        do {
            let snapshot = try commit(HistoryRetention.retained(entries, policy: restoredPolicy, now: now))
            cleanOrphanImages()
            return snapshot
        } catch { loaded = false; throw error }
    }

    func insert(_ capture: ClipboardCapture, policy override: HistoryPolicy? = nil, now: Date = Date()) throws -> HistorySnapshot {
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
        var next = entries
        if let index = next.firstIndex(where: { $0.fingerprint == entry.fingerprint }) {
            var existing = next.remove(at: index)
            existing.capturedAt = entry.capturedAt
            existing.source = entry.source
            next.append(existing)
            return try commit(HistoryRetention.retained(next, policy: policy, now: now))
        }
        next.append(entry)
        next = HistoryRetention.retained(next, policy: policy, now: now)
        guard next.contains(where: { $0.id == entry.id }) else { throw HistoryFailure.storageFull }
        do {
            if let image {
                try writeImage(image.original, to: imageURL(for: entry.id))
                try writeImage(image.thumbnail, to: imageURL(for: entry.id, thumbnail: true))
            }
            return try commit(next)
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
        return try commit(HistoryRetention.retained(next, policy: policy, now: Date()))
    }

    func remove(_ id: UUID) throws -> HistorySnapshot { try commit(entries.filter { $0.id != id }) }
    func clear(includeFavorites: Bool) throws -> HistorySnapshot { try commit(includeFavorites ? [] : entries.filter(\.isFavorite)) }
    func enforce(_ override: HistoryPolicy? = nil, now: Date = Date()) throws -> HistorySnapshot {
        let policy = override ?? currentPolicy
        guard loaded else { throw HistoryFailure.notLoaded }
        try policy.validate()
        let next = HistoryRetention.retained(entries, policy: policy, now: now)
        return next == entries ? HistorySnapshot(entries: entries, revision: revision, policy: currentPolicy) : try commit(next)
    }

    func updatePolicy(_ policy: HistoryPolicy, now: Date = Date()) throws -> HistorySnapshot {
        guard loaded else { throw HistoryFailure.notLoaded }
        try policy.validate()
        try HistoryRetention.validateFavorites(entries, policy: policy)
        let next = HistoryRetention.retained(entries, policy: policy, now: now)
        return try commit(next, policy: policy)
    }

    private func commit(_ next: [ClipboardEntry], policy: HistoryPolicy? = nil) throws -> HistorySnapshot {
        guard loaded else { throw HistoryFailure.notLoaded }
        let nextPolicy = policy ?? currentPolicy
        let data = try JSONEncoder().encode(Archive(entries: next, policy: nextPolicy))
        try data.write(to: archiveURL, options: .atomic)
        try? fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: archiveURL.path)
        let surviving = Set(next.map(\.id))
        for entry in entries where entry.kind == .image && !surviving.contains(entry.id) { removeImages(for: entry.id) }
        entries = next
        currentPolicy = nextPolicy
        revision += 1
        return HistorySnapshot(entries: entries, revision: revision, policy: currentPolicy)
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
            if name.hasSuffix(".png"), UUID(uuidString: stem) != nil, !retained.contains(name) { try? fileManager.removeItem(at: url) }
        }
    }
}
