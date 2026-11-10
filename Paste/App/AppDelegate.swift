import AppKit
import Combine
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let state = AppState()
    private var statusItem: NSStatusItem?
    private var panelController: ClipboardPanelController!
    private var settingsWindow: NSWindow?
    private var pauseMenuItem: NSMenuItem?
    private var subscriptions = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        installMainMenu()
        state.applyAppearance()
        panelController = ClipboardPanelController(state: state, openSettings: { [weak self] in
            self?.showSettings()
        })
        installStatusItem()
        state.$isPaused.sink { [weak self] paused in
            self?.pauseMenuItem?.title = paused ? "恢复记录" : "暂停记录"
            self?.statusItem?.button?.toolTip = paused ? "Paste · 已暂停" : "Paste"
        }.store(in: &subscriptions)
        if CommandLine.arguments.contains("--show-panel") { panelController.show() }
        if CommandLine.arguments.contains("--smoke-test") {
            DispatchQueue.main.async { [weak self] in self?.runWindowSmokeTest() }
        }
    }

    private func installMainMenu() {
        let menu = NSMenu()
        let applicationItem = NSMenuItem()
        let applicationMenu = NSMenu()
        applicationMenu.addItem(withTitle: "退出 Paste", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        applicationItem.submenu = applicationMenu
        menu.addItem(applicationItem)
        let editItem = NSMenuItem(title: "编辑", action: nil, keyEquivalent: "")
        let editMenu = NSMenu(title: "编辑")
        for (title, selector, key) in [("剪切", "cut:", "x"), ("复制", "copy:", "c"), ("粘贴", "paste:", "v"), ("全选", "selectAll:", "a")] {
            editMenu.addItem(withTitle: title, action: Selector(selector), keyEquivalent: key)
        }
        editItem.submenu = editMenu
        menu.addItem(editItem)
        NSApp.mainMenu = menu
    }

    private func installStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let image = NSImage(systemSymbolName: "clipboard", accessibilityDescription: "Paste 剪贴板")
        image?.isTemplate = true
        item.button?.image = image
        item.button?.toolTip = "Paste"
        let menu = NSMenu()
        let open = menu.addItem(withTitle: "打开剪贴板", action: #selector(openPanel), keyEquivalent: "")
        open.target = self
        menu.addItem(.separator())
        let pause = menu.addItem(withTitle: "暂停记录", action: #selector(togglePause), keyEquivalent: "")
        pause.target = self
        pauseMenuItem = pause
        let settings = menu.addItem(withTitle: "设置…", action: #selector(showSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "退出 Paste", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        statusItem = item
    }

    @objc private func openPanel() { panelController.show() }
    @objc private func togglePause() { state.isPaused.toggle() }

    @objc private func showSettings() {
        panelController.hide(animated: false)
        if settingsWindow == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 440),
                                  styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
            window.title = "Paste 设置"
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: SettingsView(state: state))
            window.center()
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    /// Exercises actual AppKit windows in an isolated process without touching the clipboard.
    private func runWindowSmokeTest() {
        var failures: [String] = []
        panelController.show(animated: false)
        let panel = panelController.panel
        if !panel.isVisible { failures.append("panel did not open") }
        let frame = panel.frame
        if !NSScreen.screens.contains(where: { $0.visibleFrame.contains(frame) }) {
            failures.append("panel is outside visible screen area")
        }
        for _ in 0..<5 { panelController.show(animated: false) }
        if NSApp.windows.filter({ $0 is ClipboardPanel }).count != 1 { failures.append("duplicate panels") }
        panelController.hide(animated: false)
        if panel.isVisible { failures.append("panel did not close") }
        togglePause()
        if !state.isPaused || pauseMenuItem?.title != "恢复记录" { failures.append("pause menu did not update") }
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
        let report: [String: Any] = ["passed": failures.isEmpty, "failures": failures,
                                   "screenCount": NSScreen.screens.count, "checks": 8]
        if let data = try? JSONSerialization.data(withJSONObject: report, options: [.sortedKeys]),
           let json = String(data: data, encoding: .utf8) { print(json) }
        fflush(stdout)
        if failures.isEmpty { NSApp.terminate(nil) } else { exit(1) }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
