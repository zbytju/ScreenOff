import AppKit
import Foundation
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private static let delayDefaultsKey = "sleepDelaySeconds"
    private static let defaultDelaySeconds: Double = 0.5
    private static let delayOptions: [(title: String, seconds: Double)] = [
        ("0 秒（立刻）", 0.0),
        ("0.5 秒（推荐）", 0.5),
        ("1 秒", 1.0),
        ("2 秒", 2.0),
    ]

    private var statusItem: NSStatusItem!
    private var contextMenu: NSMenu!
    private var pendingSleepWorkItem: DispatchWorkItem?

    private var sleepDelaySeconds: Double {
        get {
            if UserDefaults.standard.object(forKey: Self.delayDefaultsKey) == nil {
                return Self.defaultDelaySeconds
            }
            return UserDefaults.standard.double(forKey: Self.delayDefaultsKey)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: Self.delayDefaultsKey)
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if isAnotherInstanceRunning() {
            NSApp.terminate(nil)
            return
        }

        setupStatusItem()
        setupContextMenu()
    }

    private func isAnotherInstanceRunning() -> Bool {
        guard let bundleID = Bundle.main.bundleIdentifier else { return false }
        let currentPID = ProcessInfo.processInfo.processIdentifier
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
        return running.contains { $0.processIdentifier != currentPID }
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        guard let button = statusItem.button else { return }

        let config = NSImage.SymbolConfiguration(pointSize: 15, weight: .regular)
        if let image = NSImage(systemSymbolName: "display", accessibilityDescription: "关闭显示屏")?
            .withSymbolConfiguration(config)
        {
            image.isTemplate = true
            button.image = image
        } else {
            button.title = "⏻"
        }

        button.toolTip = "左键关闭显示屏 · 右键设置与退出"
        button.target = self
        button.action = #selector(handleStatusBarClick(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    private func setupContextMenu() {
        contextMenu = NSMenu()
        contextMenu.delegate = self
    }

    @objc private func handleStatusBarClick(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            triggerDisplaySleep()
            return
        }

        let isRightClick = event.type == .rightMouseUp
        let isControlClick = event.type == .leftMouseUp && event.modifierFlags.contains(.control)

        if isRightClick || isControlClick {
            cancelPendingSleep()
            rebuildContextMenu()
            statusItem.menu = contextMenu
            statusItem.button?.performClick(nil)
        } else {
            triggerDisplaySleep()
        }
    }

    private func rebuildContextMenu() {
        contextMenu.removeAllItems()

        // 息屏延迟子菜单
        let delayMenu = NSMenu()
        let currentDelay = sleepDelaySeconds
        for option in Self.delayOptions {
            let item = NSMenuItem(
                title: option.title,
                action: #selector(selectDelay(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = option.seconds
            item.state = abs(currentDelay - option.seconds) < 0.001 ? .on : .off
            delayMenu.addItem(item)
        }

        let delayMenuItem = NSMenuItem(
            title: "息屏延迟（当前 \(formatDelay(currentDelay))）",
            action: nil,
            keyEquivalent: ""
        )
        delayMenuItem.submenu = delayMenu
        contextMenu.addItem(delayMenuItem)

        // 开机自动启动
        let launchItem = NSMenuItem(
            title: "开机自动启动",
            action: #selector(toggleLaunchAtLogin(_:)),
            keyEquivalent: ""
        )
        launchItem.target = self
        launchItem.state = isLaunchAtLoginEnabled() ? .on : .off
        contextMenu.addItem(launchItem)

        contextMenu.addItem(.separator())

        // 退出
        let quitItem = NSMenuItem(
            title: "退出 ScreenOff",
            action: #selector(quitApp(_:)),
            keyEquivalent: "q"
        )
        quitItem.target = self
        contextMenu.addItem(quitItem)
    }

    func menuDidClose(_ menu: NSMenu) {
        statusItem.menu = nil
    }

    private func triggerDisplaySleep() {
        // 如果正在倒计时，再次点击可取消本次息屏
        if pendingSleepWorkItem != nil {
            cancelPendingSleep()
            return
        }

        let delay = max(0.0, sleepDelaySeconds)
        if delay <= 0.001 {
            sleepDisplayNow()
            return
        }

        statusItem.button?.alphaValue = 0.35

        let workItem = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pendingSleepWorkItem = nil
            self.statusItem.button?.alphaValue = 1.0
            self.sleepDisplayNow()
        }
        pendingSleepWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: workItem)
    }

    private func cancelPendingSleep() {
        pendingSleepWorkItem?.cancel()
        pendingSleepWorkItem = nil
        statusItem.button?.alphaValue = 1.0
    }

    private func sleepDisplayNow() {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        task.arguments = ["displaysleepnow"]
        do {
            try task.run()
        } catch {
            showAlert(
                title: "无法关闭显示屏",
                message: "调用系统息屏命令失败：\(error.localizedDescription)"
            )
        }
    }

    @objc private func selectDelay(_ sender: NSMenuItem) {
        guard let seconds = sender.representedObject as? Double else { return }
        sleepDelaySeconds = seconds
    }

    private func isLaunchAtLoginEnabled() -> Bool {
        if #available(macOS 13.0, *) {
            return SMAppService.mainApp.status == .enabled
        }
        return false
    }

    @objc private func toggleLaunchAtLogin(_ sender: NSMenuItem) {
        guard #available(macOS 13.0, *) else {
            showAlert(
                title: "系统版本不支持",
                message: "自动管理开机启动需要 macOS 13 或更高版本，请在“系统设置 → 通用 → 登录项”中手动添加 ScreenOff。"
            )
            return
        }

        let service = SMAppService.mainApp
        do {
            if service.status == .enabled {
                try service.unregister()
            } else {
                try service.register()
                if service.status == .requiresApproval {
                    showAlert(
                        title: "需要在系统设置中允许",
                        message: "已提交开机启动请求。请打开“系统设置 → 通用 → 登录项与扩展”中开启 ScreenOff。"
                    )
                }
            }
        } catch {
            showAlert(
                title: "设置开机自动启动失败",
                message: "\(error.localizedDescription)\n\n请确保 ScreenOff.app 已放置在 /Applications 目录中，或前往“系统设置 → 通用 → 登录项与扩展”手动开启。"
            )
        }
    }

    @objc private func quitApp(_ sender: NSMenuItem) {
        cancelPendingSleep()
        NSApp.terminate(nil)
    }

    private func formatDelay(_ seconds: Double) -> String {
        if abs(seconds) < 0.001 {
            return "0 秒"
        }
        if abs(seconds.rounded() - seconds) < 0.001 {
            return "\(Int(seconds.rounded())) 秒"
        }
        return String(format: "%.1f 秒", seconds)
    }

    private func showAlert(title: String, message: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "好的")
        alert.runModal()
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) {
        app.run()
    }
}
