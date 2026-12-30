import Foundation
import Combine
import AppKit
import IOKit.pwr_mgt
import PowerPuzzleCore

enum ExecutionState: Equatable {
    case idle
    case applying
    case applied
    case needsPermission
    case paused
    case failed(String)

    var failureMessage: String? {
        if case .failed(let message) = self { return message }
        return nil
    }
}

enum RuleRunStatus: Equatable {
    case inactive
    case active
    case needsPermission
    case failed
    case switching
    case lowBatteryProtected

    var badgeText: String? {
        switch self {
        case .inactive: return nil
        case .active: return "生效中"
        case .needsPermission: return "待授权"
        case .failed: return "执行失败"
        case .switching: return "切换中"
        case .lowBatteryProtected: return "低电量保护中"
        }
    }
}

enum MenuBarKind: Equatable {
    case paused
    case warning
    case host
    case normal
}

struct LowBatteryEvaluation {
    var needsApply: Bool
    var forceSleepNow: Bool
}

@MainActor
final class AppModel: ObservableObject {
    // MARK: 服务

    let configStore: ConfigStore
    let monitor: PowerMonitor
    let privilegeService: PrivilegeService
    let agentService: AgentService

    private let applyQueue = DispatchQueue(label: "com.powerpuzzle.apply", qos: .userInitiated)
    private var debounceWorkItem: DispatchWorkItem?
    private var applyGeneration = 0
    private var isShuttingDown = false
    private var heartbeatTimer: Timer?
    private var batteryTimer: Timer?
    private var warnedThisEpisode = false
    private var shutdownCompletion: ((Bool, String?) -> Void)?
    private var shutdownFinished = false

    // MARK: 持久化与界面状态

    @Published private(set) var settings: AppSettings
    @Published var draft = RuleDraft()
    @Published private(set) var autoMatchNotice: String?
    @Published private(set) var currentState = PowerState(power: .ac, lid: .open, hasExternalDisplay: false)
    @Published private(set) var committedState = PowerState(power: .ac, lid: .open, hasExternalDisplay: false)
    @Published private(set) var currentBatteryPercent: Int?
    @Published private(set) var appleClamshellCausesSleep: Bool?
    @Published private(set) var executionState: ExecutionState = .idle
    @Published private(set) var appliedRuleID: UUID?
    @Published private(set) var permissionStatus: PrivilegeStatus = .checking
    @Published private(set) var isInstallingPermissions = false
    @Published private(set) var permissionMessage: String?
    @Published private(set) var startupNotice: String?
    @Published private(set) var persistenceError: String?
    @Published private(set) var agentMessages: [String] = []
    @Published private(set) var isMonitoringPending = false
    @Published private(set) var lowBatteryForced = false
    @Published private(set) var lowBatteryWarning: String?
    @Published private(set) var lastAppliedAt: Date?
    @Published private(set) var simulatedBatteryEnabled = false
    @Published private(set) var simulatedBatteryPercent = 15
    @Published private(set) var screenHold: TemporaryHoldState?
    @Published private(set) var lidHold: TemporaryHoldState?
    @Published private(set) var selectedScreenDuration: HoldDuration = .unlimited
    @Published private(set) var selectedLidDuration: HoldDuration = .unlimited
    @Published private(set) var screenCustomMinutes: Int = 30
    @Published private(set) var lidCustomMinutes: Int = 30
    @Published private(set) var holdClock = Date()
    @Published private(set) var temporaryHoldError: String?
    @Published private(set) var powerFlow: PowerFlowSnapshot?
    @Published private(set) var fanAppliedSpeed: FanSpeedSetting = .automatic
    @Published private(set) var fanApplyError: String?
    @Published private(set) var fanApplyPending = false

    private var holdTimer: Timer?
    private var holdDeadlineTask: DispatchWorkItem?
    private var screenDisplayAssertion: IOPMAssertionID = 0
    private var screenSystemAssertion: IOPMAssertionID = 0
    private var lidSystemAssertion: IOPMAssertionID = 0
    private let telemetryMonitor = PowerTelemetryMonitor()
    private var loggedInitialFlow = false
    private let fanApplyQueue = DispatchQueue(label: "com.powerpuzzle.fan", qos: .userInitiated)
    private var fanApplyGeneration = 0
    private var lastRequestedFanCommand: FanCommand?
    private var fanRetryAfter: Date?

    private var isTerminatingRestore = false

    // MARK: 便捷属性

    var isPaused: Bool { settings.isPaused }
    var helperReady: Bool { permissionStatus == .installed }
    var isSwitchPending: Bool { isMonitoringPending || executionState == .applying }
    var effectiveBatteryPercent: Int? { simulatedBatteryEnabled ? simulatedBatteryPercent : currentBatteryPercent }
    var isScreenHoldActive: Bool { screenHold != nil }
    var isLidHoldActive: Bool { lidHold != nil }
    var hasTemporaryHold: Bool { screenHold != nil || lidHold != nil }
    var canUseTemporaryHolds: Bool { helperReady && !isPaused && !lowBatteryForced && !isShuttingDown }

    var matchedRule: Rule? {
        guard !settings.isPaused, !lowBatteryForced else { return nil }
        return RuleCatalog.enabledRule(in: settings.rules, for: committedState.combo)
    }

    var activeRule: Rule? {
        guard executionState == .applied, let appliedRuleID else { return nil }
        return settings.rules.first { $0.id == appliedRuleID }
    }

    var isHostModeActive: Bool {
        guard let activeRule else { return false }
        return committedState.lid == .closed &&
            committedState.power == .ac &&
            committedState.hasExternalDisplay &&
            activeRule.sleep.kind == .never
    }

    func ruleRunStatus(for rule: Rule) -> RuleRunStatus {
        guard !settings.isPaused else { return .inactive }
        let current = RuleCatalog.enabledRule(in: settings.rules, for: committedState.combo)
        guard rule.isEnabled, current?.id == rule.id else { return .inactive }
        if lowBatteryForced { return .lowBatteryProtected }
        switch executionState {
        case .applied:
            return appliedRuleID == rule.id ? .active : .switching
        case .needsPermission:
            return .needsPermission
        case .failed:
            return .failed
        case .applying, .idle:
            return .switching
        case .paused:
            return .inactive
        }
    }

    var deploymentInfo: DeploymentInfo {
        PolicyEngine.deployment(
            for: currentState,
            rules: settings.rules,
            paused: settings.isPaused,
            lowBatteryForced: lowBatteryForced,
            manualLidHoldActive: isLidHoldActive
        )
    }

    var menuBarKind: MenuBarKind {
        if executionState.failureMessage != nil { return .warning }
        if settings.isPaused { return .paused }
        if case .needsPermission = executionState { return .warning }
        if permissionStatus == .needsReinstall { return .warning }
        if case .failed = permissionStatus { return .warning }
        if permissionStatus == .notInstalled { return .warning }
        if lowBatteryForced || lowBatteryWarning != nil { return .warning }
        return isHostModeActive ? .host : .normal
    }

    var appVersion: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "1.2.0"
    }

    // MARK: 初始化

    init(
        configStore: ConfigStore = ConfigStore(),
        monitor: PowerMonitor = PowerMonitor()
    ) {
        self.configStore = configStore
        self.monitor = monitor
        self.privilegeService = PrivilegeService()
        self.agentService = AgentService()

        var initialLogs: [(LogLevel, String, String)] = []
        var loaded: AppSettings
        var loadError: String?
        do {
            if let saved = try configStore.load() {
                loaded = saved
                initialLogs.append((.info, "配置", "已载入配置：规则 \(saved.rules.count) 条，暂停状态：\(saved.isPaused ? "是" : "否")"))
            } else {
                loaded = AppSettings()
                try? configStore.save(loaded)
                initialLogs.append((.info, "配置", "首次启动：已创建默认规则与配置文件"))
            }
        } catch {
            let backup = configStore.preserveCorruptFile()
            loaded = AppSettings()
            try? configStore.save(loaded)
            loadError = "配置文件读取失败，已保留原文件并恢复默认设置。"
            initialLogs.append((.error, "配置", "配置文件损坏：\(error.localizedDescription)；备份：\(backup?.lastPathComponent ?? "失败")"))
        }
        self.settings = loaded
        self.persistenceError = loadError
        self.screenCustomMinutes = HoldDuration.clampedCustomMinutes(loaded.screenHoldCustomMinutes)
        self.lidCustomMinutes = HoldDuration.clampedCustomMinutes(loaded.lidHoldCustomMinutes)
        for (level, category, message) in initialLogs {
            _ = PowerLogger.shared.log(level, category: category, message: message)
        }
    }

    // MARK: 启动与停止

    func start() {
        _ = log(.info, "启动", "PowerPuzzle 启动（\(appVersion)，\(archiveName())）")
        _ = log(.info, "配置", "数据目录：\(AppPaths.dataDirectory.path)")

        if settings.baseline == nil {
            captureBaselineIfNeeded()
        }

        monitor.onChange = { [weak self] reason in
            Task { @MainActor [weak self] in
                self?.handleMonitorChange(reason)
            }
        }
        monitor.start()

        telemetryMonitor.onUpdate = { [weak self] snapshot in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.powerFlow = snapshot
                self.ensureCustomFanValues()
                self.refreshFanControl(reason: "温度联动")
                if !self.loggedInitialFlow, snapshot.mode != .starting {
                    self.loggedInitialFlow = true
                    _ = self.log(.info, "功率", "首次功率遥测：适配器 \(snapshot.adapterDisplay)，电池 \(snapshot.batteryDisplay)，整机 \(snapshot.systemDisplay)，来源 \(snapshot.sourceLabel)")
                }
            }
        }
        telemetryMonitor.start()

        let snapshot = monitor.readSnapshot()
        currentState = snapshot.state
        committedState = snapshot.state
        currentBatteryPercent = snapshot.batteryPercent
        appleClamshellCausesSleep = snapshot.appleClamshellCausesSleep
        _ = log(.info, "状态", "初始状态：\(snapshot.state.label)；电池 \(snapshot.batteryPercent.map { "\($0)%" } ?? "未知")；系统合盖是否导致睡眠：\(boolLabel(snapshot.appleClamshellCausesSleep))")
        if let causesSleep = snapshot.appleClamshellCausesSleep, snapshot.state.lid == .closed {
            _ = log(.info, "状态", "AppleClamshellCausesSleep = \(boolLabel(causesSleep))")
        }

        writeHeartbeat()
        startTimers()
        refreshPermissionOnStartup()
    }

    private func archiveName() -> String {
        #if arch(x86_64)
        return "x86_64"
        #elseif arch(arm64)
        return "arm64"
        #else
        return "unknown"
        #endif
    }

    private func boolLabel(_ value: Bool?) -> String {
        guard let value else { return "未知" }
        return value ? "是" : "否"
    }

    private func refreshPermissionOnStartup() {
        let status = privilegeService.checkStatus()
        permissionStatus = status
        if status == .installed {
            _ = log(.info, "权限", "本地权限组件自检通过")
        } else if status == .needsReinstall {
            _ = log(.warn, "权限", "本地权限组件版本不匹配，需要重新安装")
        } else if case .failed(let message) = status {
            _ = log(.error, "权限", "本地权限组件检查失败：\(message)")
        } else {
            _ = log(.info, "权限", "尚未安装本地权限组件，规则暂不会改动系统设置")
        }

        syncAgents(logMessages: true)
        if status == .installed {
            fanApplyError = nil
            lastRequestedFanCommand = nil
            reconcileSleepDisabledAtStartup()
        }
        fanRetryAfter = nil
        refreshFanControl(reason: "启动匹配")
        applyWithLowBatteryCheck(reason: "启动匹配")
    }

    private func captureBaselineIfNeeded() {
        guard settings.baseline == nil else { return }
        let custom = PowerSettingsReader.readCustom()
        let liveSleepDisabled = PowerSettingsReader.readSleepDisabled() ?? false
        let ac = custom?.ac ?? SourceSettings.fallback
        let battery = custom?.battery ?? SourceSettings.fallback
        let source = custom == nil ? "读取失败，使用保守默认值" : "首次运行采集"
        let baseline = BaselineSnapshot(
            ac: ac,
            battery: battery,
            capturedAt: Date(),
            sleepDisabledAtCapture: liveSleepDisabled,
            source: source
        )
        var updated = settings
        updated.baseline = baseline
        settings = updated
        saveSettings()
        _ = log(
            custom == nil ? .error : .info,
            "配置",
            "已采集系统电源基准：插电 睡眠 \(ac.sleep) 分钟 / 关屏 \(ac.displaySleep) 分钟 / 网络唤醒 \(ac.womp)，电池 睡眠 \(battery.sleep) 分钟 / 关屏 \(battery.displaySleep) 分钟 / 网络唤醒 \(battery.womp)；采集时全局禁睡：\(liveSleepDisabled ? "开" : "关")（\(source)）"
        )
    }

    // MARK: 定时器与心跳

    private func startTimers() {
        stopTimers()

        let heartbeat = Timer(timeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.writeHeartbeat()
            }
        }
        RunLoop.main.add(heartbeat, forMode: .common)
        heartbeatTimer = heartbeat

        let battery = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.periodicCheck()
            }
        }
        RunLoop.main.add(battery, forMode: .common)
        batteryTimer = battery
    }

    private func stopTimers() {
        heartbeatTimer?.invalidate()
        heartbeatTimer = nil
        batteryTimer?.invalidate()
        batteryTimer = nil
        holdTimer?.invalidate()
        holdTimer = nil
        holdDeadlineTask?.cancel()
        holdDeadlineTask = nil
    }

    private func writeHeartbeat() {
        AppPaths.ensureDirectories()
        let data = Data("\(Date().timeIntervalSince1970)\n".utf8)
        try? data.write(to: AppPaths.heartbeatFile, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: AppPaths.heartbeatFile.path)
    }

    private func periodicCheck() {
        guard !isShuttingDown else { return }
        let snapshot = monitor.readSnapshot()
        currentBatteryPercent = snapshot.batteryPercent
        appleClamshellCausesSleep = snapshot.appleClamshellCausesSleep
        if snapshot.state != currentState {
            _ = log(.info, "状态", "定期校验发现状态变化：\(currentState.label) → \(snapshot.state.label)")
            handleSnapshotFromPeriodicCheck(snapshot)
            return
        }
        let evaluation = evaluateLowBattery(reason: "电量定期检查")
        if evaluation.needsApply {
            applyNow(reason: "低电量保护", forceSleepNow: evaluation.forceSleepNow)
        }
    }

    // MARK: 状态监听

    private func handleMonitorChange(_ reason: PowerMonitor.ChangeReason) {
        guard !isShuttingDown else { return }
        if reason == .sleep {
            _ = log(.info, "状态", "系统即将睡眠")
            return
        }

        let snapshot = monitor.readSnapshot()
        currentBatteryPercent = snapshot.batteryPercent
        appleClamshellCausesSleep = snapshot.appleClamshellCausesSleep
        handleIncomingSnapshot(snapshot, reason: reason)
    }

    private func handleSnapshotFromPeriodicCheck(_ snapshot: PowerMonitor.Snapshot) {
        handleIncomingSnapshot(snapshot, reason: .periodicCheck)
    }

    private func handleIncomingSnapshot(_ snapshot: PowerMonitor.Snapshot, reason: PowerMonitor.ChangeReason) {
        let previous = currentState
        let newState = snapshot.state
        currentState = newState

        if reason == .wake {
            debounceWorkItem?.cancel()
            debounceWorkItem = nil
            isMonitoringPending = false
            _ = log(.info, "状态", "系统唤醒，重新读取并匹配：\(newState.label)")
            commitSnapshot(snapshot, reason: "系统唤醒")
            return
        }

        if newState != previous {
            let delay = debounceDelay(for: newState)
            _ = log(.info, "状态", "检测到状态变化（\(reasonText(reason))）：\(previous.label) → \(newState.label)，等待 \(String(format: "%.1f", delay)) 秒稳定")
        }

        if newState == committedState {
            if debounceWorkItem != nil {
                debounceWorkItem?.cancel()
                debounceWorkItem = nil
                isMonitoringPending = false
                _ = log(.info, "状态", "状态抖动后回到已确认状态，取消本次切换")
            }
            let evaluation = evaluateLowBattery(reason: "状态事件")
            if evaluation.needsApply {
                applyNow(reason: "低电量保护", forceSleepNow: evaluation.forceSleepNow)
            }
            return
        }

        if reason == .screensWake {
            _ = log(.info, "状态", "屏幕唤醒，确认当前状态：\(newState.label)")
        }
        scheduleStateCommit(delay: debounceDelay(for: newState))
    }

    private func debounceDelay(for state: PowerState) -> TimeInterval {
        if state.power != committedState.power || state.hasExternalDisplay != committedState.hasExternalDisplay {
            return 2.0
        }
        if state.lid != committedState.lid {
            return 0.3
        }
        return 0.3
    }

    private func reasonText(_ reason: PowerMonitor.ChangeReason) -> String {
        switch reason {
        case .powerSource: return "供电变化"
        case .clamshell: return "合盖状态变化"
        case .display: return "显示器变化"
        case .wake: return "系统唤醒"
        case .screensWake: return "屏幕唤醒"
        case .sleep: return "系统睡眠"
        case .sessionBecameActive: return "会话恢复"
        case .periodicCheck: return "定期校验"
        }
    }

    private func scheduleStateCommit(delay: TimeInterval) {
        debounceWorkItem?.cancel()
        isMonitoringPending = true
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor [weak self] in
                self?.commitAfterDebounce()
            }
        }
        debounceWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func commitAfterDebounce() {
        guard !isShuttingDown else { return }
        debounceWorkItem = nil
        let snapshot = monitor.readSnapshot()
        currentBatteryPercent = snapshot.batteryPercent
        appleClamshellCausesSleep = snapshot.appleClamshellCausesSleep
        if snapshot.state != currentState {
            // 事件丢失或抖动尚未收敛：以最新读数重新开始稳定计时。
            currentState = snapshot.state
            if snapshot.state == committedState {
                isMonitoringPending = false
                _ = log(.info, "状态", "稳定计时结束时已回到原状态，取消切换")
                let evaluation = evaluateLowBattery(reason: "状态稳定")
                if evaluation.needsApply {
                    applyNow(reason: "低电量保护", forceSleepNow: evaluation.forceSleepNow)
                }
            } else {
                scheduleStateCommit(delay: debounceDelay(for: snapshot.state))
            }
            return
        }
        isMonitoringPending = false
        commitSnapshot(snapshot, reason: "状态稳定")
    }

    private func commitSnapshot(_ snapshot: PowerMonitor.Snapshot, reason: String) {
        currentState = snapshot.state
        committedState = snapshot.state
        currentBatteryPercent = snapshot.batteryPercent
        appleClamshellCausesSleep = snapshot.appleClamshellCausesSleep
        isMonitoringPending = false
        _ = log(.info, "状态", "状态确认（\(reason)）：\(snapshot.state.label)；系统合盖状态：\(boolLabel(snapshot.appleClamshellState))；合盖是否导致睡眠：\(boolLabel(snapshot.appleClamshellCausesSleep))")
        applyWithLowBatteryCheck(reason: reason)
    }

    // MARK: 低电量

    @discardableResult
    private func evaluateLowBattery(reason: String) -> LowBatteryEvaluation {
        guard permissionStatus == .installed else {
            if lowBatteryForced || lowBatteryWarning != nil {
                _ = log(.info, "低电量", "本地权限组件未就绪，低电量保护暂不生效（\(reason)）")
            }
            lowBatteryForced = false
            lowBatteryWarning = nil
            warnedThisEpisode = false
            return LowBatteryEvaluation(needsApply: false, forceSleepNow: false)
        }
        let percent = effectiveBatteryPercent
        let onBattery = committedState.power == .battery
        let keepsAwake = PolicyEngine.keepsAwake(
            state: committedState,
            rules: settings.rules,
            settings: settings,
            lowBatteryForced: lowBatteryForced,
            manualScreenHoldActive: isScreenHoldActive,
            manualLidHoldActive: isLidHoldActive
        )
        let action = LowBatteryPolicy.evaluate(
            percent: percent,
            onBattery: onBattery,
            enabled: settings.lowBatteryProtectionEnabled,
            warningPercent: settings.lowBatteryWarningPercent,
            criticalPercent: settings.lowBatteryCriticalPercent,
            keepsAwake: keepsAwake,
            paused: settings.isPaused,
            alreadyForced: lowBatteryForced
        )

        var result = LowBatteryEvaluation(needsApply: false, forceSleepNow: false)

        if action == .force {
            if hasTemporaryHold {
                stopAllTemporaryHolds(applyAfter: false, reason: "低电量强制保护")
            }
            lowBatteryForced = true
            result.needsApply = true
            result.forceSleepNow = true
            warnedThisEpisode = true
            _ = log(.warn, "低电量", "电量 \(percent ?? 0)% 低于强制阈值 \(settings.lowBatteryCriticalPercent)%，触发强制睡眠保护")
            notifyLowBattery(
                title: "低电量保护已触发",
                body: "电池电量 \(percent ?? 0)% 低于 \(settings.lowBatteryCriticalPercent)%。已恢复睡眠策略，并让 Mac 进入睡眠。"
            )
        } else if action == .ended {
            if lowBatteryForced {
                lowBatteryForced = false
                result.needsApply = true
                _ = log(.info, "低电量", "供电或电量恢复，解除强制睡眠保护，重新匹配规则")
            }
        }

        // 维护界面上的低电量提示。强制保护优先。
        if lowBatteryForced {
            let levelText = percent.map { "\($0)%" } ?? "未知"
            lowBatteryWarning = "低电量保护生效中（电量 \(levelText)）：已强制接管睡眠策略。"
        } else if settings.lowBatteryProtectionEnabled,
                  !settings.isPaused,
                  onBattery,
                  let percent,
                  percent <= settings.lowBatteryWarningPercent,
                  PolicyEngine.keepsAwake(
                      state: committedState,
                      rules: settings.rules,
                      settings: settings,
                      lowBatteryForced: false,
                      manualScreenHoldActive: isScreenHoldActive,
                      manualLidHoldActive: isLidHoldActive
                  ) {
            lowBatteryWarning = "电池电量 \(percent)% 低于 \(settings.lowBatteryWarningPercent)%，当前策略或临时保持可能阻止睡眠。"
            if !warnedThisEpisode {
                warnedThisEpisode = true
                _ = log(.warn, "低电量", "电量预警：\(percent)% 低于 \(settings.lowBatteryWarningPercent)%，当前规则、合盖预置或临时保持可能阻止睡眠")
                notifyLowBattery(
                    title: "电池电量偏低",
                    body: "当前电量 \(percent)%，低于预警阈值 \(settings.lowBatteryWarningPercent)%。当前规则或临时保持可能让 Mac 保持清醒，请连接电源或考虑暂停。"
                )
            }
        } else {
            if lowBatteryWarning != nil {
                _ = log(.info, "低电量", "低电量提示解除（\(reason)）")
            }
            lowBatteryWarning = nil
            if !lowBatteryForced {
                warnedThisEpisode = false
            }
        }
        return result
    }

    private func notifyLowBattery(title: String, body: String) {
        NotificationService.shared.send(
            title: title,
            body: body,
            identifier: "com.powerpuzzle.lowbattery.\(UUID().uuidString)"
        ) { [weak self] delivered in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if delivered {
                    _ = self.log(.info, "低电量", "已发送系统通知：\(title)")
                } else {
                    _ = self.log(.warn, "低电量", "系统通知未能发送（可能未授权），界面提示仍然可见：\(title)")
                }
            }
        }
    }

    private func applyWithLowBatteryCheck(reason: String) {
        let evaluation = evaluateLowBattery(reason: reason)
        applyNow(reason: reason, forceSleepNow: evaluation.forceSleepNow)
    }

    // MARK: 策略执行

    private func applyNow(reason: String, forceSleepNow: Bool = false) {
        guard !isShuttingDown else { return }
        applyGeneration += 1
        let generation = applyGeneration
        let plan = PolicyEngine.makePlan(
            state: committedState,
            rules: settings.rules,
            settings: settings,
            lowBatteryForced: lowBatteryForced,
            manualLidHoldActive: isLidHoldActive
        )

        guard permissionStatus == .installed else {
            appliedRuleID = nil
            executionState = settings.isPaused ? .paused : .needsPermission
            _ = log(.info, "执行", "\(reason)：尚未安装本地权限组件，未改动系统电源设置")
            return
        }

        executionState = .applying
        let shouldSleepNow = plan.shouldSleepNow || forceSleepNow
        let desired = plan.desiredSettings
        let privilege = privilegeService

        applyQueue.async { [weak self] in
            let result = privilege.apply(desired)
            let sleepResult: HelperCallResult? = (result.ok && shouldSleepNow) ? privilege.sleepNow() : nil
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.finishApply(
                    generation: generation,
                    plan: plan,
                    desired: desired,
                    result: result,
                    sleepResult: sleepResult,
                    reason: reason
                )
            }
        }
    }

    private func finishApply(
        generation: Int,
        plan: PolicyPlan,
        desired: PowerSettingsSnapshot,
        result: HelperCallResult,
        sleepResult: HelperCallResult?,
        reason: String
    ) {
        let isCurrent = generation == applyGeneration && !isShuttingDown
        let sleepFailed = sleepResult.map { !$0.ok } ?? false
        let overallSuccess = result.ok && !sleepFailed

        let matched = plan.matchedRuleID.flatMap { id in settings.rules.first { $0.id == id } }
        let ruleLabel: String
        if plan.isPaused {
            ruleLabel = "已暂停"
        } else if plan.isLowBatteryForced {
            ruleLabel = "低电量强制保护"
        } else if let matched {
            ruleLabel = "\(matched.displayName)（\(matched.combo.label)）"
        } else {
            ruleLabel = "系统默认"
        }

        let title = "\(reason)：\(ruleLabel) → \(overallSuccess ? "成功" : "失败")"
        _ = log(overallSuccess ? .info : .error, "执行", title)
        for record in result.commands {
            logCommandRecord(record)
        }
        if let sleepResult {
            for record in sleepResult.commands {
                logCommandRecord(record)
            }
        }
        if !overallSuccess {
            if let failure = sleepResult, !failure.ok {
                _ = log(.error, "执行", "立即睡眠请求失败：\(failure.summary)")
            } else {
                _ = log(.error, "执行", "策略执行失败：\(result.summary)")
            }
        } else {
            _ = log(.info, "执行", "已应用：插电 睡眠 \(desired.ac.sleep) / 关屏 \(desired.ac.displaySleep) / 网络唤醒 \(desired.ac.womp)，电池 睡眠 \(desired.battery.sleep) / 关屏 \(desired.battery.displaySleep) / 网络唤醒 \(desired.battery.womp)，全局禁睡 \(desired.sleepDisabled ? "开" : "关")")
        }

        guard isCurrent else { return }

        if overallSuccess {
            if plan.isPaused || plan.isLowBatteryForced {
                appliedRuleID = nil
            } else {
                appliedRuleID = plan.activeRuleID
            }
            executionState = plan.isPaused ? .paused : .applied
            lastAppliedAt = Date()
        } else {
            appliedRuleID = nil
            executionState = .failed(friendlyFailure(result: result, sleepResult: sleepResult))
            if plan.manualLidHoldActive, isLidHoldActive {
                rollbackLidHoldAfterFailedApply()
            }
        }
    }

    private func logCommandRecord(_ record: CommandRecord) {
        let output = record.succeeded ? "成功" : "失败（退出码 \(record.exitCode)）"
        var message = "执行：\(record.command) → \(output)"
        if let stderr = record.stderr, !stderr.isEmpty {
            message += "；错误：\(stderr)"
        }
        _ = log(record.succeeded ? .info : .error, "命令", message)
    }

    private func friendlyFailure(result: HelperCallResult, sleepResult: HelperCallResult?) -> String {
        let raw = (sleepResult?.ok == false ? sleepResult?.summary : nil) ?? result.summary
        let lower = raw.lowercased()
        if lower.contains("password") || lower.contains("sudoers") || lower.contains("permission") || lower.contains("root") {
            return "本地权限组件不可用，请在设置中重新安装权限组件"
        }
        if lower.contains("configuration") || lower.contains("校验") || lower.contains("失败") {
            return "系统拒绝了这次电源设置，请查看日志了解详情"
        }
        return "本地权限组件执行失败，请查看日志了解详情"
    }

    // MARK: 风扇控制

    /// 左右风扇共同支持的范围；曲线模式下所有风扇使用同一个目标 RPM。
    var fanCurveRange: FanRPMRange? {
        let fans = powerFlow?.fanReadings ?? []
        guard !fans.isEmpty else { return nil }
        let minima = fans.compactMap(\.minRPM).filter { $0.isFinite && $0 > 0 }
        let maxima = fans.compactMap(\.maxRPM).filter { $0.isFinite && $0 > 0 }
        guard minima.count == fans.count, maxima.count == fans.count,
              let minimum = minima.max(), let maximum = maxima.min(),
              maximum > minimum else { return nil }
        let lower = Int(minimum.rounded(.up))
        let upper = Int(maximum.rounded(.down))
        guard upper > lower else { return nil }
        return FanRPMRange(minRPM: lower, maxRPM: upper)
    }

    private func curveTargets() -> [FanRPMTarget]? {
        let fans = powerFlow?.fanReadings ?? []
        guard let range = fanCurveRange,
              let temperature = powerFlow?.fanTemperatureCelsius,
              temperature.isFinite, !fans.isEmpty else { return nil }
        let rpm = settings.fanControl.curve.rpm(at: temperature, range: range)
        return fans.map { FanRPMTarget(index: $0.index, rpm: rpm) }.sorted { $0.index < $1.index }
    }

    private func refreshFanControl(reason: String) {
        let active = settings.fanControl.enabled && !settings.isPaused
        let desired = FanPolicy.desiredSpeed(
            settings: settings.fanControl,
            temperatureCelsius: powerFlow?.fanTemperatureCelsius,
            currentlyForced: fanAppliedSpeed != .automatic,
            paused: settings.isPaused
        )
        if active {
            requestFanSpeed(desired, reason: reason)
            return
        }
        // 未启用/暂停时，只有本应用确实接管过风扇才恢复系统自动；否则不干预其他风扇工具。
        let needsRelease = fanAppliedSpeed != .automatic || fanApplyPending
        guard needsRelease else { return }
        if permissionStatus != .installed {
            fanApplyError = "本地权限组件不可用，无法恢复风扇系统自动控制。"
            return
        }
        requestFanSpeed(.automatic, reason: reason)
    }

    private func requestFanSpeed(_ speed: FanSpeedSetting, reason: String) {
        guard !isShuttingDown else { return }
        guard permissionStatus == .installed else {
            if speed != .automatic {
                fanApplyError = permissionStatus == .needsReinstall
                    ? "本地权限组件需要重新安装后才能控制风扇。"
                    : "本地权限组件未就绪，风扇控制暂不可用。"
            }
            return
        }
        if let retryAfter = fanRetryAfter, Date() < retryAfter { return }
        let command: FanCommand
        switch speed {
        case .automatic:
            command = .automatic
        case .custom:
            guard let targets = normalizedCustomTargets(), !targets.isEmpty else {
                fanApplyError = "尚无可用的风扇遥测，无法应用自定义转速。"
                return
            }
            command = .custom(targets)
        case .curve:
            guard let targets = curveTargets(), !targets.isEmpty else {
                fanApplyError = "尚无可用的风扇遥测或温度，无法应用风扇曲线。"
                return
            }
            command = .custom(targets)
        default:
            command = .percent(speed)
        }
        guard command != lastRequestedFanCommand else { return }
        lastRequestedFanCommand = command
        fanApplyGeneration += 1
        let generation = fanApplyGeneration
        fanApplyPending = true
        fanApplyError = nil
        let privilege = privilegeService
        fanApplyQueue.async { [weak self] in
            let result = privilege.setFan(command)
            Task { @MainActor [weak self] in
                guard let self, generation == self.fanApplyGeneration else { return }
                self.fanApplyPending = false
                if result.ok {
                    self.fanAppliedSpeed = speed
                    self.fanApplyError = nil
                    self.fanRetryAfter = nil
                    _ = self.log(.info, "风扇", "\(reason)：\(result.summary)")
                } else {
                    self.lastRequestedFanCommand = nil
                    self.fanRetryAfter = Date().addingTimeInterval(10)
                    self.fanApplyError = "风扇设置失败：\(result.summary)"
                    _ = self.log(.error, "风扇", "\(reason)：\(result.summary)")
                }
            }
        }
    }

    // MARK: 权限与后台项

    func refreshPermissionStatus() {
        let status = privilegeService.checkStatus()
        permissionStatus = status
        if status != .installed, hasTemporaryHold {
            stopAllTemporaryHolds(applyAfter: false, reason: "本地权限组件不可用")
            temporaryHoldError = "本地权限组件不可用，临时保持已自动关闭。"
        }
        if status == .installed {
            _ = log(.info, "权限", "重新检测：本地权限组件可用")
            permissionMessage = nil
            fanApplyError = nil
            lastRequestedFanCommand = nil
        } else {
            _ = log(.warn, "权限", "重新检测：本地权限组件不可用")
        }
        if status != .installed {
            fanApplyError = "本地权限组件不可用，风扇控制暂时无法生效。"
        }
        fanRetryAfter = nil
        refreshFanControl(reason: "权限重新检测")
        syncAgents(logMessages: true)
        applyWithLowBatteryCheck(reason: "权限重新检测")
    }

    func installPrivileges() {
        guard !isInstallingPermissions else { return }
        isInstallingPermissions = true
        permissionMessage = nil

        Task.detached(priority: .userInitiated) { [weak self] in
            let outcome = PrivilegeService().installPrivileges()
            await MainActor.run { [weak self] in
                self?.finishPrivilegeInstall(outcome)
            }
        }
    }

    private func finishPrivilegeInstall(_ outcome: PrivilegeService.InstallOutcome) {
        isInstallingPermissions = false
        guard outcome.success else {
            permissionMessage = outcome.message
            permissionStatus = privilegeService.checkStatus()
            var logMessage = "安装权限组件未完成：\(outcome.message)"
            if let detail = outcome.debugDetail, !detail.isEmpty {
                logMessage += "；系统返回：\(detail)"
            }
            _ = log(.error, "权限", logMessage)
            return
        }

        permissionStatus = privilegeService.checkStatus()
        fanApplyError = nil
        lastRequestedFanCommand = nil
        var updated = settings
        updated.lastPermissionInstallAt = Date()
        settings = updated
        saveSettings()
        syncAgents(logMessages: true)

        _ = log(.info, "权限", "首次授权完成：本地权限组件已安装，后续切换策略使用非交互方式")
        appendStartupNotice("本地权限组件已就绪。首次授权已完成，之后切换策略不会再询问密码。")
        fanRetryAfter = nil
        refreshFanControl(reason: "权限组件就绪")
        reconcileSleepDisabledAtStartup()
        let evaluation = evaluateLowBattery(reason: "权限组件就绪")
        applyNow(reason: "权限组件就绪", forceSleepNow: evaluation.forceSleepNow || lowBatteryForced)
    }

    private func syncAgents(logMessages: Bool) {
        // 看门狗只需要本地权限组件存在即可运行；版本不匹配时也保留它，
        // 这样升级权限组件前仍能兜底清除残留的全局禁睡。
        let helperAvailable = FileManager.default.isExecutableFile(atPath: AppPaths.helperInstallPath)
        let messages = agentService.sync(
            launchAtLogin: settings.launchAtLogin,
            helperAvailable: helperAvailable
        )
        agentMessages = messages
        if logMessages {
            for message in messages {
                _ = log(.info, "后台", message)
            }
        }
    }

    private func reconcileSleepDisabledAtStartup() {
        guard permissionStatus == .installed else { return }
        guard PowerSettingsReader.readSleepDisabled() == true else { return }

        let result = privilegeService.clearSleepDisabled()
        if result.ok {
            _ = log(.warn, "启动对账", "检测到系统残留全局禁睡，已恢复为允许睡眠")
            for record in result.commands {
                logCommandRecord(record)
            }
            appendStartupNotice("启动对账：发现上次异常退出残留的全局禁用睡眠，已恢复并重新匹配当前规则。")
        } else {
            _ = log(.error, "启动对账", "清除残留全局禁睡失败：\(result.summary)")
            for record in result.commands {
                logCommandRecord(record)
            }
            permissionMessage = "未能清除上次残留的全局禁用睡眠，请重新安装权限组件或查看日志"
        }
    }

    func dismissStartupNotice() {
        startupNotice = nil
    }

    func dismissPermissionMessage() {
        permissionMessage = nil
    }

    func dismissPersistenceError() {
        persistenceError = nil
    }

    private func appendStartupNotice(_ message: String) {
        if let existing = startupNotice, !existing.isEmpty {
            startupNotice = existing + " " + message
        } else {
            startupNotice = message
        }
    }

    // MARK: 临时保持（保持屏幕 / 合盖不睡眠）

    private func acquireScreenAssertions() -> Bool {
        if screenDisplayAssertion != 0 && screenSystemAssertion != 0 { return true }
        releaseScreenAssertions()
        guard let display = createAssertion(
            type: kIOPMAssertionTypePreventUserIdleDisplaySleep,
            name: "PowerPuzzle：保持屏幕（显示器）"
        ) else { return false }
        guard let system = createAssertion(
            type: kIOPMAssertionTypePreventUserIdleSystemSleep,
            name: "PowerPuzzle：保持屏幕"
        ) else {
            IOPMAssertionRelease(display)
            return false
        }
        screenDisplayAssertion = display
        screenSystemAssertion = system
        return true
    }

    private func acquireLidAssertion() -> Bool {
        if lidSystemAssertion != 0 { return true }
        guard let system = createAssertion(
            type: kIOPMAssertionTypePreventUserIdleSystemSleep,
            name: "PowerPuzzle：合盖不睡眠"
        ) else { return false }
        lidSystemAssertion = system
        return true
    }

    private func createAssertion(type: String, name: String) -> IOPMAssertionID? {
        var id: IOPMAssertionID = 0
        let result = IOPMAssertionCreateWithName(
            type as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            name as CFString,
            &id
        )
        return result == kIOReturnSuccess ? id : nil
    }

    private func releaseScreenAssertions() {
        if screenDisplayAssertion != 0 {
            IOPMAssertionRelease(screenDisplayAssertion)
            screenDisplayAssertion = 0
        }
        if screenSystemAssertion != 0 {
            IOPMAssertionRelease(screenSystemAssertion)
            screenSystemAssertion = 0
        }
    }

    private func releaseLidAssertion() {
        if lidSystemAssertion != 0 {
            IOPMAssertionRelease(lidSystemAssertion)
            lidSystemAssertion = 0
        }
    }

    func startScreenHold(duration: HoldDuration? = nil) {
        let duration = duration ?? selectedScreenDuration
        selectedScreenDuration = duration
        guard canUseTemporaryHolds else { return }
        let customMinutes = duration == .custom ? screenCustomMinutes : nil
        temporaryHoldError = nil
        if screenHold == nil, !acquireScreenAssertions() {
            temporaryHoldError = "无法创建保持屏幕的电源断言，请查看日志。"
            _ = log(.error, "临时保持", "保持屏幕启动失败：无法创建电源断言")
            return
        }
        screenHold = TemporaryHoldState(startedAt: Date(), duration: duration, customMinutes: customMinutes)
        holdClock = Date()
        refreshHoldTimer()
        _ = log(.info, "临时保持", "开启保持屏幕：\(duration.title(customMinutes: customMinutes))；使用电源断言，不修改 pmset")
        applyWithLowBatteryCheck(reason: "开启保持屏幕")
    }

    func stopScreenHold() {
        guard screenHold != nil else { return }
        let label = screenHold?.durationTitle ?? "—"
        screenHold = nil
        releaseScreenAssertions()
        temporaryHoldError = nil
        holdClock = Date()
        refreshHoldTimer()
        _ = log(.info, "临时保持", "关闭保持屏幕（定时：\(label)）")
        applyWithLowBatteryCheck(reason: "关闭保持屏幕")
    }

    func startLidHold(duration: HoldDuration? = nil) {
        let duration = duration ?? selectedLidDuration
        selectedLidDuration = duration
        guard canUseTemporaryHolds else { return }
        let customMinutes = duration == .custom ? lidCustomMinutes : nil
        temporaryHoldError = nil
        if lidHold == nil, !acquireLidAssertion() {
            temporaryHoldError = "无法创建合盖不睡眠的电源断言，请查看日志。"
            _ = log(.error, "临时保持", "合盖不睡眠启动失败：无法创建电源断言")
            return
        }
        lidHold = TemporaryHoldState(startedAt: Date(), duration: duration, customMinutes: customMinutes)
        holdClock = Date()
        refreshHoldTimer()
        _ = log(.info, "临时保持", "开启合盖不睡眠：\(duration.title(customMinutes: customMinutes))；将请求全局禁用睡眠")
        applyWithLowBatteryCheck(reason: "开启合盖不睡眠")
    }

    func stopLidHold() {
        guard lidHold != nil else { return }
        let label = lidHold?.durationTitle ?? "—"
        lidHold = nil
        releaseLidAssertion()
        temporaryHoldError = nil
        holdClock = Date()
        refreshHoldTimer()
        _ = log(.info, "临时保持", "关闭合盖不睡眠（定时：\(label)）")
        applyWithLowBatteryCheck(reason: "关闭合盖不睡眠")
    }

    func setScreenHoldActive(_ active: Bool) {
        if active { startScreenHold() } else { stopScreenHold() }
    }

    func setLidHoldActive(_ active: Bool) {
        if active { startLidHold() } else { stopLidHold() }
    }

    func selectScreenDuration(_ duration: HoldDuration) {
        selectedScreenDuration = duration
        if canUseTemporaryHolds { startScreenHold(duration: duration) }
    }

    func selectLidDuration(_ duration: HoldDuration) {
        selectedLidDuration = duration
        if canUseTemporaryHolds { startLidHold(duration: duration) }
    }

    func setScreenCustomMinutes(_ minutes: Int) {
        screenCustomMinutes = HoldDuration.clampedCustomMinutes(minutes)
        var updated = settings
        updated.screenHoldCustomMinutes = screenCustomMinutes
        settings = updated
        saveSettings()
        guard selectedScreenDuration == .custom else { return }
        if canUseTemporaryHolds { startScreenHold(duration: .custom) }
    }

    func setLidCustomMinutes(_ minutes: Int) {
        lidCustomMinutes = HoldDuration.clampedCustomMinutes(minutes)
        var updated = settings
        updated.lidHoldCustomMinutes = lidCustomMinutes
        settings = updated
        saveSettings()
        guard selectedLidDuration == .custom else { return }
        if canUseTemporaryHolds { startLidHold(duration: .custom) }
    }

    private func stopAllTemporaryHolds(applyAfter: Bool, reason: String) {
        let screenWasActive = screenHold != nil
        let lidWasActive = lidHold != nil
        guard screenWasActive || lidWasActive else { return }
        screenHold = nil
        lidHold = nil
        releaseScreenAssertions()
        releaseLidAssertion()
        temporaryHoldError = nil
        holdClock = Date()
        refreshHoldTimer()
        _ = log(.info, "临时保持", "停止全部临时保持：\(reason)（保持屏幕：\(screenWasActive ? "开" : "关")，合盖不睡眠：\(lidWasActive ? "开" : "关")）")
        if applyAfter {
            applyWithLowBatteryCheck(reason: "停止临时保持")
        }
    }

    private func refreshHoldTimer() {
        let needsClock = (screenHold?.durationSeconds != nil) || (lidHold?.durationSeconds != nil)
        if needsClock {
            if holdTimer == nil {
                let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
                    Task { @MainActor [weak self] in
                        self?.holdTick()
                    }
                }
                RunLoop.main.add(timer, forMode: .common)
                holdTimer = timer
            }
        } else {
            holdTimer?.invalidate()
            holdTimer = nil
        }

        // 独立于 1 秒界面刷新：在最近一个到期点补一次精确检查，避免界面定时器被节流时漏掉释放。
        holdDeadlineTask?.cancel()
        holdDeadlineTask = nil
        let deadlines = [screenHold?.endsAt, lidHold?.endsAt].compactMap { $0 }
        guard let next = deadlines.min() else { return }
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor [weak self] in
                self?.holdTick()
            }
        }
        holdDeadlineTask = work
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + max(0.05, next.timeIntervalSinceNow), execute: work)
    }

    private func holdTick() {
        guard !isShuttingDown else { return }
        let now = Date()
        holdClock = now
        let screenExpired = screenHold?.isExpired(at: now) ?? false
        let lidExpired = lidHold?.isExpired(at: now) ?? false
        guard screenExpired || lidExpired else { return }
        var stopped: [String] = []
        if screenExpired {
            screenHold = nil
            releaseScreenAssertions()
            stopped.append("保持屏幕")
        }
        if lidExpired {
            lidHold = nil
            releaseLidAssertion()
            stopped.append("合盖不睡眠")
        }
        temporaryHoldError = nil
        holdClock = Date()
        refreshHoldTimer()
        _ = log(.info, "临时保持", "定时结束：\(stopped.joined(separator: "、"))")
        applyWithLowBatteryCheck(reason: "临时保持到期")
    }

    /// 合盖不睡眠的 apply 失败时调用：断言释放并尝试恢复基准，避免界面误报生效。
    private func rollbackLidHoldAfterFailedApply() {
        guard lidHold != nil else { return }
        lidHold = nil
        releaseLidAssertion()
        temporaryHoldError = "合盖不睡眠启动失败，已自动关闭。请检查权限组件或查看日志。"
        holdClock = Date()
        refreshHoldTimer()
        _ = log(.warn, "临时保持", "合盖不睡眠的电源设置未能应用，已关闭临时保持并尝试恢复规则预演")
        DispatchQueue.main.async { [weak self] in
            self?.applyNow(reason: "合盖不睡眠失败恢复")
        }
    }

    // MARK: 退出恢复

    func shutdown(completion: @escaping (Bool, String?) -> Void) {
        guard !isShuttingDown else { return }
        isShuttingDown = true
        shutdownFinished = false
        shutdownCompletion = completion
        if hasTemporaryHold {
            stopAllTemporaryHolds(applyAfter: false, reason: "退出")
        }
        stopTimers()
        debounceWorkItem?.cancel()
        debounceWorkItem = nil
        applyGeneration += 1
        _ = log(.info, "退出", "准备退出：恢复系统基准电源策略并关闭全局禁睡")

        let helperExists = FileManager.default.isExecutableFile(atPath: AppPaths.helperInstallPath)
        guard helperExists else {
            _ = log(.info, "退出", "未发现本地权限组件，无需恢复系统设置")
            DispatchQueue.main.async { [weak self] in
                self?.completeShutdown(success: true, message: nil)
            }
            return
        }

        let restore = settings.baselineSettings
        let privilege = privilegeService
        let fanWasActive = (settings.fanControl.enabled && !settings.isPaused) || fanAppliedSpeed != .automatic || fanApplyPending
        let shouldResetFan = permissionStatus == .installed && fanWasActive
        fanApplyGeneration += 1
        let fanQueue = fanApplyQueue
        isTerminatingRestore = true
        applyQueue.async { [weak self] in
            let fanResult: HelperCallResult?
            if shouldResetFan {
                var resetResult: HelperCallResult!
                fanQueue.sync {
                    resetResult = privilege.setFan(.automatic)
                }
                fanResult = resetResult
            } else {
                fanResult = nil
            }
            let result = privilege.apply(restore)
            let finalResult = result.ok ? result : privilege.clearSleepDisabled()
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isTerminatingRestore = false
                for record in result.commands {
                    self.logCommandRecord(record)
                }
                if !result.ok {
                    for record in finalResult.commands {
                        self.logCommandRecord(record)
                    }
                }
                if let fanResult {
                    if fanResult.ok {
                        _ = self.log(.info, "退出", "所有风扇已恢复系统自动")
                    } else {
                        _ = self.log(.error, "退出", "恢复风扇系统自动失败：\(fanResult.summary)")
                    }
                }
                let fanFailed = fanResult.map { !$0.ok } ?? false
                if finalResult.ok && !fanFailed {
                    _ = self.log(.info, "退出", "系统已恢复为首次采集的基准策略，全局禁睡为关，风扇已恢复自动")
                    self.completeShutdown(success: true, message: nil)
                } else {
                    let messages = [
                        finalResult.ok ? nil : "恢复系统默认失败：\(finalResult.summary)",
                        fanFailed ? "恢复风扇系统自动失败：\(fanResult?.summary ?? "未知错误")" : nil
                    ].compactMap { $0 }
                    let message = messages.joined(separator: "；")
                    _ = self.log(.error, "退出", message)
                    self.completeShutdown(
                        success: false,
                        message: finalResult.ok ? message : self.friendlyFailure(result: finalResult, sleepResult: nil)
                    )
                }
            }
        }
    }

    private func completeShutdown(success: Bool, message: String?) {
        guard !shutdownFinished else { return }
        shutdownFinished = true
        let callback = shutdownCompletion
        shutdownCompletion = nil
        callback?(success, message)
    }

    func cancelShutdown() {
        guard isShuttingDown, !isTerminatingRestore else { return }
        isShuttingDown = false
        shutdownFinished = false
        shutdownCompletion = nil
        applyGeneration += 1
        startTimers()
        _ = log(.info, "启动", "取消退出，重新匹配当前状态")
        applyWithLowBatteryCheck(reason: "取消退出")
    }

    func retryApply() {
        guard !isShuttingDown else { return }
        applyWithLowBatteryCheck(reason: "手动重试")
    }

    // MARK: 日志

    @discardableResult
    private func log(_ level: LogLevel, _ category: String, _ message: String) -> LogEntry {
        PowerLogger.shared.log(level, category: category, message: message)
    }

    // MARK: 配置保存

    private func saveSettings() {
        do {
            try configStore.save(settings)
            if persistenceError != nil { persistenceError = nil }
        } catch {
            persistenceError = "无法保存配置，请检查磁盘空间或文件权限；详情见日志。"
            _ = log(.error, "配置", "保存配置文件失败：\(error.localizedDescription)")
        }
    }
}

// MARK: - 规则编辑与设置

extension AppModel {
    func setDraftPiece(_ piece: DraftPiece) {
        autoMatchNotice = nil
        draft.apply(piece)
        if draft.power == .battery {
            draft.wakeOnNetwork = false
        }
        if draft.isComplete, !draft.policyInitialized {
            draft.applyDefaultPolicy()
        }
        autoMatchExistingRuleIfNeeded()
    }

    func removeDraftPiece(dimension: BlockDimension) {
        draft.remove(dimension)
    }

    func removeDraftPiece(identifier: String) {
        guard let piece = DraftPiece(identifier: identifier) else { return }
        draft.remove(piece.dimension)
    }

    func clearDraft() {
        draft = RuleDraft()
        autoMatchNotice = nil
    }

    func cancelEditing() {
        draft = RuleDraft()
        autoMatchNotice = nil
    }

    func loadRuleForEditing(_ id: UUID) {
        guard let rule = settings.rules.first(where: { $0.id == id }) else { return }
        loadExistingRuleIntoDraft(rule, automatic: false)
    }

    func dismissAutoMatchNotice() {
        autoMatchNotice = nil
    }

    /// 组合拼满时自动匹配已有规则；不弹冲突框，直接载入已有规则继续编辑。
    private func autoMatchExistingRuleIfNeeded() {
        guard draft.isComplete, let combo = draft.combo else { return }
        guard let existing = RuleCatalog.conflictingRule(
            in: settings.rules,
            for: combo,
            excluding: draft.editingRuleID
        ) else { return }
        loadExistingRuleIntoDraft(existing, automatic: true)
    }

    private func loadExistingRuleIntoDraft(_ rule: Rule, automatic: Bool) {
        draft.load(from: rule)
        if draft.power == .battery { draft.wakeOnNetwork = false }
        if automatic {
            let stateSuffix = rule.isEnabled ? "" : "（当前已停用）"
            autoMatchNotice = "组合「\(rule.combo.label)」已有规则「\(rule.displayName)」\(stateSuffix)，已自动匹配并载入。修改后保存即可更新这条规则。"
            _ = log(.info, "规则", "组合 \(rule.combo.label) 已有规则「\(rule.displayName)」\(stateSuffix)，自动匹配并载入")
        } else {
            autoMatchNotice = nil
        }
    }

    func setDraftSleepPolicy(_ policy: SleepPolicy) {
        draft.sleep = normalizedSleepPolicy(policy)
    }

    func setDraftDisplaySleepPolicy(_ policy: DisplaySleepPolicy) {
        draft.displaySleep = normalizedDisplaySleepPolicy(policy)
    }

    func setDraftWakeOnNetwork(_ enabled: Bool) {
        draft.wakeOnNetwork = draft.power == .battery ? false : enabled
    }

    func saveDraft() {
        guard let combo = draft.combo else { return }
        if let existing = RuleCatalog.conflictingRule(in: settings.rules, for: combo, excluding: draft.editingRuleID) {
            // 极端情况下（例如规则列表在拼图期间发生变化）保存前再次自动匹配。
            loadExistingRuleIntoDraft(existing, automatic: true)
            return
        }

        let sleepPolicy = normalizedSleepPolicy(draft.sleep)
        let displayPolicy = normalizedDisplaySleepPolicy(draft.displaySleep)
        let wake = draft.power == .battery ? false : draft.wakeOnNetwork
        let name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)

        var updated = settings
        if let editingID = draft.editingRuleID,
           let index = updated.rules.firstIndex(where: { $0.id == editingID }) {
            var rule = updated.rules[index]
            rule.name = name
            rule.power = combo.power
            rule.lid = combo.lid
            rule.hasExternalDisplay = combo.hasExternalDisplay
            rule.sleep = sleepPolicy
            rule.displaySleep = displayPolicy
            rule.wakeOnNetwork = wake
            rule.updatedAt = Date()
            updated.rules[index] = rule
            _ = log(.info, "规则", "已更新规则「\(rule.displayName)」：\(combo.label)，睡眠：\(sleepPolicy.summary)，关屏：\(displayPolicy.summary)，网络唤醒：\(wake ? "开" : "关")")
        } else {
            let rule = Rule(
                name: name,
                power: combo.power,
                lid: combo.lid,
                hasExternalDisplay: combo.hasExternalDisplay,
                sleep: sleepPolicy,
                displaySleep: displayPolicy,
                wakeOnNetwork: wake,
                isEnabled: true
            )
            updated.rules.append(rule)
            _ = log(.info, "规则", "已新建规则「\(rule.displayName)」：\(combo.label)，睡眠：\(sleepPolicy.summary)，关屏：\(displayPolicy.summary)，网络唤醒：\(wake ? "开" : "关")")
        }

        settings = updated
        saveSettings()
        autoMatchNotice = nil
        draft = RuleDraft()
        applyWithLowBatteryCheck(reason: "规则保存")
    }

    func setRuleEnabled(_ id: UUID, _ enabled: Bool) {
        guard let index = settings.rules.firstIndex(where: { $0.id == id }) else { return }
        var updated = settings
        updated.rules[index].isEnabled = enabled
        updated.rules[index].updatedAt = Date()
        let name = updated.rules[index].displayName
        settings = updated
        saveSettings()
        _ = log(.info, "规则", "\(enabled ? "启用" : "停用")规则「\(name)」")
        applyWithLowBatteryCheck(reason: enabled ? "启用规则" : "停用规则")
    }

    func deleteRule(_ id: UUID) {
        guard let index = settings.rules.firstIndex(where: { $0.id == id }) else { return }
        var updated = settings
        let name = updated.rules[index].displayName
        updated.rules.remove(at: index)
        settings = updated
        saveSettings()
        if draft.editingRuleID == id {
            draft = RuleDraft()
            autoMatchNotice = nil
        }
        _ = log(.info, "规则", "删除规则「\(name)」")
        applyWithLowBatteryCheck(reason: "删除规则")
    }

    func setPaused(_ paused: Bool) {
        guard settings.isPaused != paused, !isShuttingDown else { return }
        var updated = settings
        updated.isPaused = paused
        settings = updated
        saveSettings()

        if paused {
            if hasTemporaryHold {
                stopAllTemporaryHolds(applyAfter: false, reason: "暂停规则")
            }
            lowBatteryForced = false
            lowBatteryWarning = nil
            warnedThisEpisode = false
            _ = log(.info, "规则", "一键暂停：恢复系统默认电源策略")
            applyNow(reason: "暂停规则")
        } else {
            _ = log(.info, "规则", "恢复规则：重新匹配当前状态")
            applyWithLowBatteryCheck(reason: "恢复规则")
        }
        fanRetryAfter = nil
        refreshFanControl(reason: paused ? "暂停规则" : "恢复规则")
    }

    func togglePause() {
        setPaused(!settings.isPaused)
    }

    // MARK: 风扇控制设置

    func setFanControlEnabled(_ enabled: Bool) {
        var updated = settings
        updated.fanControl.enabled = enabled
        settings = updated
        saveSettings()
        if enabled { ensureCustomFanValues() }
        fanRetryAfter = nil
        _ = log(.info, "风扇", "风扇控制\(enabled ? "已启用" : "已关闭")")
        refreshFanControl(reason: "风扇控制开关")
    }

    func setFanTrigger(_ trigger: FanTrigger) {
        var updated = settings
        updated.fanControl.trigger = trigger
        settings = updated
        saveSettings()
        fanRetryAfter = nil
        _ = log(.info, "风扇", "温度触发设为「\(trigger.title)」")
        refreshFanControl(reason: "温度触发设置")
    }

    func setFanSpeed(_ speed: FanSpeedSetting) {
        var updated = settings
        updated.fanControl.speed = speed
        settings = updated
        saveSettings()
        if speed == .custom { ensureCustomFanValues() }
        fanRetryAfter = nil
        _ = log(.info, "风扇", "风扇转速设为「\(speed.title)」")
        refreshFanControl(reason: "风扇转速设置")
    }

    func setFanCurve(_ curve: FanCurve) {
        var updated = settings
        updated.fanControl.curve = curve
        settings = updated
        saveSettings()
        fanRetryAfter = nil
        _ = log(.info, "风扇", "温度曲线已更新")
        refreshFanControl(reason: "风扇曲线")
    }

    /// 每个风扇独立的自定义 RPM；超出该风扇最小/最大转速时自动夹紧。
    func setFanCustomRPM(index: Int, rpm: Int) {
        guard let fan = powerFlow?.fanReadings.first(where: { $0.index == index }) else { return }
        let clamped = clampFanRPM(rpm, for: fan)
        var updated = settings
        updated.fanControl.customRPMs.removeAll { $0.index == index }
        updated.fanControl.customRPMs.append(FanRPMTarget(index: index, rpm: clamped))
        updated.fanControl.customRPMs.sort { $0.index < $1.index }
        settings = updated
        saveSettings()
        fanRetryAfter = nil
        _ = log(.info, "风扇", "风扇 \(index + 1) 自定义转速设为 \(clamped) RPM")
        refreshFanControl(reason: "自定义风扇转速")
    }

    func fanCustomRPM(for index: Int) -> Int? {
        if let saved = settings.fanControl.customRPMs.first(where: { $0.index == index }) {
            return saved.rpm
        }
        guard let fan = powerFlow?.fanReadings.first(where: { $0.index == index }) else { return nil }
        return defaultCustomRPM(for: fan)
    }

    /// 自定义模式首次启用、风扇数量变化或转速范围变化时，为每个风扇补齐/夹紧保存值。
    private func ensureCustomFanValues() {
        guard settings.fanControl.speed == .custom else { return }
        let fans = powerFlow?.fanReadings ?? []
        guard !fans.isEmpty else { return }
        var updated = settings
        var changed = false
        let indices = Set(fans.map(\.index))
        let filtered = updated.fanControl.customRPMs.filter { indices.contains($0.index) }
        if filtered.count != updated.fanControl.customRPMs.count {
            updated.fanControl.customRPMs = filtered
            changed = true
        }
        for fan in fans {
            if let existing = updated.fanControl.customRPMs.first(where: { $0.index == fan.index }) {
                let clamped = clampFanRPM(existing.rpm, for: fan)
                if clamped != existing.rpm {
                    updated.fanControl.customRPMs.removeAll { $0.index == fan.index }
                    updated.fanControl.customRPMs.append(FanRPMTarget(index: fan.index, rpm: clamped))
                    changed = true
                }
            } else if let fallback = defaultCustomRPM(for: fan) {
                updated.fanControl.customRPMs.append(FanRPMTarget(index: fan.index, rpm: fallback))
                changed = true
            }
        }
        if changed {
            updated.fanControl.customRPMs.sort { $0.index < $1.index }
            settings = updated
            saveSettings()
        }
    }

    private func defaultCustomRPM(for fan: FanReading) -> Int? {
        let fallback: Double?
        if let target = fan.targetRPM, target.isFinite {
            fallback = target
        } else if let actual = fan.actualRPM, actual.isFinite {
            fallback = actual
        } else if let minimum = fan.minRPM, let maximum = fan.maxRPM, minimum.isFinite, maximum.isFinite {
            fallback = (minimum + maximum) / 2
        } else {
            fallback = nil
        }
        guard let fallback else { return nil }
        return clampFanRPM(Int(fallback.rounded()), for: fan)
    }

    private func clampFanRPM(_ rpm: Int, for fan: FanReading) -> Int {
        guard let minimum = fan.minRPM, let maximum = fan.maxRPM,
              minimum.isFinite, maximum.isFinite, maximum > minimum else {
            return Swift.max(0, rpm)
        }
        return Swift.min(Swift.max(rpm, Int(minimum.rounded(.up))), Int(maximum.rounded(.down)))
    }

    private func normalizedCustomTargets() -> [FanRPMTarget]? {
        let fans = powerFlow?.fanReadings ?? []
        guard !fans.isEmpty else { return nil }
        var targets: [FanRPMTarget] = []
        for fan in fans {
            guard let rpm = fanCustomRPM(for: fan.index) else { return nil }
            targets.append(FanRPMTarget(index: fan.index, rpm: clampFanRPM(rpm, for: fan)))
        }
        return targets.sorted { $0.index < $1.index }
    }

    // MARK: 设置

    func setLowBatteryProtectionEnabled(_ enabled: Bool) {
        var updated = settings
        updated.lowBatteryProtectionEnabled = enabled
        updated.sanitize()
        settings = updated
        saveSettings()
        _ = log(.info, "低电量", "低电量保护\(enabled ? "已开启" : "已关闭")")
        applyWithLowBatteryCheck(reason: "低电量保护设置")
    }

    func setLowBatteryWarningPercent(_ percent: Int) {
        var updated = settings
        updated.lowBatteryWarningPercent = percent
        updated.sanitize()
        settings = updated
        saveSettings()
        _ = log(.info, "低电量", "预警阈值设为 \(settings.lowBatteryWarningPercent)%，强制阈值 \(settings.lowBatteryCriticalPercent)%")
        applyWithLowBatteryCheck(reason: "低电量阈值设置")
    }

    func setLowBatteryCriticalPercent(_ percent: Int) {
        var updated = settings
        updated.lowBatteryCriticalPercent = percent
        updated.sanitize()
        settings = updated
        saveSettings()
        _ = log(.info, "低电量", "强制阈值设为 \(settings.lowBatteryCriticalPercent)%，预警阈值 \(settings.lowBatteryWarningPercent)%")
        applyWithLowBatteryCheck(reason: "低电量阈值设置")
    }

    func setMenuBarHoverOpen(_ enabled: Bool) {
        var updated = settings
        updated.menuBarHoverOpen = enabled
        settings = updated
        saveSettings()
        _ = log(.info, "设置", "菜单栏悬停打开：\(enabled ? "已开启" : "已关闭")")
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        var updated = settings
        updated.launchAtLogin = enabled
        settings = updated
        saveSettings()
        syncAgents(logMessages: true)
        if enabled {
            _ = log(.info, "后台", "开机自启已开启（下次登录生效）")
        } else {
            _ = log(.info, "后台", "开机自启已关闭")
        }
    }

    func setSimulatedBatteryEnabled(_ enabled: Bool) {
        simulatedBatteryEnabled = enabled
        _ = log(.info, "低电量", "模拟电量\(enabled ? "开启：\(simulatedBatteryPercent)%" : "关闭")")
        applyWithLowBatteryCheck(reason: "模拟电量")
    }

    func setSimulatedBatteryPercent(_ percent: Int) {
        simulatedBatteryPercent = min(100, max(1, percent))
        if simulatedBatteryEnabled {
            applyWithLowBatteryCheck(reason: "模拟电量")
        }
    }

    // MARK: 工具

    private func normalizedSleepPolicy(_ policy: SleepPolicy) -> SleepPolicy {
        guard policy.kind == .afterMinutes else { return policy }
        let minutes = policy.minutes ?? 5
        return allowedSleepMinutes.contains(minutes) ? policy : .after(minutes: 5)
    }

    private func normalizedDisplaySleepPolicy(_ policy: DisplaySleepPolicy) -> DisplaySleepPolicy {
        guard policy.kind == .afterMinutes else { return policy }
        let minutes = policy.minutes ?? 5
        return allowedSleepMinutes.contains(minutes) ? policy : .after(minutes: 5)
    }
}
