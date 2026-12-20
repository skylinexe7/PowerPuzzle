import Foundation

public enum LowBatteryAction: Equatable, Sendable {
    case none
    case warn
    case force
    case ended
}

public enum LowBatteryPolicy {
    /// 纯函数，便于验收时用模拟电量直接覆盖各种阈值组合。
    ///
    /// - `alreadyForced` 为 true 时，电量需要回升到“强制阈值 + 5%”以上才解除，
    ///   避免在阈值附近反复醒睡。
    /// - 低于强制阈值时无论当前规则是否允许睡眠都会触发强制保护，
    ///   只有“当前规则/预置可能阻止睡眠”时才发送较低阈值的预警。
    public static func evaluate(
        percent: Int?,
        onBattery: Bool,
        enabled: Bool,
        warningPercent: Int,
        criticalPercent: Int,
        keepsAwake: Bool,
        paused: Bool,
        alreadyForced: Bool
    ) -> LowBatteryAction {
        guard enabled, onBattery, !paused else {
            return alreadyForced ? .ended : .none
        }
        guard let percent else {
            return .none
        }

        if alreadyForced {
            if percent > criticalPercent + 5 {
                return .ended
            }
            return .none
        }

        if percent <= criticalPercent {
            return .force
        }
        if percent <= warningPercent, keepsAwake {
            return .warn
        }
        return .none
    }
}
