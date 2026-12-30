import Foundation
import PowerPuzzleCore

if CommandLine.arguments.contains("--power-probe") {
    let reader = PowerTelemetryReader()
    let sample = reader.read()
    let snapshot = PowerFlowCalculator.evaluate(sample)
    print("battery=\(snapshot.batteryPercentDisplay) mode=\(snapshot.mode.title) adapter=\(snapshot.adapterDisplay) batteryW=\(snapshot.batteryDisplay) system=\(snapshot.systemDisplay) source=\(snapshot.sourceLabel)")
    print("chip=\(PowerFlowFormat.watts(snapshot.chipTotalWatts)) cpu=\(PowerFlowFormat.watts(snapshot.cpuWatts)) gpu=\(PowerFlowFormat.watts(snapshot.gpuWatts)) discrete=\(PowerFlowFormat.watts(snapshot.discreteGPUWatts)) residual=\(snapshot.residualDisplay) temp=\(snapshot.temperatureCelsius.map { String(format: "%.1f", $0) } ?? "—")")
    print("display=\(PowerFlowFormat.watts(snapshot.displayWatts)) usb=\(PowerFlowFormat.watts(snapshot.usbWatts)) wifi=\(PowerFlowFormat.watts(snapshot.wifiWatts))")
    print("estimates display=\(PowerFlowFormat.watts(snapshot.displayEstimatedWatts)) usb=\(PowerFlowFormat.watts(snapshot.usbEstimatedWatts))")
    exit(0)
}

if CommandLine.arguments.contains("--smc-probe") {
    let keys = ["PBwo", "PDBR", "PBLR", "PBLE", "PBLB", "PBLV", "IBLC", "VBLC", "ILDC", "IZBL", "IDBR", "PUSB", "wiPm", "PSTR", "PDTR", "PCPT", "PCPC", "PCPG", "PC3C"]
    let values = SMCKeyProbe.read(keys)
    for key in keys {
        print("\(key)=\(values[key].map { String(format: "%.4f", $0) } ?? "—")")
    }
    exit(0)
}

if CommandLine.arguments.contains("--fan-probe") {
    let snapshot = FanTelemetryReader().read()
    print("source=\(snapshot.source) temp=\(snapshot.temperatureCelsius.map { String(format: "%.1f", $0) } ?? "—") sensors=\(snapshot.sensorReadings)")
    for fan in snapshot.fans {
        print("fan\(fan.index + 1) actual=\(fan.actualDisplay) range=\(fan.rangeDisplay) target=\(fan.targetRPM.map { String(format: "%.0f", $0) } ?? "—") mode=\(fan.mode?.rawValue ?? "—")")
    }
    exit(0)
}

var passed = 0
var failed = 0
var currentGroup = ""

func group(_ name: String) {
    currentGroup = name
    print("\n== \(name) ==")
}

func check(_ condition: @autoclosure () -> Bool, _ name: String) {
    if condition() {
        passed += 1
        print("  [通过] \(name)")
    } else {
        failed += 1
        print("  [失败] \(name)")
    }
}

func checkEqual<T: Equatable>(_ actual: T, _ expected: T, _ name: String) {
    if actual == expected {
        passed += 1
        print("  [通过] \(name)")
    } else {
        failed += 1
        print("  [失败] \(name)：实际 \(actual)，期望 \(expected)")
    }
}

func checkThrows(_ name: String, _ body: () throws -> Void) {
    do {
        try body()
        failed += 1
        print("  [失败] \(name)：没有抛出错误")
    } catch {
        passed += 1
        print("  [通过] \(name)")
    }
}

let baseline = BaselineSnapshot(
    ac: SourceSettings(sleep: 1, displaySleep: 5, womp: 0),
    battery: SourceSettings(sleep: 1, displaySleep: 2, womp: 0),
    capturedAt: Date(timeIntervalSince1970: 1_700_000_000),
    sleepDisabledAtCapture: true
)

func baseSettings(rules: [Rule] = RuleCatalog.defaultRules()) -> AppSettings {
    AppSettings(rules: rules, baseline: baseline)
}

func state(_ power: PowerSource, _ lid: LidState, _ display: Bool) -> PowerState {
    PowerState(power: power, lid: lid, hasExternalDisplay: display)
}

func modifiedRules(_ transform: (inout Rule) -> Void) -> [Rule] {
    var rules = RuleCatalog.defaultRules()
    for index in rules.indices {
        transform(&rules[index])
    }
    return rules
}

// MARK: 预置规则

group("预置规则与覆盖")
let defaults = RuleCatalog.defaultRules()
checkEqual(defaults.count, 4, "默认带入 4 条规则")
checkEqual(RuleCatalog.coveredCount(in: defaults), 4, "默认覆盖 4 个合盖组合")
checkEqual(Set(defaults.map(\.combo)).count, 4, "默认规则组合互不重复")
check(RuleCatalog.enabledRule(in: defaults, for: RuleCombo(power: .ac, lid: .closed, hasExternalDisplay: true))?.sleep.kind == .never, "插电+合盖+有屏 默认永不睡眠")
check(RuleCatalog.enabledRule(in: defaults, for: RuleCombo(power: .battery, lid: .closed, hasExternalDisplay: false))?.sleep.kind == .onLidClose, "电池+合盖+无屏 默认合盖睡眠")
check(RuleCatalog.enabledRule(in: defaults, for: RuleCombo(power: .ac, lid: .open, hasExternalDisplay: true)) == nil, "开盖组合默认不预置")
let hostRule = RuleCatalog.enabledRule(in: defaults, for: RuleCombo(power: .ac, lid: .closed, hasExternalDisplay: true))!
checkEqual(hostRule.displayName, "合盖主机", "预置规则有日常名称")
check(RuleCatalog.conflictingRule(in: defaults, for: hostRule.combo, excluding: hostRule.id) == nil, "排除自身后不冲突")
check(RuleCatalog.conflictingRule(in: defaults, for: hostRule.combo)?.id == hostRule.id, "同组合重复创建可检测冲突")

// MARK: 8 种组合策略计划

group("8 种组合策略计划")
let allCombos: [RuleCombo] = PowerSource.allCases.flatMap { power in
    LidState.allCases.flatMap { lid in
        [true, false].map { RuleCombo(power: power, lid: lid, hasExternalDisplay: $0) }
    }
}
checkEqual(allCombos.count, 8, "共 8 种组合")
for combo in allCombos {
    let plan = PolicyEngine.makePlan(
        state: state(combo.power, combo.lid, combo.hasExternalDisplay),
        rules: defaults,
        settings: baseSettings(),
        lowBatteryForced: false
    )
    let inactive = combo.power == .ac ? plan.desiredSettings.battery : plan.desiredSettings.ac
    let expectedInactive = combo.power == .ac ? baseline.battery : baseline.ac
    checkEqual(inactive, expectedInactive, "\(combo.compactLabel)：非当前供电还原基准")
    checkEqual(plan.desiredSettings.sleepDisabled, false, "\(combo.compactLabel)：默认不全局禁睡")
}

let acClosedHost = state(.ac, .closed, true)
let hostPlan = PolicyEngine.makePlan(state: acClosedHost, rules: defaults, settings: baseSettings(), lowBatteryForced: false)
check(hostPlan.activeRuleID == hostRule.id, "合盖主机规则命中")
checkEqual(hostPlan.desiredSettings.ac.sleep, 0, "合盖主机：插电睡眠定时器设为 0")
checkEqual(hostPlan.desiredSettings.ac.displaySleep, 0, "合盖主机：屏幕永不关闭")
checkEqual(hostPlan.desiredSettings.ac.womp, 1, "合盖主机：允许网络唤醒")
checkEqual(hostPlan.desiredSettings.sleepDisabled, false, "合盖主机：不开启全局禁睡")
checkEqual(hostPlan.shouldSleepNow, false, "合盖主机：不主动立即睡眠")
checkEqual(hostPlan.deployment.summary, "永不睡眠（原生合盖）", "合盖主机：预演为原生永不睡眠")
checkEqual(hostPlan.deployment.requiresGlobalSleepDisabled, false, "合盖主机：不需要全局禁睡")
check(hostPlan.deployment.isNativeClamshell, "合盖主机：识别为原生 clamshell")

let acClosedNoDisplay = PolicyEngine.makePlan(state: state(.ac, .closed, false), rules: defaults, settings: baseSettings(), lowBatteryForced: false)
checkEqual(acClosedNoDisplay.desiredSettings.ac.sleep, baseline.ac.sleep, "插电+合盖+无屏：合盖立即睡眠不设置闲置定时器")
checkEqual(acClosedNoDisplay.desiredSettings.ac.displaySleep, 1, "插电+合盖+无屏：关屏 1 分钟")
checkEqual(acClosedNoDisplay.desiredSettings.ac.womp, 0, "插电+合盖+无屏：网络唤醒关闭")
checkEqual(acClosedNoDisplay.shouldSleepNow, true, "插电+合盖+无屏：计划立即睡眠")
checkEqual(acClosedNoDisplay.desiredSettings.sleepDisabled, false, "插电+合盖+无屏：不开启全局禁睡")

let batteryPack = PolicyEngine.makePlan(state: state(.battery, .closed, false), rules: defaults, settings: baseSettings(), lowBatteryForced: false)
checkEqual(batteryPack.activeRuleID, RuleCatalog.enabledRule(in: defaults, for: RuleCombo(power: .battery, lid: .closed, hasExternalDisplay: false))?.id, "装包组合命中预置规则")
checkEqual(batteryPack.desiredSettings.battery.sleep, baseline.battery.sleep, "装包组合：合盖立即睡眠使用基准闲置值")
checkEqual(batteryPack.desiredSettings.battery.displaySleep, 1, "装包组合：关屏 1 分钟")
checkEqual(batteryPack.desiredSettings.battery.womp, 0, "装包组合：电池网络唤醒固定关闭")
checkEqual(batteryPack.desiredSettings.sleepDisabled, false, "装包组合：不开启全局禁睡")
checkEqual(batteryPack.shouldSleepNow, true, "装包组合：计划立即睡眠")

let acOpenHost = PolicyEngine.makePlan(state: state(.ac, .open, true), rules: defaults, settings: baseSettings(), lowBatteryForced: false)
checkEqual(acOpenHost.activeRuleID, nil, "开盖组合没有生效规则")
checkEqual(acOpenHost.deployment.summary, "永不睡眠（原生合盖）", "开盖时合盖预演为永不睡眠")
checkEqual(acOpenHost.deployment.requiresGlobalSleepDisabled, false, "原生合盖预演不开启全局禁睡")
checkEqual(acOpenHost.desiredSettings.ac, baseline.ac, "开盖未覆盖组合：使用基准")
checkEqual(acOpenHost.desiredSettings.sleepDisabled, false, "开盖原生预演：全局禁睡为关")

// MARK: 合盖预置与全局禁睡

group("合盖预置与非原生永不睡眠")
let neverRules = defaults.map { rule -> Rule in
    var copy = rule
    if copy.combo == RuleCombo(power: .battery, lid: .closed, hasExternalDisplay: false) {
        copy.sleep = .never
        copy.name = "装包也永不睡"
    }
    return copy
}
let neverBatteryRule = RuleCatalog.enabledRule(in: neverRules, for: RuleCombo(power: .battery, lid: .closed, hasExternalDisplay: false))!

let batteryOpenNoDisplay = PolicyEngine.makePlan(state: state(.battery, .open, false), rules: neverRules, settings: baseSettings(rules: neverRules), lowBatteryForced: false)
checkEqual(batteryOpenNoDisplay.deployment.summary, "永不睡眠（靠全局禁用睡眠）", "电池+无屏：开盖时预演需要全局禁睡")
checkEqual(batteryOpenNoDisplay.deployment.requiresGlobalSleepDisabled, true, "电池+无屏：预置 disablesleep=1")
check(batteryOpenNoDisplay.deployment.warning?.contains("装包前请暂停") == true, "电池+无屏：界面警示装包前暂停")
checkEqual(batteryOpenNoDisplay.desiredSettings.sleepDisabled, true, "电池+无屏：开盖即预置全局禁睡")
checkEqual(batteryOpenNoDisplay.desiredSettings.battery, baseline.battery, "电池+无屏：当前无规则时仍按基准设置当前供电")
checkEqual(batteryOpenNoDisplay.activeRuleID, nil, "电池+无屏：开盖状态没有生效规则")

let batteryClosedNever = PolicyEngine.makePlan(state: state(.battery, .closed, false), rules: neverRules, settings: baseSettings(rules: neverRules), lowBatteryForced: false)
checkEqual(batteryClosedNever.activeRuleID, neverBatteryRule.id, "电池+合盖+无屏：自定义永不睡眠规则生效")
checkEqual(batteryClosedNever.desiredSettings.battery.sleep, 0, "电池+合盖+无屏：睡眠定时器设为 0")
checkEqual(batteryClosedNever.desiredSettings.sleepDisabled, true, "电池+合盖+无屏：靠全局禁睡保持唤醒")
checkEqual(batteryClosedNever.shouldSleepNow, false, "电池+合盖+无屏：不立即睡眠")
checkEqual(batteryClosedNever.desiredSettings.ac, baseline.ac, "电池+合盖+无屏：插电侧还原基准")

let acOpenWithRuleRules: [Rule] = {
    var rules = defaults
    rules.append(Rule(
        name: "插电开盖办公",
        power: .ac,
        lid: .open,
        hasExternalDisplay: true,
        sleep: .after(minutes: 15),
        displaySleep: .never,
        wakeOnNetwork: true
    ))
    return rules
}()
let acOpenWithRule = PolicyEngine.makePlan(state: state(.ac, .open, true), rules: acOpenWithRuleRules, settings: baseSettings(rules: acOpenWithRuleRules), lowBatteryForced: false)
checkEqual(acOpenWithRule.desiredSettings.ac.sleep, 15, "开盖规则生效时使用自己的闲置时间")
checkEqual(acOpenWithRule.desiredSettings.ac.displaySleep, 0, "开盖规则生效时使用自己的关屏策略")
checkEqual(acOpenWithRule.desiredSettings.sleepDisabled, false, "原生合盖预演不污染全局禁睡")
checkEqual(acOpenWithRule.desiredSettings.battery, baseline.battery, "开盖规则生效时电池侧还原基准")
check(acOpenWithRule.activeRuleID != nil, "开盖规则可以独立生效")

let acOpenNoDisplayNeverRules: [Rule] = {
    var rules = defaults
    if let index = rules.firstIndex(where: { $0.combo == RuleCombo(power: .ac, lid: .closed, hasExternalDisplay: false) }) {
        rules[index].sleep = .never
    }
    rules.append(Rule(
        name: "插电开盖",
        power: .ac,
        lid: .open,
        hasExternalDisplay: false,
        sleep: .after(minutes: 10),
        displaySleep: .after(minutes: 5),
        wakeOnNetwork: false
    ))
    return rules
}()
let acOpenNoDisplayNever = PolicyEngine.makePlan(state: state(.ac, .open, false), rules: acOpenNoDisplayNeverRules, settings: baseSettings(rules: acOpenNoDisplayNeverRules), lowBatteryForced: false)
checkEqual(acOpenNoDisplayNever.desiredSettings.ac.sleep, 10, "当前开盖规则生效")
checkEqual(acOpenNoDisplayNever.desiredSettings.sleepDisabled, true, "合盖目标是非原生永不睡眠时预置全局禁睡")
check(acOpenNoDisplayNever.deployment.requiresGlobalSleepDisabled, "预演提示全局禁睡")

let disabledRules: [Rule] = defaults.map { rule in
    var copy = rule
    if copy.id == hostRule.id { copy.isEnabled = false }
    return copy
}
let disabledPlan = PolicyEngine.makePlan(state: acClosedHost, rules: disabledRules, settings: baseSettings(rules: disabledRules), lowBatteryForced: false)
checkEqual(disabledPlan.activeRuleID, nil, "停用规则不命中")
checkEqual(disabledPlan.desiredSettings.ac, baseline.ac, "停用规则后当前供电使用基准")
checkEqual(disabledPlan.deployment.summary, "系统默认", "停用后预演为系统默认")
checkEqual(disabledPlan.desiredSettings.sleepDisabled, false, "停用后不保留全局禁睡")

// MARK: 暂停与低电量

group("暂停与低电量计划")
var pausedSettings = baseSettings()
pausedSettings.isPaused = true
let pausedPlan = PolicyEngine.makePlan(state: acClosedHost, rules: defaults, settings: pausedSettings, lowBatteryForced: false)
checkEqual(pausedPlan.desiredSettings, baseline.restorable, "暂停：恢复系统基准")
checkEqual(pausedPlan.desiredSettings.sleepDisabled, false, "暂停：关闭全局禁睡")
checkEqual(pausedPlan.activeRuleID, nil, "暂停：没有生效规则")
checkEqual(pausedPlan.deployment.summary, "已暂停", "暂停：预演显示已暂停")

let forcedPlan = PolicyEngine.makePlan(state: state(.battery, .closed, false), rules: neverRules, settings: baseSettings(rules: neverRules), lowBatteryForced: true)
checkEqual(forcedPlan.desiredSettings.battery.sleep, 1, "低电量强制：电池睡眠 1 分钟")
checkEqual(forcedPlan.desiredSettings.battery.displaySleep, 1, "低电量强制：电池关屏 1 分钟")
checkEqual(forcedPlan.desiredSettings.sleepDisabled, false, "低电量强制：关闭全局禁睡")
checkEqual(forcedPlan.activeRuleID, nil, "低电量强制：规则不再生效")
check(forcedPlan.isLowBatteryForced, "低电量强制标记")
checkEqual(forcedPlan.deployment.summary, "低电量保护：立即睡眠", "低电量强制预演")

checkEqual(
    LowBatteryPolicy.evaluate(percent: 15, onBattery: true, enabled: true, warningPercent: 20, criticalPercent: 10, keepsAwake: true, paused: false, alreadyForced: false),
    .warn,
    "低电量：阻止睡眠时低于预警阈值发送提醒"
)
checkEqual(
    LowBatteryPolicy.evaluate(percent: 15, onBattery: true, enabled: true, warningPercent: 20, criticalPercent: 10, keepsAwake: false, paused: false, alreadyForced: false),
    .none,
    "低电量：不阻止睡眠时不预警"
)
checkEqual(
    LowBatteryPolicy.evaluate(percent: 9, onBattery: true, enabled: true, warningPercent: 20, criticalPercent: 10, keepsAwake: false, paused: false, alreadyForced: false),
    .force,
    "低电量：低于强制阈值即使不阻止睡眠也强制"
)
checkEqual(
    LowBatteryPolicy.evaluate(percent: 12, onBattery: true, enabled: true, warningPercent: 20, criticalPercent: 10, keepsAwake: true, paused: false, alreadyForced: true),
    .none,
    "低电量：已强制时阈值内不重复触发"
)
checkEqual(
    LowBatteryPolicy.evaluate(percent: 16, onBattery: true, enabled: true, warningPercent: 20, criticalPercent: 10, keepsAwake: true, paused: false, alreadyForced: true),
    .ended,
    "低电量：回升超过强制阈值 5% 后解除"
)
checkEqual(
    LowBatteryPolicy.evaluate(percent: 15, onBattery: false, enabled: true, warningPercent: 20, criticalPercent: 10, keepsAwake: true, paused: false, alreadyForced: true),
    .ended,
    "低电量：接上电源解除"
)
checkEqual(
    LowBatteryPolicy.evaluate(percent: 15, onBattery: true, enabled: false, warningPercent: 20, criticalPercent: 10, keepsAwake: true, paused: false, alreadyForced: false),
    .none,
    "低电量：关闭保护后不触发"
)
checkEqual(
    LowBatteryPolicy.evaluate(percent: nil, onBattery: true, enabled: true, warningPercent: 20, criticalPercent: 10, keepsAwake: true, paused: false, alreadyForced: true),
    .none,
    "低电量：读不到电量时不误解除"
)

check(PolicyEngine.keepsAwake(state: state(.battery, .closed, false), rules: neverRules, settings: baseSettings(rules: neverRules), lowBatteryForced: false), "低电量辅助：非原生永不睡眠规则阻止睡眠")
check(PolicyEngine.keepsAwake(state: state(.battery, .open, false), rules: neverRules, settings: baseSettings(rules: neverRules), lowBatteryForced: false), "低电量辅助：预置全局禁睡也算阻止睡眠")
check(!PolicyEngine.keepsAwake(state: state(.ac, .open, true), rules: defaults, settings: baseSettings(), lowBatteryForced: false), "低电量辅助：原生永不睡眠预演不开启全局禁睡")

// MARK: 草稿与冲突

group("草稿与拖拽标识")
checkEqual(DraftPiece(identifier: "piece:power:ac"), .power(.ac), "拖拽标识：插电")
checkEqual(DraftPiece(identifier: "piece:lid:closed"), .lid(.closed), "拖拽标识：合盖")
checkEqual(DraftPiece(identifier: "piece:display:yes"), .externalDisplay(true), "拖拽标识：有外接屏")
check(DraftPiece(identifier: "piece:display:maybe") == nil, "拖拽标识：非法值被拒绝")
var draft = RuleDraft()
check(!draft.isComplete, "新草稿为空且不完整")
draft.apply(.power(.battery))
draft.apply(.lid(.closed))
draft.apply(.externalDisplay(false))
check(draft.isComplete, "三块积木拼满后完整")
checkEqual(draft.combo, RuleCombo(power: .battery, lid: .closed, hasExternalDisplay: false), "草稿组合正确")
draft.applyDefaultPolicy()
checkEqual(draft.sleep.kind, .onLidClose, "合盖草稿默认合盖立即睡眠")
checkEqual(draft.displaySleep.kind, .afterMinutes, "草稿默认关屏闲置")
draft.remove(.externalDisplay)
check(!draft.isComplete, "移除积木后不再完整")
checkEqual(draft.combo, nil, "不完整草稿没有组合")

// MARK: 助手协议与安全校验

group("特权助手协议与参数范围")
let desired = PowerSettingsSnapshot(
    ac: SourceSettings(sleep: 0, displaySleep: 0, womp: 1),
    battery: SourceSettings(sleep: 5, displaySleep: 10, womp: 0),
    sleepDisabled: true
)
let applyRequest = HelperRequest(op: .apply, settings: desired)
let applyData = try JSONEncoder().encode(applyRequest)
let decoded = try HelperProtocol.decodeRequest(applyData)
checkEqual(decoded, applyRequest, "合法 apply 请求可编解码")
let invocations = try HelperProtocol.invocations(for: decoded)
checkEqual(invocations.count, 3, "apply 生成 3 条 pmset 调用")
checkEqual(invocations[0].arguments, ["-c", "sleep", "0", "displaysleep", "0", "womp", "1"], "插电命令参数精确")
checkEqual(invocations[1].arguments, ["-b", "sleep", "5", "displaysleep", "10", "womp", "0"], "电池命令参数精确")
checkEqual(invocations[2].arguments, ["-a", "disablesleep", "1"], "全局禁睡命令参数精确")

let pingData = try JSONEncoder().encode(HelperRequest(op: .ping))
checkEqual(try HelperProtocol.decodeRequest(pingData).op, .ping, "ping 请求可解码")
let clearData = try JSONEncoder().encode(HelperRequest(op: .clearSleepDisabled))
let clearInvocations = try HelperProtocol.invocations(for: try HelperProtocol.decodeRequest(clearData))
checkEqual(clearInvocations.map(\.arguments), [["-a", "disablesleep", "0"]], "清除全局禁睡命令精确")

let fanData = try JSONEncoder().encode(HelperRequest(op: .setFan, fanCommand: .percent(.p50)))
let decodedFan = try HelperProtocol.decodeRequest(fanData)
checkEqual(decodedFan.op, .setFan, "setFan 请求可解码")
checkEqual(decodedFan.fanCommand, .percent(.p50), "setFan 携带百分比档位")
let fanInvocations = try HelperProtocol.invocations(for: decodedFan)
checkEqual(fanInvocations.count, 0, "setFan 不生成 pmset 调用")
checkEqual(HelperProtocol.version, "3", "助手协议版本已升级")
let customFanTargets = [FanRPMTarget(index: 0, rpm: 3000), FanRPMTarget(index: 1, rpm: 4200)]
let customFanCommand = FanCommand.custom(customFanTargets)
let customFanData = try JSONEncoder().encode(HelperRequest(op: .setFan, fanCommand: customFanCommand))
let decodedCustomFan = try HelperProtocol.decodeRequest(customFanData)
checkEqual(decodedCustomFan.fanCommand, customFanCommand, "setFan 可携带每风扇独立 RPM")
let automaticFanData = try JSONEncoder().encode(HelperRequest(op: .setFan, fanCommand: .automatic))
checkEqual(try HelperProtocol.decodeRequest(automaticFanData).fanCommand, .automatic, "setFan 可恢复系统自动")
checkThrows("拒绝 setFan 缺少指令") {
    _ = try HelperProtocol.decodeRequest(Data(#"{"op":"setFan"}"#.utf8))
}
checkThrows("拒绝旧协议 fan 字段") {
    _ = try HelperProtocol.decodeRequest(Data(#"{"op":"setFan","fan":"p33"}"#.utf8))
}
checkThrows("拒绝 setFan 非法百分比") {
    _ = try HelperProtocol.decodeRequest(Data(#"{"op":"setFan","fanCommand":{"mode":"percent","speed":"p33"}}"#.utf8))
}
checkThrows("拒绝 setFan 百分比携带自动档") {
    _ = try HelperProtocol.decodeRequest(Data(#"{"op":"setFan","fanCommand":{"mode":"percent","speed":"automatic"}}"#.utf8))
}
checkThrows("拒绝 setFan 自定义缺少目标") {
    _ = try HelperProtocol.decodeRequest(Data(#"{"op":"setFan","fanCommand":{"mode":"custom","targets":[]}}"#.utf8))
}
checkThrows("拒绝 setFan 自定义重复风扇") {
    _ = try HelperProtocol.decodeRequest(Data(#"{"op":"setFan","fanCommand":{"mode":"custom","targets":[{"index":0,"rpm":3000},{"index":0,"rpm":3500}]}}"#.utf8))
}
checkThrows("拒绝 setFan 自定义未知字段") {
    _ = try HelperProtocol.decodeRequest(Data(#"{"op":"setFan","fanCommand":{"mode":"custom","targets":[{"index":0,"rpm":3000,"extra":1}]}}"#.utf8))
}
checkThrows("拒绝 setFan 自定义超范围") {
    _ = try HelperProtocol.decodeRequest(Data(#"{"op":"setFan","fanCommand":{"mode":"custom","targets":[{"index":0,"rpm":30000}]}}"#.utf8))
}
checkThrows("拒绝 setFan 携带设置") {
    _ = try HelperProtocol.decodeRequest(try JSONEncoder().encode(HelperRequest(op: .setFan, settings: desired, fanCommand: .percent(.p50))))
}

func applyJSON(acSleep: Int = 0, acDisplay: Int = 0, acWomp: Int = 0,
               batterySleep: Int = 0, batteryDisplay: Int = 0, batteryWomp: Int = 0,
               disabled: Bool = false, extraTop: String = "") -> Data {
    let extra = extraTop.isEmpty ? "" : ",\(extraTop)"
    let json = """
    {"op":"apply","settings":{"ac":{"sleep":\(acSleep),"displaySleep":\(acDisplay),"womp":\(acWomp)},"battery":{"sleep":\(batterySleep),"displaySleep":\(batteryDisplay),"womp":\(batteryWomp)},"sleepDisabled":\(disabled ? "true" : "false")}\(extra)}
    """
    return Data(json.utf8)
}
checkThrows("拒绝睡眠分钟数越界") {
    _ = try HelperProtocol.decodeRequest(applyJSON(acSleep: HelperProtocol.maximumMinutes + 1))
}
checkThrows("拒绝负数睡眠分钟数") {
    _ = try HelperProtocol.decodeRequest(applyJSON(batterySleep: -1))
}
checkThrows("拒绝网络唤醒超出 0/1") {
    _ = try HelperProtocol.decodeRequest(applyJSON(acWomp: 2))
}
checkThrows("拒绝未知顶层字段") {
    _ = try HelperProtocol.decodeRequest(applyJSON(extraTop: "\"shell\":\"rm -rf /\""))
}
checkThrows("拒绝未知设置字段") {
    let json = #"{"op":"apply","settings":{"ac":{"sleep":0,"displaySleep":0,"womp":0,"extra":1},"battery":{"sleep":0,"displaySleep":0,"womp":0},"sleepDisabled":false}}"#
    _ = try HelperProtocol.decodeRequest(Data(json.utf8))
}
checkThrows("拒绝把布尔值当作分钟数") {
    let json = #"{"op":"apply","settings":{"ac":{"sleep":true,"displaySleep":0,"womp":0},"battery":{"sleep":0,"displaySleep":0,"womp":0},"sleepDisabled":false}}"#
    _ = try HelperProtocol.decodeRequest(Data(json.utf8))
}
checkThrows("拒绝把数字当作全局禁睡布尔值") {
    let json = #"{"op":"apply","settings":{"ac":{"sleep":0,"displaySleep":0,"womp":0},"battery":{"sleep":0,"displaySleep":0,"womp":0},"sleepDisabled":1}}"#
    _ = try HelperProtocol.decodeRequest(Data(json.utf8))
}
checkThrows("拒绝 ping 携带设置") {
    _ = try HelperProtocol.decodeRequest(try JSONEncoder().encode(HelperRequest(op: .ping, settings: desired)))
}
checkThrows("拒绝未知操作") {
    _ = try HelperProtocol.decodeRequest(Data(#"{"op":"runShell"}"#.utf8))
}
checkThrows("拒绝非对象 JSON") {
    _ = try HelperProtocol.decodeRequest(Data("[1,2,3]".utf8))
}

// MARK: 解析、配置与日志

group("pmset 解析、配置与日志")
let sampleCustom = """
Battery Power:
 sleep                1
 displaysleep         2
 womp                 0
AC Power:
 sleep                1
 displaysleep         5
 womp                 1
"""
let parsed = PowerSettingsParser.parseCustom(sampleCustom)
checkEqual(parsed?.ac, SourceSettings(sleep: 1, displaySleep: 5, womp: 1), "解析插电配置")
checkEqual(parsed?.battery, SourceSettings(sleep: 1, displaySleep: 2, womp: 0), "解析电池配置")
check(PowerSettingsParser.parseSleepDisabled(" SleepDisabled\t\t1\n") == true, "解析全局禁睡为开")
check(PowerSettingsParser.parseSleepDisabled(" sleep 1\n") == false, "缺少全局禁睡字段按关处理")

let tempRoot = FileManager.default.temporaryDirectory.appendingPathComponent("powerpuzzle-selftest-\(UUID().uuidString)", isDirectory: true)
try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: tempRoot) }

var stored = baseSettings()
stored.rules.append(Rule(
    name: "测试规则",
    power: .battery,
    lid: .open,
    hasExternalDisplay: true,
    sleep: .after(minutes: 15),
    displaySleep: .never,
    wakeOnNetwork: false,
    createdAt: Date(timeIntervalSince1970: 1_700_000_100),
    updatedAt: Date(timeIntervalSince1970: 1_700_000_100)
))
stored.lowBatteryWarningPercent = 25
stored.lowBatteryCriticalPercent = 12
stored.isPaused = true
let configURL = tempRoot.appendingPathComponent("config.json")
let store = ConfigStore(fileURL: configURL)
try store.save(stored)
let loaded = try store.load()
checkEqual(loaded?.rules.count, 5, "配置保存后规则数量不丢")
checkEqual(loaded?.isPaused, true, "配置保存暂停状态")
checkEqual(loaded?.lowBatteryWarningPercent, 25, "配置保存预警阈值")
checkEqual(loaded?.lowBatteryCriticalPercent, 12, "配置保存强制阈值")
checkEqual(loaded?.baseline?.ac, baseline.ac, "配置保存系统基准")
checkEqual(loaded?.baseline?.battery, baseline.battery, "配置保存电池基准")
checkEqual(loaded?.rules.last?.name, "测试规则", "配置保存规则名称")
let permissions = try FileManager.default.attributesOfItem(atPath: configURL.path)[.posixPermissions] as? Int
checkEqual(permissions, 0o600, "配置文件权限为 600")

var sanitized = AppSettings(rules: [
    Rule(name: "坏值", power: .battery, lid: .closed, hasExternalDisplay: false, sleep: .after(minutes: 7), displaySleep: .after(minutes: 9), wakeOnNetwork: true)
])
var thresholdSanitized = AppSettings(lowBatteryWarningPercent: 5, lowBatteryCriticalPercent: 99)
check(thresholdSanitized.lowBatteryWarningPercent == 10 && thresholdSanitized.lowBatteryCriticalPercent <= thresholdSanitized.lowBatteryWarningPercent - 5, "低电量阈值保持至少 5 个百分点间隔")
checkEqual(sanitized.rules[0].sleep, .after(minutes: 5), "非法睡眠分钟数回退为 5")
checkEqual(sanitized.rules[0].displaySleep, .after(minutes: 5), "非法关屏分钟数回退为 5")
checkEqual(sanitized.rules[0].wakeOnNetwork, false, "电池规则强制关闭网络唤醒")

let logDir = tempRoot.appendingPathComponent("Logs", isDirectory: true)
let logger = PowerLogger(directory: logDir)
let logged = logger.log(.warn, category: "测试", message: "第一行\n第二行")
check(logged.raw.contains("[WARN] [测试]"), "日志格式包含级别与类别")
let recent = logger.recentEntries(limit: 50, days: 7)
check(recent.contains(where: { $0.message == "第一行 ⏎ 第二行" }), "日志可读回且换行被压平")

let oldLog = logDir.appendingPathComponent("powerpuzzle-2020-01-01.log")
try Data("2020-01-01 00:00:00.000 [INFO] [旧] old\n".utf8).write(to: oldLog)
logger.pruneOldLogs(now: Date())
check(!FileManager.default.fileExists(atPath: oldLog.path), "超过 7 天的日志被清理")

// MARK: 临时保持与功率流

group("临时保持时长与进度")
checkEqual(HoldDuration.allCases.count, 6, "提供 6 个保持时长选项")
checkEqual(HoldDuration.minutes30.seconds, 1800, "30 分钟换算")
checkEqual(HoldDuration.hour4.seconds, 14400, "4 小时换算")
check(HoldDuration.unlimited.seconds == nil, "不限时没有截止时间")
checkEqual(HoldDuration.minutes30.title, "30 分钟", "时长标题")
checkEqual(HoldDuration.unlimited.compactTitle, "∞", "不限时紧凑标题")
let holdStart = Date(timeIntervalSince1970: 1_700_000_000)
let hold = TemporaryHoldState(startedAt: holdStart, duration: .minutes30)
checkEqual(hold.remaining(at: holdStart), 1800, "刚开始剩余完整时长")
checkEqual(hold.remainingProgress(at: holdStart), 1, "刚开始进度为 1")
checkEqual(hold.remaining(at: holdStart.addingTimeInterval(900)), 900, "过半剩余一半")
checkEqual(hold.remainingProgress(at: holdStart.addingTimeInterval(900)), 0.5, "过半进度为 0.5")
check(hold.isExpired(at: holdStart.addingTimeInterval(1800)), "到期判定")
checkEqual(hold.remaining(at: holdStart.addingTimeInterval(2000)), 0, "过期剩余不为负")
checkEqual(HoldTimeFormatter.remainingText(1800), "30 分钟", "剩余 30 分钟文案")
checkEqual(HoldTimeFormatter.remainingText(1800, compact: true), "30m", "紧凑剩余文案")
checkEqual(HoldTimeFormatter.remainingText(5400), "1 小时 30 分钟", "小时分钟文案")
checkEqual(HoldTimeFormatter.remainingText(45), "45 秒", "秒级剩余文案")
check(TemporaryHoldState(startedAt: holdStart, duration: .unlimited).isExpired(at: holdStart.addingTimeInterval(999999)) == false, "不限时不会自动到期")
checkEqual(HoldDuration.clampedCustomMinutes(0), 1, "自定义时长下限 1 分钟")
checkEqual(HoldDuration.clampedCustomMinutes(1441), 1440, "自定义时长上限 1440 分钟")
checkEqual(HoldDuration.custom.title(customMinutes: 45), "自定义（45 分钟）", "自定义时长标题")
checkEqual(HoldDuration.custom.compactTitle(customMinutes: 45), "45m", "自定义时长紧凑标题")
let customHold = TemporaryHoldState(startedAt: holdStart, duration: .custom, customMinutes: 45)
checkEqual(customHold.endsAt, holdStart.addingTimeInterval(45 * 60), "自定义时长截止时间")
checkEqual(customHold.remaining(at: holdStart.addingTimeInterval(1800)), 900, "自定义时长过半剩余 15 分钟")
check(abs((customHold.remainingProgress(at: holdStart.addingTimeInterval(1800)) ?? 0) - 1.0 / 3.0) < 0.0001, "自定义时长剩余进度")
checkEqual(customHold.durationTitle, "自定义（45 分钟）", "自定义保持状态标题")
check(!customHold.isExpired(at: holdStart.addingTimeInterval(45 * 60 - 1)), "自定义时长未到期")
check(customHold.isExpired(at: holdStart.addingTimeInterval(45 * 60)), "自定义时长到期判定")

group("菜单栏设置")
let hoverSettingsData = Data(#"{"menuBarHoverOpen":true}"#.utf8)
let hoverSettings = try JSONDecoder().decode(AppSettings.self, from: hoverSettingsData)
checkEqual(hoverSettings.menuBarHoverOpen, true, "菜单栏悬停开关可持久化解码")
let legacyHoverSettings = try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8))
checkEqual(legacyHoverSettings.menuBarHoverOpen, false, "旧配置缺少悬停开关时默认关闭")
let clampedCustomSettings = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"screenHoldCustomMinutes":2000,"lidHoldCustomMinutes":0}"#.utf8))
checkEqual(clampedCustomSettings.screenHoldCustomMinutes, 1440, "保持屏幕自定义分钟持久化后夹紧上限")
checkEqual(clampedCustomSettings.lidHoldCustomMinutes, 1, "合盖不睡眠自定义分钟持久化后夹紧下限")
checkEqual(legacyHoverSettings.screenHoldCustomMinutes, 30, "旧配置缺少自定义分钟时默认 30")

group("临时保持策略覆盖")
let heldClosedPlan = PolicyEngine.makePlan(
    state: state(.battery, .closed, false),
    rules: defaults,
    settings: baseSettings(),
    lowBatteryForced: false,
    manualLidHoldActive: true
)
checkEqual(heldClosedPlan.manualLidHoldActive, true, "计划包含合盖不睡眠临时保持")
checkEqual(heldClosedPlan.desiredSettings.sleepDisabled, true, "临时合盖不睡眠请求全局禁睡")
checkEqual(heldClosedPlan.shouldSleepNow, false, "临时合盖不睡眠覆盖合盖立即睡眠规则")
checkEqual(heldClosedPlan.deployment.summary, "合盖不睡眠（临时保持）", "合盖预演显示临时保持")
checkEqual(heldClosedPlan.deployment.isTemporaryLidHold, true, "预演标记临时保持")
var pausedHoldSettings = baseSettings()
pausedHoldSettings.isPaused = true
let pausedHoldPlan = PolicyEngine.makePlan(
    state: state(.battery, .closed, false),
    rules: defaults,
    settings: pausedHoldSettings,
    lowBatteryForced: false,
    manualLidHoldActive: true
)
checkEqual(pausedHoldPlan.manualLidHoldActive, false, "暂停时忽略临时合盖保持")
checkEqual(pausedHoldPlan.desiredSettings.sleepDisabled, false, "暂停时不全局禁睡")
let forcedHoldPlan = PolicyEngine.makePlan(
    state: state(.battery, .closed, false),
    rules: defaults,
    settings: baseSettings(),
    lowBatteryForced: true,
    manualLidHoldActive: true
)
checkEqual(forcedHoldPlan.manualLidHoldActive, false, "低电量强制时忽略临时合盖保持")
checkEqual(forcedHoldPlan.desiredSettings.sleepDisabled, false, "低电量强制时关闭全局禁睡")
check(PolicyEngine.keepsAwake(state: state(.ac, .open, false), rules: [], settings: baseSettings(rules: []), lowBatteryForced: false, manualScreenHoldActive: true), "保持屏幕让低电量判断认为会保持清醒")
check(PolicyEngine.keepsAwake(state: state(.ac, .open, false), rules: [], settings: baseSettings(rules: []), lowBatteryForced: false, manualLidHoldActive: true), "合盖不睡眠让低电量判断认为会保持清醒")
check(PolicyEngine.keepsAwake(state: state(.ac, .open, false), rules: [], settings: baseSettings(rules: []), lowBatteryForced: false, manualScreenHoldActive: true, manualLidHoldActive: true), "两种临时保持同时存在")
check(!PolicyEngine.keepsAwake(state: state(.ac, .open, false), rules: [], settings: pausedHoldSettings, lowBatteryForced: false, manualLidHoldActive: true), "暂停时临时保持不参与低电量判断")

group("功率流计算")
var chargingRaw = PowerFlowRawSample()
chargingRaw.hasBattery = true
chargingRaw.externalConnected = true
chargingRaw.isCharging = true
chargingRaw.batteryPercent = 42.4
chargingRaw.adapterWatts = 60
chargingRaw.batteryWatts = 10
chargingRaw.systemWatts = nil
let chargingFlow = PowerFlowCalculator.evaluate(chargingRaw)
checkEqual(chargingFlow.mode, .charging, "充电模式")
checkEqual(chargingFlow.batteryPercent, 42, "电量四舍五入")
checkEqual(chargingFlow.adapterWatts, 60, "适配器输入")
checkEqual(chargingFlow.batteryWatts, 10, "电池充电功率")
checkEqual(chargingFlow.systemWatts, 50, "整机功率由输入减充电功率推算")
checkEqual(chargingFlow.systemEstimated, true, "整机功率标记为推算")

var dischargingRaw = PowerFlowRawSample()
dischargingRaw.hasBattery = true
dischargingRaw.externalConnected = false
dischargingRaw.batteryWatts = -12
dischargingRaw.batteryPercent = 63
let dischargingFlow = PowerFlowCalculator.evaluate(dischargingRaw)
checkEqual(dischargingFlow.mode, .discharging, "电池供电模式")
checkEqual(dischargingFlow.adapterWatts, 0, "电池供电时适配器输入为 0")
checkEqual(dischargingFlow.systemWatts, 12, "电池供电时整机功率为放电功率")
checkEqual(dischargingFlow.isCharging, false, "电池供电不算充电")

var hybridRaw = PowerFlowRawSample()
hybridRaw.hasBattery = true
hybridRaw.externalConnected = true
hybridRaw.adapterWatts = 80
hybridRaw.batteryWatts = -20
hybridRaw.systemWatts = 100
let hybridFlow = PowerFlowCalculator.evaluate(hybridRaw)
checkEqual(hybridFlow.mode, .hybrid, "电源加电池供电模式")

var fullRaw = PowerFlowRawSample()
fullRaw.hasBattery = true
fullRaw.externalConnected = true
fullRaw.fullyCharged = true
fullRaw.adapterWatts = 15
fullRaw.batteryWatts = 0
let fullFlow = PowerFlowCalculator.evaluate(fullRaw)
checkEqual(fullFlow.mode, .full, "充满模式")
var idleRaw = fullRaw
idleRaw.fullyCharged = false
checkEqual(PowerFlowCalculator.evaluate(idleRaw).mode, .idle, "接电电池空闲模式")

var acOnlyRaw = PowerFlowRawSample()
acOnlyRaw.externalConnected = true
acOnlyRaw.adapterWatts = 20
acOnlyRaw.hasBattery = false
let acOnlyFlow = PowerFlowCalculator.evaluate(acOnlyRaw)
checkEqual(acOnlyFlow.mode, .acOnly, "无电池外接电源模式")
let startingFlow = PowerFlowCalculator.evaluate(PowerFlowRawSample())
checkEqual(startingFlow.mode, .starting, "没有任何读数时为读取中")
checkEqual(startingFlow.adapterWatts, nil, "没有读数时不伪造适配器功率")

var partialChipRaw = PowerFlowRawSample()
partialChipRaw.hasBattery = true
partialChipRaw.externalConnected = true
partialChipRaw.adapterWatts = 30
partialChipRaw.batteryWatts = 0
partialChipRaw.systemWatts = 30
partialChipRaw.residualWatts = 5
partialChipRaw.chipComplete = false
let partialChipFlow = PowerFlowCalculator.evaluate(partialChipRaw)
checkEqual(partialChipFlow.residualWatts, nil, "分项不全时不计算余量")
partialChipRaw.chipComplete = true
checkEqual(PowerFlowCalculator.evaluate(partialChipRaw).residualWatts, 5, "分项完整时保留余量")
var deviceFlowRaw = PowerFlowRawSample()
deviceFlowRaw.displayWatts = 3.4
deviceFlowRaw.usbWatts = 1.7
deviceFlowRaw.displayEstimatedWatts = 2.4
deviceFlowRaw.usbEstimatedWatts = 3.1
let deviceFlow = PowerFlowCalculator.evaluate(deviceFlowRaw)
checkEqual(deviceFlow.displayWatts, 3.4, "显示功率原样透传")
checkEqual(deviceFlow.usbWatts, 1.7, "外接设备总功率原样透传")
checkEqual(deviceFlow.displayEstimatedWatts, 2.4, "显示功率推算值原样透传")
checkEqual(deviceFlow.usbEstimatedWatts, 3.1, "外接设备推算值原样透传")
checkEqual(PowerFlowFormat.watts(50.6), "50.6 W", "功率格式")
checkEqual(PowerFlowFormat.signedWatts(-12.3), "−12.3 W", "带符号功率格式")
checkEqual(PowerFlowFormat.watts(nil), "—", "空功率显示破折号")

let actualTelemetry = PowerTelemetryReader().read()
check(actualTelemetry.batteryPercent == nil || (0...100).contains(actualTelemetry.batteryPercent!), "实际遥测电量在 0-100 范围")
check(actualTelemetry.batteryWatts == nil || abs(actualTelemetry.batteryWatts!) <= 450, "实际遥测电池功率范围合理")
check(actualTelemetry.systemWatts == nil || actualTelemetry.systemWatts! >= 0, "实际遥测整机功率非负")
check(!actualTelemetry.sourceLabel.isEmpty, "实际遥测带数据来源标签")
print("  实际遥测：电量 \(actualTelemetry.batteryPercent.map { String(format: "%.0f%%", $0) } ?? "—")，适配器 \(PowerFlowFormat.watts(actualTelemetry.adapterWatts))，电池 \(PowerFlowFormat.signedWatts(actualTelemetry.batteryWatts))，整机 \(PowerFlowFormat.watts(actualTelemetry.systemWatts))，来源 \(actualTelemetry.sourceLabel)")

group("风扇策略")
checkEqual(FanTrigger.allCases.map(\.title), ["常开", "40°C", "50°C", "60°C", "80°C+"], "温度触发 5 档文案")
checkEqual(FanSpeedSetting.allCases.map(\.title), ["默认", "25%", "50%", "75%", "100%", "自定义", "曲线"], "风扇转速 7 档文案")
checkEqual(FanTrigger.allCases.compactMap(\.threshold), [40, 50, 60, 80], "温度阈值")
checkEqual(FanSpeedSetting.allCases.compactMap(\.percent), [25, 50, 75, 100], "转速百分比")
let fanEnabled = FanControlSettings(enabled: true, trigger: .c60, speed: .p50)
checkEqual(FanPolicy.desiredSpeed(settings: fanEnabled, temperatureCelsius: 59.9, currentlyForced: false, paused: false), .automatic, "未到阈值保持自动")
checkEqual(FanPolicy.desiredSpeed(settings: fanEnabled, temperatureCelsius: 60, currentlyForced: false, paused: false), .p50, "达到阈值强制 50%")
checkEqual(FanPolicy.desiredSpeed(settings: fanEnabled, temperatureCelsius: 58.5, currentlyForced: true, paused: false), .p50, "回差内保持强制")
checkEqual(FanPolicy.desiredSpeed(settings: fanEnabled, temperatureCelsius: 57.9, currentlyForced: true, paused: false), .automatic, "回落到阈值下方 2°C 恢复自动")
let fanAlways = FanControlSettings(enabled: true, trigger: .alwaysOn, speed: .p100)
checkEqual(FanPolicy.desiredSpeed(settings: fanAlways, temperatureCelsius: nil, currentlyForced: false, paused: false), .p100, "常开无需温度也强制 100%")
let fanDefault = FanControlSettings(enabled: true, trigger: .alwaysOn, speed: .automatic)
checkEqual(FanPolicy.desiredSpeed(settings: fanDefault, temperatureCelsius: 99, currentlyForced: false, paused: false), .automatic, "常开 + 默认仍是系统自动")
let fanCustom = FanControlSettings(enabled: true, trigger: .c60, speed: .custom, customRPMs: customFanTargets)
checkEqual(FanPolicy.desiredSpeed(settings: fanCustom, temperatureCelsius: 60, currentlyForced: false, paused: false), .custom, "达到阈值应用每风扇自定义 RPM")
checkEqual(FanPolicy.desiredSpeed(settings: fanCustom, temperatureCelsius: 57, currentlyForced: true, paused: false), .automatic, "自定义 RPM 同样遵守 2°C 回差")
let fanCustomEmpty = FanControlSettings(enabled: true, trigger: .alwaysOn, speed: .custom)
checkEqual(FanPolicy.desiredSpeed(settings: fanCustomEmpty, temperatureCelsius: 99, currentlyForced: false, paused: false), .automatic, "自定义模式缺少目标时回退自动")
let fanCustomPaused = FanControlSettings(enabled: true, trigger: .alwaysOn, speed: .custom, customRPMs: customFanTargets)
checkEqual(FanPolicy.desiredSpeed(settings: fanCustomPaused, temperatureCelsius: 99, currentlyForced: false, paused: true), .automatic, "暂停时自定义 RPM 也恢复自动")
checkEqual(FanPolicy.desiredSpeed(settings: fanEnabled, temperatureCelsius: 90, currentlyForced: false, paused: true), .automatic, "暂停时恢复自动")
var disabledFan = fanEnabled
disabledFan.enabled = false
checkEqual(FanPolicy.desiredSpeed(settings: disabledFan, temperatureCelsius: 90, currentlyForced: true, paused: false), .automatic, "关闭风扇控制恢复自动")
let fanCurveSettings = FanControlSettings(enabled: true, trigger: .c80, speed: .curve)
checkEqual(FanPolicy.desiredSpeed(settings: fanCurveSettings, temperatureCelsius: 45, currentlyForced: false, paused: false), .curve, "曲线模式忽略触发阈值，按温度连续控制")
checkEqual(FanPolicy.desiredSpeed(settings: fanCurveSettings, temperatureCelsius: nil, currentlyForced: false, paused: false), .automatic, "曲线模式无温度时回退自动")
let curveRange = FanRPMRange(minRPM: 2000, maxRPM: 6000)
let defaultCurve = FanCurve()
checkEqual(defaultCurve.fractions.count, 6, "曲线默认 6 个温度点")
checkEqual(defaultCurve.rpm(at: 40, range: curveRange), 2480, "曲线 40°C 使用最低端比例")
checkEqual(defaultCurve.rpm(at: 45, range: curveRange), 2680, "曲线 45°C 线性插值")
checkEqual(defaultCurve.rpm(at: 90, range: curveRange), 6000, "曲线 90°C 使用最高端比例")
checkEqual(defaultCurve.rpm(at: 20, range: curveRange), 2480, "曲线低于 40°C 保持端点")
checkEqual(defaultCurve.rpm(at: 120, range: curveRange), 6000, "曲线高于 90°C 保持端点")
let clampedCurve = FanCurve(fractions: [-1, 2, 0.5])
checkEqual(clampedCurve.fractions.count, 6, "曲线缺失温度点补齐")
checkEqual(clampedCurve.fractions[0], 0, "曲线比例下限夹紧")
checkEqual(clampedCurve.fractions[1], 1, "曲线比例上限夹紧")
let legacyFanSettings = try JSONDecoder().decode(FanControlSettings.self, from: Data(#"{"enabled":false,"trigger":"alwaysOn","speed":"p100"}"#.utf8))
checkEqual(legacyFanSettings.customRPMs, [], "旧配置缺少 customRPMs 可兼容解码")
checkEqual(legacyFanSettings.curve.fractions, FanCurve.defaultFractions, "旧配置缺少 curve 可兼容解码")
let fanTelemetry = FanTelemetryReader().read()
check(fanTelemetry.temperatureCelsius == nil || (fanTelemetry.temperatureCelsius! > 1 && fanTelemetry.temperatureCelsius! < 120), "实际风扇温度在合理范围")
check(fanTelemetry.fans.allSatisfy { $0.actualRPM == nil || ($0.actualRPM! >= 0 && $0.actualRPM! < 20000) }, "实际风扇转速范围合理")
print("  风扇遥测：温度 \(fanTelemetry.temperatureCelsius.map { String(format: "%.1f°C", $0) } ?? "—")，风扇 \(fanTelemetry.fans.count) 个，来源 \(fanTelemetry.source)")

// 标记与收尾
if failed == 0 {
    print("\n全部通过：\(passed) 项")
    exit(0)
} else {
    print("\n测试完成：通过 \(passed) 项，失败 \(failed) 项")
    exit(1)
}
