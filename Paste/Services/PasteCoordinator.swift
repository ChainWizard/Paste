import AppKit
import ApplicationServices

struct PasteTarget: Equatable, Sendable {
    var pid: pid_t
    var name: String
    var bundleID: String?
    var launchDate: Date?
    @MainActor init(_ app: NSRunningApplication) {
        pid = app.processIdentifier; name = app.localizedName ?? L("原应用"); bundleID = app.bundleIdentifier; launchDate = app.launchDate
    }
    init(pid: pid_t, name: String, bundleID: String? = nil, launchDate: Date? = nil) {
        self.pid = pid; self.name = name; self.bundleID = bundleID; self.launchDate = launchDate
    }
}

@MainActor
protocol PasteEnvironment: AnyObject {
    var isTrusted: Bool { get }
    var ownPID: pid_t { get }
    var frontmostPID: pid_t? { get }
    var clipboardVersion: Int { get }
    func isRunning(_ target: PasteTarget) -> Bool
    func activate(_ target: PasteTarget) -> Bool
    func write(_ payload: ClipboardPayload) throws -> Int
    func postPaste(to target: PasteTarget) throws
    func waitForFocus() async
}

enum PasteOutcome: Equatable {
    case sent(String), copied(String), cancelled
    var message: String? {
        switch self { case .sent(let value), .copied(let value): value; case .cancelled: nil }
    }
}

@MainActor
final class PasteCoordinator {
    private let environment: any PasteEnvironment
    private var generation = 0
    init(environment: any PasteEnvironment) { self.environment = environment }
    func cancel() { generation += 1 }

    func paste(_ entry: ClipboardEntry, imageURL: URL, target: PasteTarget?, plainText: Bool = false, closePanel: () -> Void) async throws -> PasteOutcome {
        generation += 1
        let request = generation
        let payload = try await ClipboardPayload.prepare(entry, imageURL: imageURL, plainText: plainText)
        guard request == generation, !Task.isCancelled else { return .cancelled }
        let version = try environment.write(payload)
        guard environment.isTrusted else { return .copied(L("已复制。启用辅助功能后可直接粘贴；现在可回原应用按 ⌘V。")) }
        guard let target else { return .copied(L("已复制，未找到原应用，请手动切回后按 ⌘V。")) }
        guard environment.isRunning(target) else { return .copied(L("已复制，\(target.name) 已退出，请在需要的应用中手动粘贴。")) }
        guard environment.frontmostPID == target.pid || environment.frontmostPID == environment.ownPID else {
            return .copied(L("已复制。前台应用已变化，已取消自动粘贴。"))
        }
        closePanel()
        if environment.frontmostPID != target.pid, !environment.activate(target) {
            return .copied(L("已复制，无法切回 \(target.name)，请手动粘贴。"))
        }
        // Give the non-activating panel time to relinquish keyboard focus.
        for _ in 0..<20 {
            await environment.waitForFocus()
            guard request == generation, !Task.isCancelled else { return .cancelled }
            guard environment.isRunning(target) else { return .copied(L("已复制，目标应用已退出，已取消自动粘贴。")) }
            guard environment.clipboardVersion == version else { return .copied(L("剪贴板已被更新，已取消自动粘贴。")) }
            if environment.frontmostPID == target.pid {
                guard environment.isTrusted else { return .copied(L("已复制，辅助功能权限已变化，请手动粘贴。")) }
                try environment.postPaste(to: target)
                return .sent(L("已向 \(target.name) 发送粘贴指令。"))
            }
            guard environment.frontmostPID == environment.ownPID else { return .copied(L("前台应用已变化，已取消自动粘贴。")) }
        }
        return .copied(L("已复制，\(target.name) 尚未获得焦点，请手动粘贴。"))
    }
}

@MainActor
final class SystemPasteEnvironment: PasteEnvironment {
    let onWrite: () -> Void
    init(onWrite: @escaping () -> Void) { self.onWrite = onWrite }
    var isTrusted: Bool { AXIsProcessTrusted() }
    var ownPID: pid_t { ProcessInfo.processInfo.processIdentifier }
    var frontmostPID: pid_t? { NSWorkspace.shared.frontmostApplication?.processIdentifier }
    var clipboardVersion: Int { NSPasteboard.general.changeCount }
    private func application(_ target: PasteTarget) -> NSRunningApplication? {
        guard let app = NSRunningApplication(processIdentifier: target.pid), !app.isTerminated,
              app.bundleIdentifier == target.bundleID, app.launchDate == target.launchDate else { return nil }
        return app
    }
    func isRunning(_ target: PasteTarget) -> Bool { application(target) != nil }
    func activate(_ target: PasteTarget) -> Bool { application(target)?.activate(options: []) ?? false }
    func write(_ payload: ClipboardPayload) throws -> Int {
        let result = try payload.write(to: .general)
        onWrite()
        return result
    }
    func postPaste(to target: PasteTarget) throws {
        guard isRunning(target), frontmostPID == target.pid, isTrusted,
              let source = CGEventSource(stateID: .privateState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: false) else {
            throw PasteFailure.cannotSend
        }
        down.flags = .maskCommand; up.flags = .maskCommand
        // Address the captured process explicitly; never post to the global event stream.
        down.postToPid(target.pid); up.postToPid(target.pid)
    }
    func waitForFocus() async { try? await Task.sleep(for: .milliseconds(25)) }
}

enum PasteFailure: Error, LocalizedError {
    case cannotSend
    var errorDescription: String? { L("内容已复制，但未能发送粘贴指令，请手动粘贴。") }
}
