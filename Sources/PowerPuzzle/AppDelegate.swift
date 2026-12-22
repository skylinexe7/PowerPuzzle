import AppKit
import Combine
import SwiftUI
import PowerPuzzleCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSPopoverDelegate {
    private let model = AppModel()
    private var statusItem: NSStatusItem!
    private let statusMenu = NSMenu()
    private var statusPopover: NSPopover?
    private var panelSnapshotWindow: NSWindow?
    private var windowController: MainWindowController?
    private var cancellables: Set<AnyCancellable> = []
    private var terminateReplyPending = false
    private var hoverTimer: Timer?
    private var hoverOpenDeadline: Date?
    private var hoverOutsideSince: Date?
    private var hoverOpened = false
    private var lastMouseInStatusItem = false
    private let hoverOpenDelay: TimeInterval = 0.3
    private let hoverCloseDelay: TimeInterval = 1.2

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        setupStatusItem()

        model.objectWillChange
            .sink { [weak self] _ in
                DispatchQueue.main.async {
                    self?.refreshStatusIcon()
                    self?.updateHoverMonitor()
                }
            }
            .store(in: &cancellables)

        model.start()
        updateHoverMonitor()

        let snapshotPanel = CommandLine.arguments.contains("--snapshot-panel")
        if !CommandLine.arguments.contains("--background"), !snapshotPanel {
            showMainWindow()
        }
        if CommandLine.arguments.contains("--snapshot-hold") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                self?.model.selectScreenDuration(.minutes30)
            }
        }
        if CommandLine.arguments.contains("--show-status-popover") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in
                self?.toggleStatusPopover()
            }
        }
        scheduleSnapshotIfNeeded()
        schedulePanelSnapshotIfNeeded()
    }

    /// 开发验收用：`--snapshot /path.png [--snapshot-draft] [--show-settings|--show-logs]`。
    /// 这些参数不会出现在正式用户文档中，正常启动时完全不生效。
    private func scheduleSnapshotIfNeeded() {
        let arguments = CommandLine.arguments
        guard let index = arguments.firstIndex(of: "--snapshot"),
              index + 1 < arguments.count else { return }
        let path = arguments[index + 1]

        if arguments.contains("--snapshot-draft") {
            model.setDraftPiece(.power(.battery))
            model.setDraftPiece(.lid(.closed))
            model.setDraftPiece(.externalDisplay(false))
            model.setDraftSleepPolicy(.never)
            model.setDraftDisplaySleepPolicy(.after(minutes: 5))
            model.draft.name = "装包也永不睡"
        }
        if arguments.contains("--snapshot-pause") {
            model.setPaused(true)
        }

        let showingSheet = arguments.contains("--show-settings") || arguments.contains("--show-logs")
        let needsFlow = arguments.contains("--show-flow") || arguments.contains("--show-fan") || arguments.contains("--snapshot-hold")
        let delay: TimeInterval = showingSheet ? 2.8 : (needsFlow ? 2.4 : 1.4)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            self?.windowController?.writeSnapshot(to: URL(fileURLWithPath: path))
            if arguments.contains("--exit-after-snapshot") {
                exit(0)
            }
        }
    }

    /// 开发验收用：`--snapshot-panel /path.png [--snapshot-hold]`，把菜单栏面板内容单独渲染成图片。
    private func schedulePanelSnapshotIfNeeded() {
        let arguments = CommandLine.arguments
        guard let index = arguments.firstIndex(of: "--snapshot-panel"),
              index + 1 < arguments.count else { return }
        let path = arguments[index + 1]
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.2) { [weak self] in
            guard let self else { return }
            let root = StatusPanelSnapshotView(model: self.model)
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 380, height: 760),
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            window.isOpaque = false
            window.backgroundColor = .clear
            window.isReleasedWhenClosed = false
            window.contentViewController = NSHostingController(rootView: root)
            window.setContentSize(NSSize(width: 380, height: 760))
            window.center()
            window.orderFront(nil)
            self.panelSnapshotWindow = window

            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                if let view = self.panelSnapshotWindow?.contentView {
                    view.layoutSubtreeIfNeeded()
                    view.displayIfNeeded()
                    let bounds = view.bounds
                    if let bitmap = view.bitmapImageRepForCachingDisplay(in: bounds) {
                        view.cacheDisplay(in: bounds, to: bitmap)
                        if let data = bitmap.representation(using: .png, properties: [:]) {
                            try? data.write(to: URL(fileURLWithPath: path), options: .atomic)
                        }
                    }
                }
                if arguments.contains("--exit-after-snapshot") {
                    exit(0)
                }
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if terminateReplyPending {
            return .terminateLater
        }
        terminateReplyPending = true

        model.shutdown { [weak self] success, message in
            guard let self else { return }
            if success {
                self.terminateReplyPending = false
                NSApp.reply(toApplicationShouldTerminate: true)
                return
            }

            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "无法恢复系统默认电源策略"
            alert.informativeText = "\(message ?? "未知错误")\n\n如果现在退出，系统可能保留之前的睡眠设置或全局禁用睡眠。建议取消退出，检查权限后重试。"
            alert.addButton(withTitle: "取消退出")
            alert.addButton(withTitle: "仍然退出")
            let response = alert.runModal()
            self.terminateReplyPending = false
            if response == .alertSecondButtonReturn {
                NSApp.reply(toApplicationShouldTerminate: true)
            } else {
                self.model.cancelShutdown()
                NSApp.reply(toApplicationShouldTerminate: false)
            }
        }
        return .terminateLater
    }

    // MARK: - 菜单栏

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.imagePosition = .imageOnly
            button.image = MenuBarIcon.brandLine()
        }
        statusMenu.delegate = self
        statusMenu.autoenablesItems = false
        if let button = statusItem.button {
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.imagePosition = .imageOnly
        }
        refreshStatusIcon()
    }

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        if NSApp.currentEvent?.type == .rightMouseUp {
            hoverOpenDeadline = nil
            hoverOutsideSince = nil
            lastMouseInStatusItem = true
            dismissStatusPopover()
            statusMenu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 2), in: sender)
        } else {
            toggleStatusPopover()
        }
    }

    private func toggleStatusPopover() {
        if let popover = statusPopover, popover.isShown {
            popover.performClose(nil)
            return
        }
        showStatusPopover(openedByHover: false)
    }

    private func showStatusPopover(openedByHover: Bool) {
        guard let button = statusItem.button else { return }
        hoverOpenDeadline = nil
        hoverOutsideSince = nil
        hoverOpened = openedByHover
        let popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
        let root = StatusPanelView(
            model: model,
            onOpenMain: { [weak self] in
                self?.dismissStatusPopover()
                self?.showMainWindow()
            },
            onQuit: { [weak self] in
                self?.dismissStatusPopover()
                NSApp.terminate(nil)
            }
        )
        popover.contentViewController = NSHostingController(rootView: root)
        popover.contentSize = NSSize(width: 380, height: 760)
        statusPopover = popover
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }

    private func dismissStatusPopover() {
        hoverOpened = false
        hoverOutsideSince = nil
        hoverOpenDeadline = nil
        statusPopover?.performClose(nil)
        statusPopover = nil
    }

    func popoverDidClose(_ notification: Notification) {
        statusPopover = nil
        hoverOpened = false
        hoverOutsideSince = nil
        hoverOpenDeadline = nil
    }

    private func updateHoverMonitor() {
        let enabled = model.settings.menuBarHoverOpen
        if enabled {
            guard hoverTimer == nil else { return }
            lastMouseInStatusItem = isMouseInStatusItem()
            let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.hoverTick()
                }
            }
            RunLoop.main.add(timer, forMode: .common)
            hoverTimer = timer
        } else {
            hoverTimer?.invalidate()
            hoverTimer = nil
            hoverOpenDeadline = nil
            hoverOutsideSince = nil
            hoverOpened = false
        }
    }

    private func hoverTick() {
        guard model.settings.menuBarHoverOpen else { return }
        let now = Date()
        let inStatus = isMouseInStatusItem()
        let inPopover = isMouseInPopover()

        if let popover = statusPopover, popover.isShown {
            hoverOpenDeadline = nil
            if hoverOpened {
                if inPopover || inStatus {
                    hoverOutsideSince = nil
                } else {
                    if hoverOutsideSince == nil { hoverOutsideSince = now }
                    if let since = hoverOutsideSince, now.timeIntervalSince(since) >= hoverCloseDelay {
                        hoverOpened = false
                        hoverOutsideSince = nil
                        dismissStatusPopover()
                    }
                }
            }
        } else {
            hoverOutsideSince = nil
            if inStatus && !lastMouseInStatusItem {
                hoverOpenDeadline = now.addingTimeInterval(hoverOpenDelay)
            } else if !inStatus {
                hoverOpenDeadline = nil
            }
            if inStatus, let deadline = hoverOpenDeadline, now >= deadline {
                hoverOpenDeadline = nil
                showStatusPopover(openedByHover: true)
            }
        }
        lastMouseInStatusItem = inStatus
    }

    private func isMouseInStatusItem() -> Bool {
        guard let button = statusItem?.button, let window = button.window else { return false }
        let rectInWindow = button.convert(button.bounds, to: nil)
        return window.convertToScreen(rectInWindow).contains(NSEvent.mouseLocation)
    }

    private func isMouseInPopover() -> Bool {
        guard let window = statusPopover?.contentViewController?.view.window else { return false }
        return window.frame.contains(NSEvent.mouseLocation)
    }

    private func refreshStatusIcon() {
        guard let button = statusItem?.button else { return }
        let tooltip: String
        switch model.menuBarKind {
        case .paused:
            tooltip = "PowerPuzzle：已暂停，使用系统默认策略"
        case .warning:
            tooltip = "PowerPuzzle：需要处理"
        case .host:
            tooltip = "PowerPuzzle：合盖主机，永不睡眠"
        case .normal:
            tooltip = "PowerPuzzle：正常"
        }
        button.image = MenuBarIcon.brandLine()
        button.imagePosition = .imageOnly
        button.title = ""
        button.font = nil
        button.toolTip = model.hasTemporaryHold ? "\(tooltip)；临时保持中" : tooltip
        button.setAccessibilityLabel("PowerPuzzle")
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        func addInfo(_ title: String, toolTip: String? = nil) {
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.isEnabled = false
            item.toolTip = toolTip
            menu.addItem(item)
        }

        func addSeparator() {
            menu.addItem(.separator())
        }

        addInfo("当前：\(model.currentState.label)")
        if model.isPaused {
            addInfo("已暂停 · 使用系统默认策略")
        } else if let active = model.activeRule {
            addInfo("生效规则：\(active.displayName)")
        } else if let matched = model.matchedRule {
            addInfo("命中规则：\(matched.displayName)（尚未执行）")
        } else {
            addInfo("生效规则：系统默认（未覆盖）")
        }

        let deployment = model.deploymentInfo
        addInfo("合盖预演：现在合盖将 \(deployment.summary)", toolTip: deployment.warning)
        if let warning = deployment.warning {
            addInfo("注意：\(warning)")
        }
        if let lowBattery = model.lowBatteryWarning {
            addInfo("低电量：\(lowBattery)")
        }
        if let failure = model.executionState.failureMessage {
            addInfo("执行失败：\(failure)")
        } else if case .needsPermission = model.executionState {
            addInfo("尚未安装本地权限组件，规则不会改动系统")
        }

        addSeparator()

        let pauseItem = NSMenuItem(
            title: model.isPaused ? "恢复所有规则" : "暂停所有规则",
            action: #selector(togglePauseFromMenu),
            keyEquivalent: ""
        )
        pauseItem.target = self
        menu.addItem(pauseItem)

        let openItem = NSMenuItem(
            title: "打开主界面…",
            action: #selector(openMainWindowFromMenu),
            keyEquivalent: ""
        )
        openItem.target = self
        menu.addItem(openItem)

        addSeparator()

        let quitItem = NSMenuItem(
            title: "退出 PowerPuzzle",
            action: #selector(quitFromMenu),
            keyEquivalent: ""
        )
        quitItem.target = self
        menu.addItem(quitItem)
    }

    @objc private func togglePauseFromMenu() {
        model.togglePause()
    }

    @objc private func openMainWindowFromMenu() {
        showMainWindow()
    }

    @objc private func quitFromMenu() {
        NSApp.terminate(nil)
    }

    // MARK: - 主窗口

    private func showMainWindow() {
        if windowController == nil {
            windowController = MainWindowController(model: model)
        }
        windowController?.show()
    }
}
