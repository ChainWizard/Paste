import AppKit
import Testing
@testable import PasteCore

@MainActor
private final class FakePasteEnvironment: PasteEnvironment {
    var isTrusted = true
    let ownPID: pid_t = 100
    var frontmostPID: pid_t? = 100
    var clipboardVersion = 0
    var running = true
    var activationSucceeds = true
    var activationChangesFocus = true
    var posted: [PasteTarget] = []
    var copied = false
    var waits = 0
    var duringWait: (() -> Void)?
    func isRunning(_ target: PasteTarget) -> Bool { running }
    func activate(_ target: PasteTarget) -> Bool {
        if activationSucceeds && activationChangesFocus { frontmostPID = target.pid }
        return activationSucceeds
    }
    func write(_ payload: ClipboardPayload) throws -> Int { copied = true; clipboardVersion += 1; return clipboardVersion }
    func postPaste(to target: PasteTarget) throws { posted.append(target) }
    func waitForFocus() async { waits += 1; duringWait?() }
}

@MainActor @Suite struct PasteFlowTests {
    private let target = PasteTarget(pid: 200, name: "目标编辑器")
    private let imageURL = URL(fileURLWithPath: "/tmp/PasteMissingImage")
    private var text: ClipboardEntry {
        ClipboardEntry(kind: .text, text: "测试粘贴", capturedAt: .now, source: CaptureSource(name: "来源", bundleID: nil), fingerprint: "test", byteCount: 12)
    }
    @Test func authorizedPasteReturnsToCapturedProcess() async throws {
        let environment = FakePasteEnvironment()
        let coordinator = PasteCoordinator(environment: environment)
        var hidden = false
        let outcome = try await coordinator.paste(text, imageURL: imageURL, target: target) { hidden = true }
        #expect(environment.copied && hidden)
        #expect(environment.waits == 1)
        #expect(environment.posted == [target])
        #expect(outcome == .sent(L("已向 \(target.name) 发送粘贴指令。")))
    }
    @Test func permissionDeniedCopiesWithoutSwitchingOrPosting() async throws {
        let environment = FakePasteEnvironment(); environment.isTrusted = false
        let coordinator = PasteCoordinator(environment: environment)
        var hidden = false
        let outcome = try await coordinator.paste(text, imageURL: imageURL, target: target) { hidden = true }
        #expect(environment.copied && !hidden)
        #expect(environment.frontmostPID == 100 && environment.posted.isEmpty)
        if case .copied = outcome {} else { Issue.record("Expected manual-copy fallback") }
    }
    @Test func missingAndExitedTargetsNeverReceiveEvents() async throws {
        for available in [false, true] {
            let environment = FakePasteEnvironment(); environment.running = false
            let coordinator = PasteCoordinator(environment: environment)
            var hidden = false
            _ = try await coordinator.paste(text, imageURL: imageURL, target: available ? target : nil) { hidden = true }
            #expect(environment.copied && !hidden && environment.posted.isEmpty)
        }
    }
    @Test func changedFocusBeforeOrDuringActivationCancelsPaste() async throws {
        for duringActivation in [false, true] {
            let environment = FakePasteEnvironment()
            if duringActivation { environment.duringWait = { environment.frontmostPID = 300 } }
            else { environment.frontmostPID = 300 }
            let coordinator = PasteCoordinator(environment: environment)
            _ = try await coordinator.paste(text, imageURL: imageURL, target: target) {}
            #expect(environment.copied && environment.posted.isEmpty)
            #expect(environment.frontmostPID == 300)
        }
    }
    @Test func changedClipboardRevokedPermissionAndTargetExitCancelPaste() async throws {
        for change in 0..<3 {
            let environment = FakePasteEnvironment()
            environment.duringWait = {
                switch change {
                case 0: environment.clipboardVersion += 1
                case 1: environment.isTrusted = false
                default: environment.running = false
                }
            }
            let coordinator = PasteCoordinator(environment: environment)
            _ = try await coordinator.paste(text, imageURL: imageURL, target: target) {}
            #expect(environment.posted.isEmpty)
        }
    }
    @Test func reopenedPanelCancelsPendingEvent() async throws {
        let environment = FakePasteEnvironment()
        let coordinator = PasteCoordinator(environment: environment)
        environment.duringWait = { coordinator.cancel() }
        let outcome = try await coordinator.paste(text, imageURL: imageURL, target: target) {}
        #expect(outcome == .cancelled && environment.posted.isEmpty)
    }
    @Test func activationFailureAndMissingFilesDoNotSendPaste() async throws {
        let environment = FakePasteEnvironment(); environment.activationSucceeds = false
        let coordinator = PasteCoordinator(environment: environment)
        _ = try await coordinator.paste(text, imageURL: imageURL, target: target) {}
        #expect(environment.copied && environment.posted.isEmpty)
        environment.copied = false
        var entry = text; entry.kind = .files; entry.filePaths = ["/tmp/PasteMissing-\(UUID())"]
        do {
            _ = try await coordinator.paste(entry, imageURL: imageURL, target: target) {}
            Issue.record("Missing files should fail before writing")
        } catch { #expect(!environment.copied && environment.posted.isEmpty) }
    }
    @Test func focusTimeoutCopiesWithoutPosting() async throws {
        let environment = FakePasteEnvironment(); environment.activationChangesFocus = false
        let coordinator = PasteCoordinator(environment: environment)
        let result = try await coordinator.paste(text, imageURL: imageURL, target: target) {}
        #expect(environment.waits == 20 && environment.posted.isEmpty && environment.copied)
        #expect(result.message == L("已复制，\(target.name) 尚未获得焦点，请手动粘贴。"))
    }

}
