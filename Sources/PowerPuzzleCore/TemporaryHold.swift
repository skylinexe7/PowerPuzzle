import Foundation

/// 临时保持的时长选项。nil 表示不限时，需手动关闭。
public enum HoldDuration: String, Codable, CaseIterable, Identifiable, Sendable {
    case minutes30
    case hour1
    case hour2
    case hour4
    case custom
    case unlimited

    /// 自定义时长的允许范围（分钟）。
    public static let customMinutesRange = 1...1440

    public static func clampedCustomMinutes(_ minutes: Int) -> Int {
        Swift.min(customMinutesRange.upperBound, Swift.max(customMinutesRange.lowerBound, minutes))
    }

    public var id: String { rawValue }

    public var seconds: TimeInterval? {
        switch self {
        case .minutes30: return 30 * 60
        case .hour1: return 60 * 60
        case .hour2: return 2 * 60 * 60
        case .hour4: return 4 * 60 * 60
        case .custom, .unlimited: return nil
        }
    }

    public var title: String {
        switch self {
        case .minutes30: return "30 分钟"
        case .hour1: return "1 小时"
        case .hour2: return "2 小时"
        case .hour4: return "4 小时"
        case .custom: return "自定义"
        case .unlimited: return "不限"
        }
    }

    public var compactTitle: String {
        switch self {
        case .minutes30: return "30m"
        case .hour1: return "1h"
        case .hour2: return "2h"
        case .hour4: return "4h"
        case .custom: return "自定义"
        case .unlimited: return "∞"
        }
    }

    /// 自定义时长的展示文案；非自定义时退回固定标题。
    public func title(customMinutes: Int?) -> String {
        if self == .custom, let customMinutes {
            return "自定义（\(customMinutes) 分钟）"
        }
        return title
    }

    public func compactTitle(customMinutes: Int?) -> String {
        if self == .custom, let customMinutes {
            return "\(customMinutes)m"
        }
        return compactTitle
    }
}

/// 一次临时保持的运行状态。只在内存中存在，不跨应用重启恢复。
public struct TemporaryHoldState: Equatable, Sendable {
    public var startedAt: Date
    public var duration: HoldDuration
    public var customMinutes: Int?

    public init(startedAt: Date = Date(), duration: HoldDuration, customMinutes: Int? = nil) {
        self.startedAt = startedAt
        self.duration = duration
        self.customMinutes = customMinutes
    }

    /// 自定义时长按分钟计算；固定时长走 HoldDuration.seconds。
    public var durationSeconds: TimeInterval? {
        if duration == .custom {
            guard let customMinutes else { return nil }
            return TimeInterval(HoldDuration.clampedCustomMinutes(customMinutes)) * 60
        }
        return duration.seconds
    }

    public var durationTitle: String {
        duration.title(customMinutes: customMinutes)
    }

    public var endsAt: Date? {
        durationSeconds.map { startedAt.addingTimeInterval($0) }
    }

    public var isUnlimited: Bool {
        durationSeconds == nil
    }

    public func remaining(at date: Date = Date()) -> TimeInterval? {
        guard let seconds = durationSeconds else { return nil }
        let elapsed = date.timeIntervalSince(startedAt)
        return max(0, seconds - elapsed)
    }

    public func isExpired(at date: Date = Date()) -> Bool {
        guard let seconds = durationSeconds else { return false }
        return date.timeIntervalSince(startedAt) >= seconds
    }

    /// 剩余比例，1 表示刚开始，0 表示已到期。不限时返回 nil。
    public func remainingProgress(at date: Date = Date()) -> Double? {
        guard let seconds = durationSeconds, seconds > 0 else { return nil }
        let elapsed = date.timeIntervalSince(startedAt)
        return min(1, max(0, 1 - elapsed / seconds))
    }
}

public enum HoldTimeFormatter {
    /// 例如「30 分钟」「1 小时 29 分钟」「45 秒」。
    public static func remainingText(_ remaining: TimeInterval, compact: Bool = false) -> String {
        let total = max(0, Int(ceil(remaining)))
        if total < 60 {
            return compact ? "\(total)s" : "\(total) 秒"
        }
        if total < 3600 {
            let minutes = (total + 59) / 60
            return compact ? "\(minutes)m" : "\(minutes) 分钟"
        }
        let hours = total / 3600
        let minutes = (total % 3600 + 59) / 60
        if compact {
            return minutes > 0 ? "\(hours)h\(minutes)m" : "\(hours)h"
        }
        return minutes > 0 ? "\(hours) 小时 \(minutes) 分钟" : "\(hours) 小时"
    }
}
