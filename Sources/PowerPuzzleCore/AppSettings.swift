import Foundation

// MARK: - 电源配置

public struct SourceSettings: Codable, Equatable, Hashable, Sendable {
    public var sleep: Int
    public var displaySleep: Int
    public var womp: Int

    public init(sleep: Int, displaySleep: Int, womp: Int) {
        self.sleep = sleep
        self.displaySleep = displaySleep
        self.womp = womp
    }

    public static let fallback = SourceSettings(sleep: 1, displaySleep: 5, womp: 0)
}

public struct PowerSettingsSnapshot: Codable, Equatable, Hashable, Sendable {
    public var ac: SourceSettings
    public var battery: SourceSettings
    public var sleepDisabled: Bool

    public init(ac: SourceSettings, battery: SourceSettings, sleepDisabled: Bool) {
        self.ac = ac
        self.battery = battery
        self.sleepDisabled = sleepDisabled
    }

    public func settings(for power: PowerSource) -> SourceSettings {
        power == .ac ? ac : battery
    }

    public mutating func set(_ settings: SourceSettings, for power: PowerSource) {
        if power == .ac {
            ac = settings
        } else {
            battery = settings
        }
    }

    public static func all(_ settings: SourceSettings) -> PowerSettingsSnapshot {
        PowerSettingsSnapshot(ac: settings, battery: settings, sleepDisabled: false)
    }
}

public struct BaselineSnapshot: Codable, Equatable, Sendable {
    public var ac: SourceSettings
    public var battery: SourceSettings
    public var capturedAt: Date
    /// 采集时系统里是否残留全局禁睡，仅用于排查，不用于退出时恢复。
    public var sleepDisabledAtCapture: Bool
    public var source: String

    public init(
        ac: SourceSettings,
        battery: SourceSettings,
        capturedAt: Date = Date(),
        sleepDisabledAtCapture: Bool = false,
        source: String = "系统当前设置"
    ) {
        self.ac = ac
        self.battery = battery
        self.capturedAt = capturedAt
        self.sleepDisabledAtCapture = sleepDisabledAtCapture
        self.source = source
    }

    /// 退出、暂停、未覆盖组合使用的“系统基准”。全局禁睡一律还原为 0。
    public var restorable: PowerSettingsSnapshot {
        PowerSettingsSnapshot(ac: ac, battery: battery, sleepDisabled: false)
    }
}

// MARK: - 应用设置

public struct AppSettings: Codable, Equatable, Sendable {
    public var schemaVersion: Int
    public var rules: [Rule]
    public var isPaused: Bool
    public var lowBatteryProtectionEnabled: Bool
    public var lowBatteryWarningPercent: Int
    public var lowBatteryCriticalPercent: Int
    public var launchAtLogin: Bool
    public var menuBarHoverOpen: Bool
    public var screenHoldCustomMinutes: Int
    public var lidHoldCustomMinutes: Int
    public var baseline: BaselineSnapshot?
    public var lastPermissionInstallAt: Date?
    public var fanControl: FanControlSettings

    public static let currentSchemaVersion = 1

    public init(
        schemaVersion: Int = AppSettings.currentSchemaVersion,
        rules: [Rule] = RuleCatalog.defaultRules(),
        isPaused: Bool = false,
        lowBatteryProtectionEnabled: Bool = true,
        lowBatteryWarningPercent: Int = 20,
        lowBatteryCriticalPercent: Int = 10,
        launchAtLogin: Bool = true,
        menuBarHoverOpen: Bool = false,
        screenHoldCustomMinutes: Int = 30,
        lidHoldCustomMinutes: Int = 30,
        baseline: BaselineSnapshot? = nil,
        lastPermissionInstallAt: Date? = nil,
        fanControl: FanControlSettings = FanControlSettings()
    ) {
        self.schemaVersion = schemaVersion
        self.rules = rules
        self.isPaused = isPaused
        self.lowBatteryProtectionEnabled = lowBatteryProtectionEnabled
        self.lowBatteryWarningPercent = lowBatteryWarningPercent
        self.lowBatteryCriticalPercent = lowBatteryCriticalPercent
        self.launchAtLogin = launchAtLogin
        self.menuBarHoverOpen = menuBarHoverOpen
        self.screenHoldCustomMinutes = HoldDuration.clampedCustomMinutes(screenHoldCustomMinutes)
        self.lidHoldCustomMinutes = HoldDuration.clampedCustomMinutes(lidHoldCustomMinutes)
        self.baseline = baseline
        self.lastPermissionInstallAt = lastPermissionInstallAt
        self.fanControl = fanControl
        sanitize()
    }

    enum CodingKeys: String, CodingKey {
        case schemaVersion
        case rules
        case isPaused
        case lowBatteryProtectionEnabled
        case lowBatteryWarningPercent
        case lowBatteryCriticalPercent
        case launchAtLogin
        case menuBarHoverOpen
        case screenHoldCustomMinutes
        case lidHoldCustomMinutes
        case baseline
        case lastPermissionInstallAt
        case fanControl
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? AppSettings.currentSchemaVersion
        rules = try container.decodeIfPresent([Rule].self, forKey: .rules) ?? RuleCatalog.defaultRules()
        isPaused = try container.decodeIfPresent(Bool.self, forKey: .isPaused) ?? false
        lowBatteryProtectionEnabled = try container.decodeIfPresent(Bool.self, forKey: .lowBatteryProtectionEnabled) ?? true
        lowBatteryWarningPercent = try container.decodeIfPresent(Int.self, forKey: .lowBatteryWarningPercent) ?? 20
        lowBatteryCriticalPercent = try container.decodeIfPresent(Int.self, forKey: .lowBatteryCriticalPercent) ?? 10
        launchAtLogin = try container.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? true
        menuBarHoverOpen = try container.decodeIfPresent(Bool.self, forKey: .menuBarHoverOpen) ?? false
        screenHoldCustomMinutes = try container.decodeIfPresent(Int.self, forKey: .screenHoldCustomMinutes) ?? 30
        lidHoldCustomMinutes = try container.decodeIfPresent(Int.self, forKey: .lidHoldCustomMinutes) ?? 30
        baseline = try container.decodeIfPresent(BaselineSnapshot.self, forKey: .baseline)
        lastPermissionInstallAt = try container.decodeIfPresent(Date.self, forKey: .lastPermissionInstallAt)
        fanControl = try container.decodeIfPresent(FanControlSettings.self, forKey: .fanControl) ?? FanControlSettings()
        sanitize()
    }

    public mutating func sanitize() {
        lowBatteryWarningPercent = min(95, max(10, lowBatteryWarningPercent))
        screenHoldCustomMinutes = HoldDuration.clampedCustomMinutes(screenHoldCustomMinutes)
        lidHoldCustomMinutes = HoldDuration.clampedCustomMinutes(lidHoldCustomMinutes)
        lowBatteryCriticalPercent = min(90, max(1, lowBatteryCriticalPercent))
        if lowBatteryCriticalPercent > lowBatteryWarningPercent - 5 {
            lowBatteryCriticalPercent = max(1, lowBatteryWarningPercent - 5)
        }
        for index in rules.indices {
            if rules[index].power == .battery {
                rules[index].wakeOnNetwork = false
            }
            if rules[index].sleep.kind == .afterMinutes,
               !allowedSleepMinutes.contains(rules[index].sleep.minutes ?? 5) {
                rules[index].sleep = .after(minutes: 5)
            }
            if rules[index].displaySleep.kind == .afterMinutes,
               !allowedSleepMinutes.contains(rules[index].displaySleep.minutes ?? 5) {
                rules[index].displaySleep = .after(minutes: 5)
            }
        }
    }

    public var baselineSettings: PowerSettingsSnapshot {
        baseline?.restorable ?? .all(.fallback)
    }
}
