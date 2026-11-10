import AppKit
import Darwin

@MainActor
enum NativePerformanceTest {
    private struct FixtureArchive: Encodable {
        let version = 1
        let entries: [ClipboardEntry]
        let policy: HistoryPolicy
    }
    private struct Sample: Codable {
        let name: String
        let entries: Int
        let payloadBytes: Int
        let loadMilliseconds: Double
        let indexBuildMilliseconds: Double
        let writeMedianMilliseconds: Double
        let writeP95Milliseconds: Double
        let searchMedianMilliseconds: Double
        let searchP95Milliseconds: Double
    }
    private static func milliseconds(_ start: ContinuousClock.Instant) -> Double {
        let duration = start.duration(to: .now).components
        return Double(duration.seconds) * 1000 + Double(duration.attoseconds) / 1e15
    }
    private static func percentile(_ values: [Double], fraction: Double) -> Double {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        return sorted[min(sorted.count - 1, Int(ceil(Double(sorted.count) * fraction)) - 1)]
    }
    nonisolated private static func fixture(count: Int, bytes: Int) -> [ClipboardEntry] {
        let body = String(repeating: "abcdefghijklmnopqrstuvwxyz", count: bytes / 26 + 1)
        return (0..<count).map { index in
            let text = "记录 \(index)\n" + String(body.prefix(bytes)) + "\nneedle-\(index)"
            return ClipboardEntry(kind: .text, text: text, capturedAt: Date(timeIntervalSinceNow: -Double(count - index)),
                                  source: CaptureSource(name: "性能样例", bundleID: "test.performance"), fingerprint: "fixture-\(index)", byteCount: text.utf8.count)
        }
    }
    private static func seed(_ entries: [ClipboardEntry], at directory: URL, policy: HistoryPolicy) async throws {
        try await Task.detached {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try JSONEncoder().encode(FixtureArchive(entries: entries, policy: policy)).write(to: directory.appendingPathComponent("history.json"), options: .atomic)
        }.value
    }

    private static func residentBytes() -> UInt64? {
        var info = proc_taskinfo()
        let size = Int32(MemoryLayout<proc_taskinfo>.size)
        let result = withUnsafeMutablePointer(to: &info) { proc_pidinfo(getpid(), PROC_PIDTASKINFO, 0, $0, size) }
        return result == size ? info.pti_resident_size : nil
    }

    static func run(directory: URL, output: URL) async throws {
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let initialMemory = residentBytes()
        let board = NSPasteboard(name: .init("PasteIdlePerformance-\(UUID())"))
        defer { board.releaseGlobally() }
        let monitor = ClipboardMonitor(pasteboard: board, onCapture: { _ in }, onError: { _ in })
        monitor.start()

        var before = rusage(), after = rusage()
        getrusage(RUSAGE_SELF, &before)
        let idleStart = ContinuousClock.now
        try await Task.sleep(for: .seconds(5))
        getrusage(RUSAGE_SELF, &after)
        let idleSeconds = milliseconds(idleStart) / 1000
        func cpu(_ usage: rusage) -> Double {
            Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec) + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e6
        }
        let idleMemory = residentBytes()
        monitor.stop()
        var samples: [Sample] = []
        var mainLoopDelays: [Double] = []
        let heartbeat = Task { @MainActor in
            while !Task.isCancelled {
                let before = ContinuousClock.now
                try? await Task.sleep(for: .milliseconds(25))
                if !Task.isCancelled { mainLoopDelays.append(max(0, milliseconds(before) - 25)) }
            }
        }
        defer { heartbeat.cancel() }
        for (name, count, bytes) in [("typical-1000", 1000, 4096), ("many-10000", 10000, 1024), ("long-1000", 1000, 65536)] {
            print("Benchmarking \(name)"); fflush(stdout)
            let entries = await Task.detached { fixture(count: count, bytes: bytes) }.value
            let folder = directory.appendingPathComponent(name)
            let policy = HistoryPolicy(maximumItems: count)
            try await seed(entries, at: folder, policy: policy)
            let repository = HistoryRepository(directory: folder)
            let loadStart = ContinuousClock.now
            _ = try await repository.load(policy: policy)
            let loadTime = milliseconds(loadStart)
            var writes: [Double] = [], searches: [Double] = []
            for index in 0..<10 {
                let start = ContinuousClock.now
                _ = try await repository.insert(ClipboardCapture(content: .text("连续复制 \(index)"), source: CaptureSource(name: "性能样例", bundleID: nil)))
                writes.append(milliseconds(start))
            }
            let searchIndex = HistorySearchIndex()
            let indexStart = ContinuousClock.now
            try await searchIndex.prepare(entries)
            let indexTime = milliseconds(indexStart)
            for index in 0..<6 {
                let start = ContinuousClock.now
                let result = try await searchIndex.filter(entries, order: nil, query: index.isMultiple(of: 2) ? "needle-\(count - 1)" : "不存在的搜索词", favoritesOnly: false, kind: "全部")
                if index.isMultiple(of: 2), result.count != 1 { throw CocoaError(.validationMissingMandatoryProperty) }
                searches.append(milliseconds(start))
            }
            samples.append(Sample(name: name, entries: count, payloadBytes: entries.reduce(0) { $0 + $1.byteCount },
                                  loadMilliseconds: loadTime, indexBuildMilliseconds: indexTime, writeMedianMilliseconds: percentile(writes, fraction: 0.5),
                                  writeP95Milliseconds: percentile(writes, fraction: 0.95), searchMedianMilliseconds: percentile(searches, fraction: 0.5),
                                  searchP95Milliseconds: percentile(searches, fraction: 0.95)))
        }
        let domain = "PastePerformance.\(UUID())"
        let preferences = UserDefaults(suiteName: domain)!
        defer { UserDefaults.standard.removePersistentDomain(forName: domain) }
        let appState = AppState(directory: directory.appendingPathComponent("app-state"), observesClipboard: false, defaults: preferences, allowsSystemChanges: false)
        appState.start(); await appState.waitForPendingOperations()
        let burstStart = ContinuousClock.now
        for index in 0..<100 {
            appState.receive(ClipboardCapture(content: .text("连续采集测试 \(index) " + String(repeating: "长文本 ", count: 100)), source: CaptureSource(name: "测试", bundleID: nil)))
        }
        await appState.waitForPendingOperations()
        let burstTime = milliseconds(burstStart)
        guard appState.entries.count == 100 else { throw CocoaError(.validationMissingMandatoryProperty) }
        await appState.stopAndFlush()
        heartbeat.cancel()
        var finalUsage = rusage()
        getrusage(RUSAGE_SELF, &finalUsage)
        let report: [String: Any] = [
            "samples": try JSONSerialization.jsonObject(with: JSONEncoder().encode(samples)),
            "burst100Milliseconds": burstTime,
            "mainLoopP95DelayMilliseconds": percentile(mainLoopDelays, fraction: 0.95),
            "mainLoopMaxDelayMilliseconds": mainLoopDelays.max() ?? 0,
            "idleSeconds": idleSeconds, "idleCPUPercentOfOneCore": (cpu(after) - cpu(before)) / idleSeconds * 100,
            "peakResidentBytes": finalUsage.ru_maxrss,
            "initialResidentBytes": initialMemory.map { $0 as Any } ?? NSNull(),
            "idleResidentBytes": idleMemory.map { $0 as Any } ?? NSNull(),
            "postStressResidentBytes": residentBytes().map { $0 as Any } ?? NSNull(),
            "note": "Synthetic history and named pasteboard only. Idle is measured before the stress run with an empty named pasteboard. Peak and post-stress memory include allocator retention from the entire stress run. Search timing excludes the 100 ms input debounce."
        ]
        let data = try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: output.appendingPathComponent("metrics.json"))
        print(String(data: data, encoding: .utf8)!); fflush(stdout)
    }
}
