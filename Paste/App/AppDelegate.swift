import AppKit
import Combine
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let state: AppState
    private let preferences: UserDefaults
    private let testDirectory: URL?
    private let testDefaultsDomain: String?
    private var statusItem: NSStatusItem?
    private var statusMenu: NSMenu?
    private var panelController: ClipboardPanelController!
    private var settingsWindow: NSWindow?
    private var onboardingWindow: NSWindow?
    private var onboardingFlow: OnboardingFlow?
    private var pauseMenuItem: NSMenuItem?
    private var subscriptions = Set<AnyCancellable>()

    override init() {
        let isPipelineTest = CommandLine.arguments.contains("--pipeline-smoke-test")
        let isUITest = CommandLine.arguments.contains("--ui-smoke-test")
        let isPerformanceTest = CommandLine.arguments.contains("--performance-test")
        let directory = (isPipelineTest || isUITest || isPerformanceTest) ? FileManager.default.temporaryDirectory.appendingPathComponent("PastePipeline-\(UUID())") : nil
        testDirectory = directory
        let testing = isPipelineTest || isUITest || isPerformanceTest || CommandLine.arguments.contains("--smoke-test")
        let domain = testing ? "PasteTests.\(UUID())" : nil
        testDefaultsDomain = domain
        let defaults = domain.flatMap(UserDefaults.init(suiteName:)) ?? .standard
        preferences = defaults
        state = AppState(directory: directory, observesClipboard: !testing, defaults: defaults, allowsSystemChanges: !testing)
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        installMainMenu()
        state.applyAppearance()
        panelController = ClipboardPanelController(state: state, openSettings: { [weak self] in
            self?.showSettings()
        })
        state.onShowAbout = { [weak self] in self?.showAbout() }
        state.onShowGuide = { [weak self] in self?.showOnboarding() }
        installStatusItem()
        let isTesting = CommandLine.arguments.contains(where: { ["--smoke-test", "--pipeline-smoke-test", "--ui-smoke-test", "--performance-test"].contains($0) })
        if !isTesting { state.installGlobalShortcut { [weak self] in self?.panelController.toggle() } }
        state.$isPaused.sink { [weak self] paused in
            self?.pauseMenuItem?.title = paused ? L("恢复记录") : L("暂停记录")
            self?.statusItem?.button?.toolTip = paused ? L("Paste · 已暂停") : "Paste"
        }.store(in: &subscriptions)
        if !isTesting {
            if CommandLine.arguments.contains("--show-onboarding") { showOnboarding() }
            else { showInitialPanelIfNeeded(force: CommandLine.arguments.contains("--show-panel")) }
        }
        if let index = CommandLine.arguments.firstIndex(of: "--performance-test"), CommandLine.arguments.count > index + 1, let directory = testDirectory {
            let output = URL(fileURLWithPath: CommandLine.arguments[index + 1], isDirectory: true)
            Task { @MainActor in
                do { try await NativePerformanceTest.run(directory: directory, output: output); NSApp.terminate(nil) }
                catch { print("Performance test failed: \(error)"); fflush(stdout); exit(1) }
            }
        } else if let index = CommandLine.arguments.firstIndex(of: "--ui-smoke-test"), CommandLine.arguments.count > index + 1 {
            let output = URL(fileURLWithPath: CommandLine.arguments[index + 1], isDirectory: true)
            Task { @MainActor [self] in
                do {
                    try await NativeUITest.run(state: state, controller: panelController, output: output)
                    NSApp.terminate(nil)
                } catch { print("Native UI test failed: \(error)"); fflush(stdout); exit(1) }
            }
        } else if testDirectory != nil {
            state.start()
            Task { @MainActor [self] in
                await state.waitForPendingOperations()
                guard state.isReady else { print("pipeline load failed"); exit(1) }
                let source = CaptureSource(name: L("自动化测试"), bundleID: "test.paste")
                for text in [L("退出时保存"), "https://example.com", L("第三条待保存内容")] {
                    state.receive(ClipboardCapture(content: .text(text), source: source))
                }
                state.applyPolicy(HistoryPolicy(retentionDays: 7, maximumItems: 5))
                // Quit while writes are queued to exercise flushing in the real app lifecycle.
                NSApp.terminate(nil)
            }
        } else if CommandLine.arguments.contains("--smoke-test") {
            Task { @MainActor [weak self] in
                await Task.yield()
                self?.runWindowSmokeTest()
            }
        } else {
            state.start()
        }
    }

    private func showInitialPanelIfNeeded(force: Bool = false) {
        if force { panelController.show(); return }
        guard !preferences.bool(forKey: OnboardingFlow.completedKey) || !preferences.bool(forKey: "iCloudNoticePresented") else { return }
        showOnboarding()
    }

    @objc private func showOnboarding() {
        panelController.hide(animated: false)
        if onboardingWindow == nil {
            let flow = OnboardingFlow(state: state, finish: { [weak self] in self?.completeOnboarding() })
            let window = utilityWindow(contentRect: NSRect(origin: .zero, size: OnboardingView.size),
                                  styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
            window.title = L("欢迎使用 Paste")
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.isReleasedWhenClosed = false
            let hosting = NSHostingView(rootView: OnboardingView(state: state, flow: flow))
            hosting.safeAreaRegions = []
            window.contentView = hosting
            window.center()
            onboardingFlow = flow; onboardingWindow = window
        }
        if !CommandLine.arguments.contains("--smoke-test") { NSApp.activate(ignoringOtherApps: true) }
        onboardingWindow?.makeKeyAndOrderFront(nil)
    }

    private func completeOnboarding() {
        preferences.set(true, forKey: OnboardingFlow.completedKey)
        preferences.set(true, forKey: "iCloudNoticePresented")
        onboardingWindow?.close()
        onboardingWindow = nil; onboardingFlow = nil
        panelController.show()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard let panelController else { return false }
        if CommandLine.arguments.contains("--interactive-fixture") { panelController.show(); return false }
        if !preferences.bool(forKey: OnboardingFlow.completedKey) { showOnboarding() }
        else { panelController.show() }
        return false
    }

    private func installMainMenu() {
        let menu = NSMenu()
        let applicationItem = NSMenuItem()
        let applicationMenu = NSMenu()
        applicationMenu.addItem(withTitle: L("关于 Paste"), action: #selector(showAbout), keyEquivalent: "").target = self
        applicationMenu.addItem(.separator())
        let newText = applicationMenu.addItem(withTitle: L("新文本项"), action: #selector(newTextItem), keyEquivalent: "n")
        newText.target = self
        let settingsItem = applicationMenu.addItem(withTitle: L("设置…"), action: #selector(showSettings), keyEquivalent: ",")
        settingsItem.target = self
        let guide = applicationMenu.addItem(withTitle: L("使用指南…"), action: #selector(showOnboarding), keyEquivalent: "")
        guide.target = self
        applicationMenu.addItem(.separator())
        applicationMenu.addItem(withTitle: L("退出 Paste"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        applicationItem.submenu = applicationMenu
        menu.addItem(applicationItem)
        let editItem = NSMenuItem(title: L("编辑"), action: nil, keyEquivalent: "")
        let editMenu = NSMenu(title: L("编辑"))
        for (title, selector, key) in [(L("剪切"), "cut:", "x"), (L("复制"), "copy:", "c"), (L("粘贴"), "paste:", "v"), (L("全选"), "selectAll:", "a")] {
            editMenu.addItem(withTitle: title, action: Selector(selector), keyEquivalent: key)
        }
        editItem.submenu = editMenu
        menu.addItem(editItem)
        NSApp.mainMenu = menu
    }

    private func installStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let image = NSImage(systemSymbolName: "square.on.square", accessibilityDescription: L("Paste 剪贴板"))
        image?.isTemplate = true
        item.button?.image = image
        item.button?.toolTip = "Paste"
        let menu = NSMenu()
        menu.addItem(withTitle: L("关于 Paste"), action: #selector(showAbout), keyEquivalent: "").target = self
        menu.addItem(.separator())
        let newText = menu.addItem(withTitle: L("新文本项"), action: #selector(newTextItem), keyEquivalent: "n")
        newText.target = self
        let open = menu.addItem(withTitle: L("打开剪贴板"), action: #selector(openPanel), keyEquivalent: "")
        open.target = self
        menu.addItem(.separator())
        let pauseRoot = menu.addItem(withTitle: L("暂停 Paste"), action: nil, keyEquivalent: "")
        let pauseMenu = NSMenu()
        let pause = pauseMenu.addItem(withTitle: state.isPaused ? L("恢复记录") : L("暂停"), action: #selector(togglePause), keyEquivalent: "")
        pause.target = self; pauseMenuItem = pause
        for minutes in [15, 30, 60, 180, 480] {
            let label = minutes < 60 ? L("暂停 \(L10n.count(minutes, .minutes))") : L("暂停 \(L10n.count(minutes / 60, .hours))")
            let timed = pauseMenu.addItem(withTitle: label, action: #selector(pauseTemporarily(_:)), keyEquivalent: "")
            timed.target = self; timed.tag = minutes
        }
        pauseRoot.submenu = pauseMenu
        let settings = menu.addItem(withTitle: L("设置…"), action: #selector(showSettings), keyEquivalent: ",")
        settings.target = self
        let guide = menu.addItem(withTitle: L("使用指南…"), action: #selector(showOnboarding), keyEquivalent: "")
        guide.target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: L("退出 Paste"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        for (title, symbol) in [(L("关于 Paste"), "info.circle"), (L("新文本项"), "square.and.pencil"), (L("打开剪贴板"), "clipboard"), (L("暂停 Paste"), "pause.circle"), (L("设置…"), "gearshape"), (L("使用指南…"), "questionmark.circle"), (L("退出 Paste"), "xmark.square")] {
            menu.item(withTitle: title)?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
        }
        statusMenu = menu
        item.button?.target = self
        item.button?.action = #selector(statusItemClicked(_:))
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        statusItem = item
        panelController.isStatusItemWindow = { [weak item] window in
            guard let window else { return false }
            return window === item?.button?.window
        }
    }

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            guard let menu = statusMenu else { return }
            sender.highlight(true)
            defer { sender.highlight(false) }
            let bottom = sender.isFlipped ? sender.bounds.maxY + 4 : sender.bounds.minY - 4
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: bottom), in: sender)
        } else {
            panelController.toggle()
        }
    }

    @objc private func showAbout() {
        let commit = Bundle.main.object(forInfoDictionaryKey: "PasteBuildCommit") as? String ?? L("开发构建")
        let date = Bundle.main.object(forInfoDictionaryKey: "PasteBuildDate") as? String ?? ""
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        NSApp.orderFrontStandardAboutPanel(options: [.applicationVersion: version, .version: commit,
            .credits: NSAttributedString(string: L("macOS 版 · \(date)\n\(Bundle.main.bundleURL.path)"), attributes: [.font: NSFont.systemFont(ofSize: 11)])])
    }
    @objc private func newTextItem() { panelController.show(); state.textEditor = TextEditRequest() }
    @objc private func pauseTemporarily(_ sender: NSMenuItem) { state.pause(for: TimeInterval(sender.tag * 60)) }
    @objc private func openPanel() { panelController.show() }
    @objc private func togglePause() { state.isPaused.toggle() }

    @objc private func showSettings() {
        panelController.hide(animated: false)
        if settingsWindow == nil {
            let window = utilityWindow(contentRect: NSRect(origin: .zero, size: SettingsView.size),
                                  styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false)
            window.title = L("Paste 设置")
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.isReleasedWhenClosed = false
            let hosting = NSHostingView(rootView: SettingsView(state: state))
            hosting.safeAreaRegions = []
            window.contentView = hosting
            window.center()
            settingsWindow = window
        }
        if !CommandLine.arguments.contains("--smoke-test") { NSApp.activate(ignoringOtherApps: true) }
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    private func utilityWindow(contentRect: NSRect, styleMask: NSWindow.StyleMask, backing: NSWindow.BackingStoreType, defer flag: Bool) -> NSWindow {
        if CommandLine.arguments.contains("--smoke-test") {
            return NativeTestWindow(contentRect: contentRect, styleMask: styleMask, backing: backing, defer: flag)
        }
        return NSWindow(contentRect: contentRect, styleMask: styleMask, backing: backing, defer: flag)
    }

    /// Exercises actual AppKit windows in an isolated process without touching the clipboard.
    private func runWindowSmokeTest() {
        var failures: [String] = []
        panelController.panel.allowsKeyboardFocus = false
        panelController.panel.ignoresMouseEvents = true
        showInitialPanelIfNeeded()
        if onboardingWindow?.isVisible != true || preferences.bool(forKey: OnboardingFlow.completedKey) {
            failures.append("first launch did not present incomplete onboarding")
        }
        let initialGuide = onboardingWindow
        onboardingWindow?.close()
        showInitialPanelIfNeeded()
        if onboardingWindow !== initialGuide || onboardingWindow?.isVisible != true {
            failures.append("dismissed onboarding was not resumed")
        }
        completeOnboarding()
        if !preferences.bool(forKey: OnboardingFlow.completedKey) || !panelController.panel.isVisible {
            failures.append("completing onboarding did not save preference and open panel")
        }
        panelController.hide(animated: false)
        showInitialPanelIfNeeded()
        if panelController.panel.isVisible || onboardingWindow?.isVisible == true {
            failures.append("completed onboarding reappeared on subsequent launch")
        }
        panelController.show(animated: false)
        let panel = panelController.panel
        if !panel.isVisible { failures.append("panel did not open") }
        let frame = panel.frame
        if !NSScreen.screens.contains(where: { PanelGeometry.area(screen: $0.frame, visible: $0.visibleFrame, placement: state.panelPlacement).contains(frame) }) {
            failures.append("panel is outside its screen edge area")
        }
        for _ in 0..<5 { panelController.show(animated: false) }
        if NSApp.windows.filter({ $0 is ClipboardPanel }).count != 1 { failures.append("duplicate panels") }
        panelController.hide(animated: false)
        if panel.isVisible { failures.append("panel did not close") }
        togglePause()
        if !state.isPaused || pauseMenuItem?.title != L("恢复记录") { failures.append("pause menu did not update") }
        togglePause()
        showSettings()
        let originalWindow = settingsWindow
        showSettings()
        if settingsWindow !== originalWindow || settingsWindow?.isVisible != true { failures.append("settings reuse failed") }
        settingsWindow?.close()
        showSettings()
        if settingsWindow !== originalWindow || settingsWindow?.isVisible != true { failures.append("settings reopen failed") }
        settingsWindow?.close()
        panelController.show(animated: false)
        if !panel.isVisible { failures.append("panel reopen failed") }
        panelController.hide(animated: false)
        _ = applicationShouldHandleReopen(NSApp, hasVisibleWindows: false)
        _ = applicationShouldHandleReopen(NSApp, hasVisibleWindows: true)
        if !panel.isVisible || NSApp.windows.filter({ $0 is ClipboardPanel }).count != 1 {
            failures.append("application reopen did not reuse visible panel")
        }
        if panel.title != L("Paste 剪贴板") { failures.append("panel lacks accessible window title") }
        panelController.hide(animated: false)
        let report: [String: Any] = ["passed": failures.isEmpty, "failures": failures,
                                   "screenCount": NSScreen.screens.count, "checks": 14]
        if let data = try? JSONSerialization.data(withJSONObject: report, options: [.sortedKeys]),
           let json = String(data: data, encoding: .utf8) { print(json) }
        fflush(stdout)
        if failures.isEmpty { NSApp.terminate(nil) } else { exit(1) }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationWillTerminate(_ notification: Notification) {
        state.stopGlobalShortcut()
        if let testDefaultsDomain { UserDefaults.standard.removePersistentDomain(forName: testDefaultsDomain) }
        guard let directory = testDirectory else { return }
        defer { try? FileManager.default.removeItem(at: directory) }
        guard CommandLine.arguments.contains("--pipeline-smoke-test") else { return }
        let data = try? Data(contentsOf: directory.appendingPathComponent("history.json"))
        let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        let entries = json?["entries"] as? [[String: Any]] ?? []
        let policy = json?["policy"] as? [String: Any]
        let policySaved = policy?["retentionDays"] as? Int == 7 && policy?["maximumItems"] as? Int == 5
        let passed = entries.count == 3 && policySaved
        print("{\"pipelinePassed\":\(passed),\"savedBeforeExit\":\(entries.count),\"policySaved\":\(policySaved)}")
        fflush(stdout)
        if !passed { exit(1) }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if state.loginItem.isChanging {
            state.settingsMessage = L("正在更新登录项，请完成后再退出。")
            return .terminateCancel
        }
        state.stopCapture()
        let transactions = state.pendingTransactions
        guard !transactions.isEmpty else { return .terminateNow }
        Task.detached { [weak self] in
            var failure: String?
            for transaction in transactions {
                do { _ = try await transaction.value }
                catch { failure = error.localizedDescription }
            }
            let errorMessage = failure
            // terminateLater enters AppKit's modal loop. A main-actor Task cannot reliably
            // resume there; deliver the reply in the modal run-loop mode explicitly.
            RunLoop.main.perform(inModes: [.default, .modalPanel, .eventTracking]) {
                MainActor.assumeIsolated {
                    if let errorMessage {
                        self?.state.didCancelTermination()
                        self?.state.message = L("保存失败，已取消退出并暂停记录：\(errorMessage)")
                        self?.panelController.show()
                        sender.reply(toApplicationShouldTerminate: false)
                    } else { sender.reply(toApplicationShouldTerminate: true) }
                }
            }
            CFRunLoopWakeUp(CFRunLoopGetMain())
        }
        return .terminateLater
    }
}
