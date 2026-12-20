import Foundation

// MARK: - 合盖预演与策略计划

public struct DeploymentInfo: Equatable, Sendable {
    public var targetRuleID: UUID?
    public var targetRuleName: String?
    public var targetSleep: SleepPolicy?
    public var isNeverSleep: Bool
    public var requiresGlobalSleepDisabled: Bool
    public var isNativeClamshell: Bool
    public var isLowBatteryOverridden: Bool
    public var isPaused: Bool
    /// 合盖不睡眠临时保持正在覆盖规则预演。
    public var isTemporaryLidHold: Bool
    /// 用于界面“现在合盖将：___”的主文案。
    public var summary: String
    public var warning: String?
}

public struct PolicyPlan: Equatable, Sendable {
    public var desiredSettings: PowerSettingsSnapshot
    public var shouldSleepNow: Bool
    public var activeRuleID: UUID?
    public var matchedRuleID: UUID?
    public var deployment: DeploymentInfo
    public var isPaused: Bool
    public var isLowBatteryForced: Bool
    /// 本次计划是否包含临时「合盖不睡眠」的全局禁睡。
    public var manualLidHoldActive: Bool
}

public enum PolicyEngine {
    // MARK: 预演

    public static func deployment(
        for state: PowerState,
        rules: [Rule],
        paused: Bool,
        lowBatteryForced: Bool,
        manualLidHoldActive: Bool = false
    ) -> DeploymentInfo {
        let predicted = state.predictedClamshellState.combo
        let target = paused ? nil : RuleCatalog.enabledRule(in: rules, for: predicted)
        let native = predicted.power == .ac && predicted.hasExternalDisplay
        let holdActive = manualLidHoldActive && !paused && !lowBatteryForced

        if paused {
            return DeploymentInfo(
                targetRuleID: nil,
                targetRuleName: nil,
                targetSleep: nil,
                isNeverSleep: false,
                requiresGlobalSleepDisabled: false,
                isNativeClamshell: native,
                isLowBatteryOverridden: lowBatteryForced,
                isPaused: true,
                isTemporaryLidHold: false,
                summary: "已暂停",
                warning: nil
            )
        }

        if lowBatteryForced {
            return DeploymentInfo(
                targetRuleID: target?.id,
                targetRuleName: target?.displayName,
                targetSleep: target?.sleep,
                isNeverSleep: target?.sleep.kind == .never,
                requiresGlobalSleepDisabled: false,
                isNativeClamshell: native,
                isLowBatteryOverridden: true,
                isPaused: false,
                isTemporaryLidHold: false,
                summary: "低电量保护：立即睡眠",
                warning: "低电量保护已接管策略"
            )
        }

        if holdActive {
            return DeploymentInfo(
                targetRuleID: target?.id,
                targetRuleName: target?.displayName,
                targetSleep: target?.sleep,
                isNeverSleep: false,
                requiresGlobalSleepDisabled: true,
                isNativeClamshell: native,
                isLowBatteryOverridden: false,
                isPaused: false,
                isTemporaryLidHold: true,
                summary: "合盖不睡眠（临时保持）",
                warning: "临时保持生效中；到期或关闭后恢复规则预演"
            )
        }

        guard let target else {
            return DeploymentInfo(
                targetRuleID: nil,
                targetRuleName: nil,
                targetSleep: nil,
                isNeverSleep: false,
                requiresGlobalSleepDisabled: false,
                isNativeClamshell: native,
                isLowBatteryOverridden: false,
                isPaused: false,
                isTemporaryLidHold: false,
                summary: "系统默认",
                warning: nil
            )
        }

        let neverSleep = target.sleep.kind == .never
        let requiresGlobal = neverSleep && !native

        let summary: String
        switch target.sleep.kind {
        case .never:
            summary = native ? "永不睡眠（原生合盖）" : "永不睡眠（靠全局禁用睡眠）"
        case .onLidClose:
            summary = "立即睡眠"
        case .afterMinutes:
            summary = "闲置 \(target.sleep.minutes ?? 5) 分钟后睡眠"
        }

        return DeploymentInfo(
            targetRuleID: target.id,
            targetRuleName: target.displayName,
            targetSleep: target.sleep,
            isNeverSleep: neverSleep,
            requiresGlobalSleepDisabled: requiresGlobal,
            isNativeClamshell: native,
            isLowBatteryOverridden: false,
            isPaused: false,
            isTemporaryLidHold: false,
            summary: summary,
            warning: requiresGlobal ? "靠全局禁用睡眠实现，装包前请暂停" : nil
        )
    }

    // MARK: 完整计划

    public static func makePlan(
        state: PowerState,
        rules: [Rule],
        settings: AppSettings,
        lowBatteryForced: Bool,
        manualLidHoldActive: Bool = false
    ) -> PolicyPlan {
        let baseline = settings.baselineSettings
        let paused = settings.isPaused
        let matched = paused ? nil : RuleCatalog.enabledRule(in: rules, for: state.combo)
        let effectiveHold = manualLidHoldActive && !paused && !lowBatteryForced
        let deployment = deployment(
            for: state,
            rules: rules,
            paused: paused,
            lowBatteryForced: lowBatteryForced,
            manualLidHoldActive: manualLidHoldActive
        )

        if paused {
            return PolicyPlan(
                desiredSettings: baseline,
                shouldSleepNow: false,
                activeRuleID: nil,
                matchedRuleID: nil,
                deployment: deployment,
                isPaused: true,
                isLowBatteryForced: false,
                manualLidHoldActive: false
            )
        }

        if lowBatteryForced {
            var desired = baseline
            var activeSource = desired.settings(for: state.power)
            activeSource.sleep = 1
            activeSource.displaySleep = 1
            activeSource.womp = 0
            desired.set(activeSource, for: state.power)
            desired.sleepDisabled = false

            return PolicyPlan(
                desiredSettings: desired,
                shouldSleepNow: false,
                activeRuleID: nil,
                matchedRuleID: matched?.id,
                deployment: deployment,
                isPaused: false,
                isLowBatteryForced: true,
                manualLidHoldActive: false
            )
        }

        var desired = baseline
        if let matched {
            var activeSource = desired.settings(for: state.power)

            switch matched.sleep.kind {
            case .never:
                activeSource.sleep = 0
            case .afterMinutes:
                activeSource.sleep = matched.sleep.minutes ?? 5
            case .onLidClose:
                // 合盖瞬间的“立即睡眠”依靠 disablesleep=0 与系统合盖处理；
                // 若原生 clamshell 条件让系统保持醒着，计划执行后会补 pmset sleepnow。
                activeSource.sleep = baseline.settings(for: state.power).sleep
            }

            switch matched.displaySleep.kind {
            case .never:
                activeSource.displaySleep = 0
            case .afterMinutes:
                activeSource.displaySleep = matched.displaySleep.minutes ?? 5
            }

            activeSource.womp = (state.power == .ac && matched.wakeOnNetwork) ? 1 : 0
            desired.set(activeSource, for: state.power)
        }

        desired.sleepDisabled = deployment.requiresGlobalSleepDisabled
        let shouldSleepNow = !effectiveHold && state.lid == .closed && matched?.sleep.kind == .onLidClose

        return PolicyPlan(
            desiredSettings: desired,
            shouldSleepNow: shouldSleepNow,
            activeRuleID: matched?.id,
            matchedRuleID: matched?.id,
            deployment: deployment,
            isPaused: false,
            isLowBatteryForced: false,
            manualLidHoldActive: effectiveHold
        )
    }

    // MARK: 低电量判断辅助

    /// 当前或预置策略是否可能阻止电池供电下的睡眠。
    public static func keepsAwake(
        state: PowerState,
        rules: [Rule],
        settings: AppSettings,
        lowBatteryForced: Bool,
        manualScreenHoldActive: Bool = false,
        manualLidHoldActive: Bool = false
    ) -> Bool {
        guard !settings.isPaused, !lowBatteryForced else { return false }
        if manualScreenHoldActive || manualLidHoldActive { return true }
        let deployment = deployment(
            for: state,
            rules: rules,
            paused: false,
            lowBatteryForced: false
        )
        let current = RuleCatalog.enabledRule(in: rules, for: state.combo)
        return current?.keepsAwakeByPolicy == true || deployment.requiresGlobalSleepDisabled
    }
}
