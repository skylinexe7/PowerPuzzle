import Foundation

// MARK: - 基础维度

public enum PowerSource: String, Codable, CaseIterable, Identifiable, Sendable {
    case ac
    case battery

    public var id: String { rawValue }
    public var label: String { self == .ac ? "插电" : "电池" }
    public var iconName: String { self == .ac ? "bolt.fill" : "battery.75" }
}

public enum LidState: String, Codable, CaseIterable, Identifiable, Sendable {
    case open
    case closed

    public var id: String { rawValue }
    public var label: String { self == .open ? "开盖" : "合盖" }
}

public struct RuleCombo: Codable, Equatable, Hashable, Sendable {
    public var power: PowerSource
    public var lid: LidState
    public var hasExternalDisplay: Bool

    public init(power: PowerSource, lid: LidState, hasExternalDisplay: Bool) {
        self.power = power
        self.lid = lid
        self.hasExternalDisplay = hasExternalDisplay
    }

    public var externalLabel: String { hasExternalDisplay ? "有外接屏" : "无外接屏" }

    public var label: String {
        "\(power.label) · \(lid.label) · \(externalLabel)"
    }

    public var compactLabel: String {
        "\(power.label)·\(lid.label)·\(hasExternalDisplay ? "有屏" : "无屏")"
    }

    /// 系统原生 clamshell 组合：插电、合盖、有外接显示器。
    public var isNativeClamshell: Bool {
        power == .ac && lid == .closed && hasExternalDisplay
    }
}

public struct PowerState: Codable, Equatable, Hashable, Sendable {
    public var power: PowerSource
    public var lid: LidState
    public var hasExternalDisplay: Bool

    public init(power: PowerSource, lid: LidState, hasExternalDisplay: Bool) {
        self.power = power
        self.lid = lid
        self.hasExternalDisplay = hasExternalDisplay
    }

    public var combo: RuleCombo {
        RuleCombo(power: power, lid: lid, hasExternalDisplay: hasExternalDisplay)
    }

    public var label: String {
        "\(power.label) · \(lid.label) · \(hasExternalDisplay ? "有外接屏" : "无外接屏")"
    }

    public var compactLabel: String {
        "\(power.label)·\(lid.label)·\(hasExternalDisplay ? "有屏" : "无屏")"
    }

    /// 当前供电 × 合盖 × 当前外接屏 的“如果现在合盖”预演组合。
    public var predictedClamshellState: PowerState {
        PowerState(power: power, lid: .closed, hasExternalDisplay: hasExternalDisplay)
    }
}

// MARK: - 策略

public let allowedSleepMinutes: [Int] = [1, 3, 5, 10, 15, 30, 60]

public struct SleepPolicy: Codable, Equatable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case never
        case afterMinutes
        case onLidClose
    }

    public var kind: Kind
    public var minutes: Int?

    public init(kind: Kind, minutes: Int? = nil) {
        self.kind = kind
        self.minutes = minutes
    }

    public static let never = SleepPolicy(kind: .never)
    public static let onLidClose = SleepPolicy(kind: .onLidClose)
    public static func after(minutes: Int) -> SleepPolicy {
        SleepPolicy(kind: .afterMinutes, minutes: minutes)
    }

    public var summary: String {
        switch kind {
        case .never:
            return "永不睡眠"
        case .onLidClose:
            return "合盖立即睡眠"
        case .afterMinutes:
            return "闲置 \(minutes ?? 5) 分钟后睡眠"
        }
    }
}

public struct DisplaySleepPolicy: Codable, Equatable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case never
        case afterMinutes
    }

    public var kind: Kind
    public var minutes: Int?

    public init(kind: Kind, minutes: Int? = nil) {
        self.kind = kind
        self.minutes = minutes
    }

    public static let never = DisplaySleepPolicy(kind: .never)
    public static func after(minutes: Int) -> DisplaySleepPolicy {
        DisplaySleepPolicy(kind: .afterMinutes, minutes: minutes)
    }

    public var summary: String {
        switch kind {
        case .never:
            return "屏幕永不关闭"
        case .afterMinutes:
            return "闲置 \(minutes ?? 5) 分钟后关屏"
        }
    }
}

// MARK: - 规则

public struct Rule: Identifiable, Codable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var power: PowerSource
    public var lid: LidState
    public var hasExternalDisplay: Bool
    public var sleep: SleepPolicy
    public var displaySleep: DisplaySleepPolicy
    public var wakeOnNetwork: Bool
    public var isEnabled: Bool
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        name: String = "",
        power: PowerSource,
        lid: LidState,
        hasExternalDisplay: Bool,
        sleep: SleepPolicy,
        displaySleep: DisplaySleepPolicy,
        wakeOnNetwork: Bool = false,
        isEnabled: Bool = true,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.power = power
        self.lid = lid
        self.hasExternalDisplay = hasExternalDisplay
        self.sleep = sleep
        self.displaySleep = displaySleep
        self.wakeOnNetwork = wakeOnNetwork
        self.isEnabled = isEnabled
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public var combo: RuleCombo {
        RuleCombo(power: power, lid: lid, hasExternalDisplay: hasExternalDisplay)
    }

    public var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? combo.label : trimmed
    }

    public var wakeOnNetworkSummary: String {
        if power == .battery {
            return "网络唤醒不可用"
        }
        return wakeOnNetwork ? "网络唤醒开" : "网络唤醒关"
    }

    /// 给列表卡片用的紧凑摘要。
    public var policySummary: String {
        var parts = [sleep.summary, displaySleep.summary, wakeOnNetworkSummary]
        if power == .battery, wakeOnNetwork {
            parts[2] = "网络唤醒关"
        }
        return parts.joined(separator: " · ")
    }

    /// 对电源/合盖行为“会不会阻止睡眠”的判断。
    public var keepsAwakeByPolicy: Bool {
        sleep.kind == .never
    }
}

// MARK: - 块与草稿

public enum BlockDimension: String, CaseIterable, Identifiable, Sendable {
    case power
    case lid
    case externalDisplay

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .power: return "供电"
        case .lid: return "盖子"
        case .externalDisplay: return "外置显示器"
        }
    }
}

/// 可以拖入规则槽的积木。identifier 用于 SwiftUI 拖拽与投放数据。
public enum DraftPiece: Equatable, Hashable, Sendable {
    case power(PowerSource)
    case lid(LidState)
    case externalDisplay(Bool)

    public var dimension: BlockDimension {
        switch self {
        case .power: return .power
        case .lid: return .lid
        case .externalDisplay: return .externalDisplay
        }
    }

    public var identifier: String {
        switch self {
        case .power(let value): return "piece:power:\(value.rawValue)"
        case .lid(let value): return "piece:lid:\(value.rawValue)"
        case .externalDisplay(let value): return "piece:display:\(value ? "yes" : "no")"
        }
    }

    public init?(identifier: String) {
        let parts = identifier.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 3, parts[0] == "piece" else { return nil }
        switch (parts[1], parts[2]) {
        case ("power", let raw):
            guard let value = PowerSource(rawValue: raw) else { return nil }
            self = .power(value)
        case ("lid", let raw):
            guard let value = LidState(rawValue: raw) else { return nil }
            self = .lid(value)
        case ("display", "yes"):
            self = .externalDisplay(true)
        case ("display", "no"):
            self = .externalDisplay(false)
        default:
            return nil
        }
    }

    public var label: String {
        switch self {
        case .power(let value): return value.label
        case .lid(let value): return value.label
        case .externalDisplay(let value): return value ? "有外接屏" : "无外接屏"
        }
    }

    public var iconName: String {
        switch self {
        case .power(let value): return value.iconName
        case .lid: return "laptopcomputer"
        case .externalDisplay: return "display"
        }
    }
}

public struct RuleDraft: Equatable, Sendable {
    public var power: PowerSource?
    public var lid: LidState?
    public var hasExternalDisplay: Bool?
    public var name: String
    public var sleep: SleepPolicy
    public var displaySleep: DisplaySleepPolicy
    public var wakeOnNetwork: Bool
    public var editingRuleID: UUID?
    public var policyInitialized: Bool

    public init() {
        self.power = nil
        self.lid = nil
        self.hasExternalDisplay = nil
        self.name = ""
        self.sleep = .after(minutes: 5)
        self.displaySleep = .after(minutes: 5)
        self.wakeOnNetwork = false
        self.editingRuleID = nil
        self.policyInitialized = false
    }

    public var isComplete: Bool {
        power != nil && lid != nil && hasExternalDisplay != nil
    }

    public var combo: RuleCombo? {
        guard let power, let lid, let hasExternalDisplay else { return nil }
        return RuleCombo(power: power, lid: lid, hasExternalDisplay: hasExternalDisplay)
    }

    public var isEmpty: Bool {
        power == nil && lid == nil && hasExternalDisplay == nil
    }

    public var externalDisplay: Bool? { hasExternalDisplay }

    public var titleFallback: String {
        combo?.label ?? "新规则"
    }

    public mutating func apply(_ piece: DraftPiece) {
        switch piece {
        case .power(let value):
            power = value
        case .lid(let value):
            lid = value
        case .externalDisplay(let value):
            hasExternalDisplay = value
        }
    }

    public mutating func remove(_ dimension: BlockDimension) {
        switch dimension {
        case .power:
            power = nil
        case .lid:
            lid = nil
        case .externalDisplay:
            hasExternalDisplay = nil
        }
    }

    public mutating func applyDefaultPolicy() {
        guard let lid else { return }
        sleep = lid == .closed ? .onLidClose : .after(minutes: 5)
        displaySleep = .after(minutes: 5)
        wakeOnNetwork = false
        name = ""
        policyInitialized = true
    }

    public mutating func load(from rule: Rule) {
        power = rule.power
        lid = rule.lid
        hasExternalDisplay = rule.hasExternalDisplay
        name = rule.name
        sleep = rule.sleep
        displaySleep = rule.displaySleep
        wakeOnNetwork = rule.wakeOnNetwork
        editingRuleID = rule.id
        policyInitialized = true
    }
}

// MARK: - 规则查找与预置

public enum RuleCatalog {
    public static func enabledRule(in rules: [Rule], for combo: RuleCombo) -> Rule? {
        rules.first { $0.isEnabled && $0.power == combo.power && $0.lid == combo.lid && $0.hasExternalDisplay == combo.hasExternalDisplay }
    }

    public static func anyRule(in rules: [Rule], for combo: RuleCombo) -> Rule? {
        rules.first { $0.power == combo.power && $0.lid == combo.lid && $0.hasExternalDisplay == combo.hasExternalDisplay }
    }

    public static func conflictingRule(
        in rules: [Rule],
        for combo: RuleCombo,
        excluding ruleID: UUID? = nil
    ) -> Rule? {
        rules.first {
            $0.id != ruleID &&
            $0.power == combo.power &&
            $0.lid == combo.lid &&
            $0.hasExternalDisplay == combo.hasExternalDisplay
        }
    }

    public static func coveredCount(in rules: [Rule]) -> Int {
        Set(rules.compactMap { $0.isEnabled ? $0.combo : nil }).count
    }

    public static func defaultRules(now: Date = Date()) -> [Rule] {
        [
            Rule(
                name: "合盖主机",
                power: .ac,
                lid: .closed,
                hasExternalDisplay: true,
                sleep: .never,
                displaySleep: .never,
                wakeOnNetwork: true,
                isEnabled: true,
                createdAt: now,
                updatedAt: now
            ),
            Rule(
                name: "装包防发热",
                power: .battery,
                lid: .closed,
                hasExternalDisplay: false,
                sleep: .onLidClose,
                displaySleep: .after(minutes: 1),
                wakeOnNetwork: false,
                isEnabled: true,
                createdAt: now,
                updatedAt: now
            ),
            Rule(
                name: "插电合盖睡眠",
                power: .ac,
                lid: .closed,
                hasExternalDisplay: false,
                sleep: .onLidClose,
                displaySleep: .after(minutes: 1),
                wakeOnNetwork: false,
                isEnabled: true,
                createdAt: now,
                updatedAt: now
            ),
            Rule(
                name: "电池合盖睡眠",
                power: .battery,
                lid: .closed,
                hasExternalDisplay: true,
                sleep: .onLidClose,
                displaySleep: .after(minutes: 1),
                wakeOnNetwork: false,
                isEnabled: true,
                createdAt: now,
                updatedAt: now
            )
        ]
    }
}
