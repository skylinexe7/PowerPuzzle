import Foundation
import CoreGraphics
import IOKit
import IOKit.ps

// MARK: - 功率流模型

public enum PowerFlowMode: String, Equatable, Sendable {
    case starting
    case charging
    case discharging
    case hybrid
    case full
    case idle
    case acOnly
    case unknown

    public var title: String {
        switch self {
        case .starting: return "读取中"
        case .charging: return "正在充电"
        case .discharging: return "电池供电"
        case .hybrid: return "电源 + 电池供电"
        case .full: return "电池已充满"
        case .idle: return "接电 · 电池空闲"
        case .acOnly: return "外接电源 · 无电池"
        case .unknown: return "供电状态不明"
        }
    }
}

/// 一次完整遥测读数。所有瓦数均为本机读取或由同一采样窗口的读数推算。
public struct PowerFlowRawSample: Equatable, Sendable {
    public var timestamp: Date = Date()
    public var batteryPercent: Double?
    public var hasBattery: Bool = false
    public var externalConnected: Bool = false
    public var isCharging: Bool = false
    public var fullyCharged: Bool = false
    public var adapterWatts: Double?
    public var adapterRatedWatts: Double?
    public var adapterName: String?
    public var batteryWatts: Double?
    public var systemWatts: Double?
    public var systemEstimated: Bool = false
    public var cpuWatts: Double?
    public var gpuWatts: Double?
    public var discreteGPUWatts: Double?
    public var chipTotalWatts: Double?
    public var aneWatts: Double?
    public var memoryWatts: Double?
    public var displayWatts: Double?
    public var usbWatts: Double?
    public var wifiWatts: Double?
    public var displayEstimatedWatts: Double?
    public var usbEstimatedWatts: Double?
    public var chipComplete: Bool = false
    public var chipPartial: Bool = false
    public var residualWatts: Double?
    public var sourceLabel: String = "读取中"
    public var temperatureCelsius: Double?
    public var fanTemperatureCelsius: Double?
    public var fanReadings: [FanReading] = []

    public init() {}
}

public struct PowerFlowSnapshot: Equatable, Sendable {
    public var timestamp: Date
    public var mode: PowerFlowMode
    public var batteryPercent: Int?
    public var hasBattery: Bool
    public var externalConnected: Bool
    public var isCharging: Bool
    public var fullyCharged: Bool
    public var adapterWatts: Double?
    public var adapterRatedWatts: Double?
    public var adapterName: String?
    public var batteryWatts: Double?
    public var systemWatts: Double?
    public var systemEstimated: Bool
    public var cpuWatts: Double?
    public var gpuWatts: Double?
    public var discreteGPUWatts: Double?
    public var chipTotalWatts: Double?
    public var aneWatts: Double?
    public var memoryWatts: Double?
    public var displayWatts: Double?
    public var usbWatts: Double?
    public var wifiWatts: Double?
    public var displayEstimatedWatts: Double?
    public var usbEstimatedWatts: Double?
    public var residualWatts: Double?
    public var chipComplete: Bool
    public var chipPartial: Bool
    public var sourceLabel: String
    public var temperatureCelsius: Double?
    public var fanTemperatureCelsius: Double?
    public var fanReadings: [FanReading]

    public var adapterDisplay: String { PowerFlowFormat.watts(adapterWatts) }
    public var batteryDisplay: String { PowerFlowFormat.signedWatts(batteryWatts) }
    public var systemDisplay: String { PowerFlowFormat.watts(systemWatts) }
    public var residualDisplay: String { PowerFlowFormat.watts(residualWatts) }
    public var batteryPercentDisplay: String { batteryPercent.map { "\($0)%" } ?? "—" }
}

public enum PowerFlowFormat {
    public static func watts(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "—" }
        if abs(value) >= 100 { return String(format: "%.0f W", value) }
        if abs(value) >= 10 { return String(format: "%.1f W", value) }
        if abs(value) < 0.01 { return "0 W" }
        return String(format: "%.2f W", value)
    }

    public static func signedWatts(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "—" }
        if abs(value) < 0.01 { return "0 W" }
        let text = watts(abs(value))
        return (value > 0 ? "+" : "−") + text
    }

    public static func compactWatts(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "—" }
        if abs(value) >= 100 { return String(format: "%.0f", value) }
        if abs(value) >= 10 { return String(format: "%.1f", value) }
        return String(format: "%.2f", value)
    }
}

// MARK: - 计算

public enum PowerFlowCalculator {
    public static func evaluate(_ raw: PowerFlowRawSample) -> PowerFlowSnapshot {
        let anyData = raw.adapterWatts != nil || raw.batteryWatts != nil || raw.systemWatts != nil || raw.batteryPercent != nil
        var adapter = raw.adapterWatts
        if !raw.externalConnected, anyData { adapter = 0 }
        let battery = raw.batteryWatts
        var system = raw.systemWatts
        var systemEstimated = raw.systemEstimated

        if system == nil {
            if raw.externalConnected, let adapter, let battery {
                system = adapter - battery
                systemEstimated = true
            } else if !raw.externalConnected, let battery, battery < -0.009 {
                system = -battery
                systemEstimated = true
            } else if raw.externalConnected, let adapter {
                system = adapter
                systemEstimated = true
            }
        }

        let mode = mode(
            hasBattery: raw.hasBattery,
            externalConnected: raw.externalConnected,
            isCharging: raw.isCharging,
            fullyCharged: raw.fullyCharged,
            adapterWatts: adapter,
            batteryWatts: battery,
            anyData: anyData
        )

        var residual = raw.residualWatts
        if !raw.chipComplete { residual = nil }

        return PowerFlowSnapshot(
            timestamp: raw.timestamp,
            mode: mode,
            batteryPercent: raw.batteryPercent.map { Int(($0.isFinite ? $0 : 0).rounded()) },
            hasBattery: raw.hasBattery,
            externalConnected: raw.externalConnected,
            isCharging: (battery ?? 0) > 0.12,
            fullyCharged: raw.fullyCharged,
            adapterWatts: adapter,
            adapterRatedWatts: raw.adapterRatedWatts,
            adapterName: raw.adapterName,
            batteryWatts: battery,
            systemWatts: system,
            systemEstimated: systemEstimated,
            cpuWatts: raw.cpuWatts,
            gpuWatts: raw.gpuWatts,
            discreteGPUWatts: raw.discreteGPUWatts,
            chipTotalWatts: raw.chipTotalWatts,
            aneWatts: raw.aneWatts,
            memoryWatts: raw.memoryWatts,
            displayWatts: raw.displayWatts,
            usbWatts: raw.usbWatts,
            wifiWatts: raw.wifiWatts,
            displayEstimatedWatts: raw.displayEstimatedWatts,
            usbEstimatedWatts: raw.usbEstimatedWatts,
            residualWatts: residual,
            chipComplete: raw.chipComplete,
            chipPartial: raw.chipPartial,
            sourceLabel: raw.sourceLabel,
            temperatureCelsius: raw.temperatureCelsius,
            fanTemperatureCelsius: raw.fanTemperatureCelsius,
            fanReadings: raw.fanReadings
        )
    }

    private static func mode(
        hasBattery: Bool,
        externalConnected: Bool,
        isCharging: Bool,
        fullyCharged: Bool,
        adapterWatts: Double?,
        batteryWatts: Double?,
        anyData: Bool
    ) -> PowerFlowMode {
        guard anyData else { return .starting }
        let adapter = adapterWatts ?? 0
        let battery = batteryWatts ?? 0
        if !hasBattery {
            return adapter > 0.04 ? .acOnly : .unknown
        }
        if externalConnected && adapter > 0.04 {
            if battery > 0.12 { return .charging }
            if battery < -0.12 { return .hybrid }
            if fullyCharged { return .full }
            return .idle
        }
        if battery < -0.12 { return .discharging }
        if fullyCharged { return .full }
        return .unknown
    }
}

// MARK: - 采样器

public final class PowerTelemetryMonitor {
    private let queue = DispatchQueue(label: "com.powerpuzzle.telemetry", qos: .utility)
    private var timer: DispatchSourceTimer?
    private var reader: PowerTelemetryReader?
    private var generation = 0

    public var onUpdate: ((PowerFlowSnapshot) -> Void)?

    public init() {}

    public func start(interval: TimeInterval = 2.0) {
        queue.async { [weak self] in
            guard let self else { return }
            self.generation += 1
            let generation = self.generation
            self.timer?.cancel()
            self.reader = self.reader ?? PowerTelemetryReader()
            let timer = DispatchSource.makeTimerSource(queue: self.queue)
            timer.schedule(deadline: .now(), repeating: max(0.5, interval), leeway: .milliseconds(180))
            timer.setEventHandler { [weak self] in
                guard let self, self.generation == generation, let reader = self.reader else { return }
                let sample = reader.read()
                let snapshot = PowerFlowCalculator.evaluate(sample)
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.generation == generation else { return }
                    self.onUpdate?(snapshot)
                }
            }
            self.timer = timer
            timer.resume()
        }
    }

    public func stop() {
        queue.async { [weak self] in
            guard let self else { return }
            self.generation += 1
            self.timer?.cancel()
            self.timer = nil
            self.reader = nil
        }
    }
}

/// 只读采集器：IOPowerSources / AppleSmartBattery / AppleSMC。不需要 root，不修改系统设置。
public final class PowerTelemetryReader {
    private let smc: SMCReader?
    private let hasSMC: Bool
    private let fanReader = FanTelemetryReader()

    public init() {
        let reader = SMCReader()
        self.smc = reader
        self.hasSMC = reader.isOpen
    }

    public func read() -> PowerFlowRawSample {
        let power = PowerSourceInfo.current()
        let battery = AppleSmartBatteryInfo.current()
        let adapterInfo = ExternalAdapterInfo.current()
        var sample = PowerFlowRawSample()
        sample.timestamp = Date()
        sample.batteryPercent = power.percent
        sample.hasBattery = power.hasBattery ?? battery.hasBattery
        sample.externalConnected = power.onAC ?? battery.externalConnected
        sample.isCharging = power.isCharging ?? battery.isCharging
        sample.fullyCharged = power.fullyCharged ?? battery.fullyCharged
        sample.adapterRatedWatts = adapterInfo.watts ?? battery.adapterRatedWatts
        sample.adapterName = adapterInfo.name ?? battery.adapterName

        let smcAdapter = hasSMC ? smc?.read("PSTR") : nil
        let smcAdapterDC = hasSMC ? smc?.read("PDTR") : nil
        let batteryVoltageMV = battery.voltageMV
        let smcVoltageBE = hasSMC ? smc?.read("B0AV") : nil
        let smcVoltageLE = hasSMC ? smc?.read("B0AV", littleEndian: true) : nil
        let useLittle = Self.preferLittleEndian(be: smcVoltageBE, le: smcVoltageLE, batteryVoltage: batteryVoltageMV)
        let smcBatteryVoltageMV = useLittle ? smcVoltageLE : smcVoltageBE
        let smcBatteryCurrentMA = hasSMC ? smc?.read("B0AC", littleEndian: useLittle) : nil
        let smcBatteryWatts = Self.batteryWatts(currentMA: smcBatteryCurrentMA, voltageMV: smcBatteryVoltageMV)

        let ioregBatteryWatts = Self.batteryWatts(currentMA: battery.currentMA, voltageMV: batteryVoltageMV)
        let pmu = battery.powerTelemetry
        let pmuAdapter = Self.plausible(Self.number(pmu["SystemPowerIn"]), 0, 700).map { $0 / 1000 }
        let pmuBattery = Self.signedPlausible(Self.number(pmu["BatteryPower"]), -450, 450).map { $0 / 1000 }
        let pmuSystem = Self.plausible(Self.number(pmu["SystemLoad"]), 0, 700).map { $0 / 1000 }

        var adapter: Double?
        if sample.externalConnected {
            adapter = Self.firstFinite([
                Self.plausible(smcAdapter, 0, 700),
                Self.plausible(pmuAdapter, 0, 700),
                Self.plausible(smcAdapterDC, 0, 700)
            ])
        } else {
            adapter = 0
        }

        let batteryWatts = Self.firstFinite([
            smcBatteryWatts,
            ioregBatteryWatts,
            pmuBattery
        ])

        var system: Double?
        var estimated = false
        if sample.externalConnected, let adapter, let batteryWatts {
            system = adapter - batteryWatts
            estimated = true
        } else if !sample.externalConnected, let batteryWatts, batteryWatts < -0.009 {
            system = -batteryWatts
            estimated = true
        } else if sample.externalConnected, let adapter {
            system = adapter
            estimated = true
        } else if let pmuSystem, pmuSystem > 0 {
            system = pmuSystem
        }

        // SMC 的封装分项是同一时刻的即时读数。Intel 没有 ANE 通道；内存/整机分项不全时不计算余量。
        let cpu = Self.plausible(hasSMC ? smc?.read("PCPC") : nil, 0, 250)
        let gpu = Self.plausible(hasSMC ? smc?.read("PCPG") : nil, 0, 250)
        let chipTotal = Self.plausible(hasSMC ? smc?.read("PCPT") : nil, 0, 700)
        let discreteGPU = Self.plausible(hasSMC ? smc?.read("PG0R") : nil, 0, 250)
        let memory = Self.plausible(hasSMC ? smc?.read("PC3C") : nil, 0, 100)
        let display = Self.firstFinite([
            Self.plausible(hasSMC ? smc?.read("PBwo") : nil, 0, 100),
            Self.plausible(hasSMC ? smc?.read("PDBR") : nil, 0, 100),
            Self.plausible(hasSMC ? smc?.read("PBLR") : nil, 0.01, 100)
        ])
        let wifi = Self.plausible(hasSMC ? smc?.read("wiPm") : nil, 0, 30)
        let usb = Self.usbOutWatts(battery.powerOutDetails) ?? Self.plausible(hasSMC ? smc?.read("PUSB") : nil, 0, 240)
        let displayEstimate = Self.estimatedDisplayWatts()
        let usbEstimate = Self.estimatedExternalUSBWatts()
        let temperature = Self.firstFinite([
            Self.plausible(hasSMC ? smc?.read("TB0T") : nil, 1, 100),
            Self.plausible(hasSMC ? smc?.read("TC0F") : nil, 1, 120)
        ])

        let chipPartial = [cpu, gpu, chipTotal, discreteGPU].contains { $0 != nil }
        let chipComplete = false
        let source: String
        if hasSMC && (Self.plausible(smcAdapter, 0, 700) != nil || smcBatteryWatts != nil) {
            source = "本机实测"
        } else if adapter != nil || batteryWatts != nil || system != nil {
            source = "IOKit 实测"
        } else {
            source = "读取中"
        }

        sample.adapterWatts = adapter
        sample.batteryWatts = batteryWatts
        sample.systemWatts = system
        sample.systemEstimated = estimated
        sample.cpuWatts = cpu
        sample.gpuWatts = gpu
        sample.discreteGPUWatts = discreteGPU
        sample.chipTotalWatts = chipTotal
        sample.aneWatts = nil
        sample.memoryWatts = memory
        sample.displayWatts = display
        sample.usbWatts = usb
        sample.wifiWatts = wifi
        sample.displayEstimatedWatts = displayEstimate
        sample.usbEstimatedWatts = usbEstimate
        sample.chipComplete = chipComplete
        sample.chipPartial = chipPartial

        let fanTelemetry = fanReader.read()
        sample.fanTemperatureCelsius = fanTelemetry.temperatureCelsius
        sample.fanReadings = fanTelemetry.fans
        sample.residualWatts = nil
        sample.sourceLabel = source
        sample.temperatureCelsius = temperature
        return sample
    }

    private static func number(_ value: Any?) -> Double? {
        (value as? NSNumber)?.doubleValue
    }

    private static func firstFinite(_ values: [Double?]) -> Double? {
        values.first { value in
            guard let value else { return false }
            return value.isFinite
        } ?? nil
    }

    private static func plausible(_ value: Double?, _ low: Double, _ high: Double) -> Double? {
        guard let value, value.isFinite, value >= low, value <= high else { return nil }
        return value
    }

    private static func signedPlausible(_ value: Double?, _ low: Double, _ high: Double) -> Double? {
        guard let value, value.isFinite, value >= low, value <= high else { return nil }
        return value
    }

    private static func batteryWatts(currentMA: Double?, voltageMV: Double?) -> Double? {
        guard let currentMA, let voltageMV,
              currentMA.isFinite, voltageMV.isFinite,
              currentMA >= -30000, currentMA <= 30000,
              voltageMV >= 1000, voltageMV <= 25000 else { return nil }
        let watts = currentMA * voltageMV / 1_000_000
        guard watts.isFinite, abs(watts) <= 450 else { return nil }
        return watts
    }

    private static func preferLittleEndian(be: Double?, le: Double?, batteryVoltage: Double?) -> Bool {
        if let batteryVoltage, let be, let le {
            return abs(le - batteryVoltage) + 150 < abs(be - batteryVoltage)
        }
        if let batteryVoltage, let be {
            return abs(be - batteryVoltage) > 500
        }
        if let batteryVoltage, let le {
            return abs(le - batteryVoltage) < 500
        }
        return false
    }

    private static func estimatedDisplayWatts() -> Double? {
        guard internalDisplayIsActive() else { return 0 }
        guard let brightness = internalDisplayBrightness() else { return nil }
        return Swift.max(0.8, Swift.min(12.0, 0.8 + 7.2 * brightness))
    }

    private static func internalDisplayIsActive() -> Bool {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return false }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &ids, &count) == .success else { return false }
        return ids.prefix(Int(count)).contains { CGDisplayIsBuiltin($0) != 0 }
    }

    private static func internalDisplayBrightness() -> Double? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("AppleBacklightDisplay"), &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            var properties: Unmanaged<CFMutableDictionary>?
            guard IORegistryEntryCreateCFProperties(service, &properties, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                  let dict = properties?.takeRetainedValue() as? [String: Any],
                  let parameters = dict["IODisplayParameters"] as? [String: Any],
                  let brightness = parameters["brightness"] as? [String: Any],
                  let value = (brightness["value"] as? NSNumber)?.doubleValue,
                  let maximum = (brightness["max"] as? NSNumber)?.doubleValue,
                  maximum > 0 else { continue }
            return Swift.max(0, Swift.min(1, value / maximum))
        }
        return nil
    }

    /// 外接 USB 设备的粗略估算：仅在没有实测 PowerOutDetails/PUSB 时作为软件推算。
    private static func estimatedExternalUSBWatts() -> Double? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOUSBHostDevice"), &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        var total = 0.0
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            var properties: Unmanaged<CFMutableDictionary>?
            guard IORegistryEntryCreateCFProperties(service, &properties, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                  let dict = properties?.takeRetainedValue() as? [String: Any] else { continue }
            let builtIn = (dict["Built-In"] as? NSNumber)?.boolValue ?? false
            let nonRemovable = (dict["non-removable"] as? String)?.lowercased() == "yes"
            if builtIn || nonRemovable { continue }
            let deviceClass = (dict["bDeviceClass"] as? NSNumber)?.intValue ?? 0
            let watts: Double
            switch deviceClass {
            case 3, 6, 7, 9: watts = 0.5
            case 8: watts = 2.5
            case 1, 239: watts = 1.0
            default: watts = 1.0
            }
            total += watts
        }
        return total
    }

    private static func usbOutWatts(_ details: [[String: Any]]?) -> Double? {
        guard let details, !details.isEmpty else { return nil }
        var total = 0.0
        var count = 0
        for item in details {
            if let raw = item["Watts"] as? NSNumber {
                let value = raw.doubleValue / 1000
                if value.isFinite, value >= 0, value <= 65 {
                    total += value
                    count += 1
                }
            }
        }
        return count == details.count ? total : nil
    }
}

// MARK: - 系统读数

private struct PowerSourceInfo {
    var percent: Double?
    var hasBattery: Bool?
    var onAC: Bool?
    var isCharging: Bool?
    var fullyCharged: Bool?

    static func current() -> PowerSourceInfo {
        var result = PowerSourceInfo()
        guard let infoRef = IOPSCopyPowerSourcesInfo() else { return result }
        let info = infoRef.takeRetainedValue()
        guard let listRef = IOPSCopyPowerSourcesList(info) else { return result }
        let list = listRef.takeRetainedValue()
        let count = CFArrayGetCount(list)
        for index in 0..<count {
            let item = unsafeBitCast(CFArrayGetValueAtIndex(list, index), to: CFTypeRef.self)
            guard let descriptionRef = IOPSGetPowerSourceDescription(info, item) else { continue }
            let description = descriptionRef.takeUnretainedValue() as? [String: Any] ?? [:]
            let type = description[kIOPSTypeKey] as? String
            guard type == kIOPSInternalBatteryType || description[kIOPSTransportTypeKey] as? String == kIOPSInternalType else { continue }
            result.hasBattery = true
            let current = description[kIOPSCurrentCapacityKey] as? NSNumber
            let maxCapacity = description[kIOPSMaxCapacityKey] as? NSNumber
            if let current, let maxCapacity, maxCapacity.doubleValue > 0 {
                result.percent = min(100, max(0, current.doubleValue / maxCapacity.doubleValue * 100))
            }
            if let state = description[kIOPSPowerSourceStateKey] as? String {
                result.onAC = state == kIOPSACPowerValue
            }
            if let charging = description[kIOPSIsChargingKey] as? NSNumber {
                result.isCharging = charging.boolValue
            }
            if let charged = description[kIOPSIsChargedKey] as? NSNumber {
                result.fullyCharged = charged.boolValue
            }
            break
        }
        return result
    }
}

private struct AppleSmartBatteryInfo {
    var hasBattery = false
    var externalConnected = false
    var isCharging = false
    var fullyCharged = false
    var voltageMV: Double?
    var currentMA: Double?
    var adapterRatedWatts: Double?
    var adapterName: String?
    var powerTelemetry: [String: Any] = [:]
    var powerOutDetails: [[String: Any]]?

    static func current() -> AppleSmartBatteryInfo {
        var result = AppleSmartBatteryInfo()
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return result }
        defer { IOObjectRelease(service) }
        var properties: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &properties, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let dict = properties?.takeRetainedValue() as? [String: Any] else { return result }
        result.hasBattery = (dict["BatteryInstalled"] as? NSNumber)?.boolValue ?? false
        result.externalConnected = (dict["ExternalConnected"] as? NSNumber)?.boolValue ?? false
        result.isCharging = (dict["IsCharging"] as? NSNumber)?.boolValue ?? false
        result.fullyCharged = (dict["FullyCharged"] as? NSNumber)?.boolValue ?? false
        result.voltageMV = (dict["Voltage"] as? NSNumber)?.doubleValue
        if let instant = dict["InstantAmperage"] as? NSNumber {
            result.currentMA = Self.signedValue(instant)
        } else if let amperage = dict["Amperage"] as? NSNumber {
            result.currentMA = Self.signedValue(amperage)
        }
        if let adapter = dict["AdapterDetails"] as? [String: Any] {
            result.adapterRatedWatts = (adapter["Watts"] as? NSNumber)?.doubleValue
            result.adapterName = adapter["Name"] as? String
        }
        result.powerTelemetry = dict["PowerTelemetryData"] as? [String: Any] ?? [:]
        if let details = dict["PowerOutDetails"] as? [[String: Any]] {
            result.powerOutDetails = details
        }
        return result
    }

    private static func signedValue(_ number: NSNumber) -> Double {
        let raw = number.doubleValue
        if raw > 2_147_483_647 {
            let bits = number.uint64Value
            if bits <= UInt64(UInt32.max) {
                return Double(Int32(bitPattern: UInt32(bits)))
            }
            return Double(Int64(bitPattern: bits))
        }
        return raw
    }
}

private struct ExternalAdapterInfo {
    var watts: Double?
    var name: String?

    static func current() -> ExternalAdapterInfo {
        var result = ExternalAdapterInfo()
        guard let detailsRef = IOPSCopyExternalPowerAdapterDetails() else { return result }
        let details = detailsRef.takeRetainedValue() as? [String: Any] ?? [:]
        result.watts = (details["Watts"] as? NSNumber)?.doubleValue
        result.name = details["Name"] as? String
        return result
    }
}

// MARK: - SMC 只读访问

private final class SMCReader {
    private var connection: io_connect_t = 0
    private var metadata: [UInt32: SMCKeyInfo] = [:]

    private struct SMCKeyInfo {
        let size: UInt32
        let type: UInt32
        let attributes: UInt8
    }

    var isOpen: Bool { connection != 0 }

    init() {
        var iterator: io_iterator_t = 0
        if IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("AppleSMC"), &iterator) == KERN_SUCCESS {
            while case let service = IOIteratorNext(iterator), service != 0 {
                var name = [CChar](repeating: 0, count: 128)
                if IORegistryEntryGetName(service, &name) == KERN_SUCCESS,
                   String(cString: name) == "AppleSMCKeysEndpoint" {
                    IOServiceOpen(service, mach_task_self_, 0, &connection)
                }
                IOObjectRelease(service)
                if connection != 0 { break }
            }
            IOObjectRelease(iterator)
        }
        if connection == 0 {
            let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
            if service != 0 {
                IOServiceOpen(service, mach_task_self_, 0, &connection)
                IOObjectRelease(service)
            }
        }
    }

    deinit {
        if connection != 0 { IOServiceClose(connection) }
    }

    func read(_ key: String, littleEndian: Bool = false) -> Double? {
        guard connection != 0 else { return nil }
        let code = Self.fourCC(key)
        let info: SMCKeyInfo
        if let cached = metadata[code] {
            info = cached
        } else {
            guard let queried = query(code) else { return nil }
            metadata[code] = queried
            info = queried
        }

        var request = [UInt8](repeating: 0, count: 80)
        Self.writeUInt32LE(&request, 0, code)
        Self.writeUInt32LE(&request, 28, info.size)
        Self.writeUInt32LE(&request, 32, info.type)
        request[36] = info.attributes
        request[42] = 5

        var response = [UInt8](repeating: 0, count: 80)
        var responseSize = 80
        let result: kern_return_t = request.withUnsafeBytes { inputPointer in
            response.withUnsafeMutableBytes { outputPointer in
                IOConnectCallStructMethod(connection, 2, inputPointer.baseAddress, 80, outputPointer.baseAddress, &responseSize)
            }
        }
        guard result == KERN_SUCCESS, responseSize == 80, response[40] == 0 else { return nil }
        var bytes = Array(response[48..<80])
        if littleEndian && info.size == 2 && (info.type == Self.fourCC("si16") || info.type == Self.fourCC("ui16")) {
            bytes[0] = response[49]
            bytes[1] = response[48]
        }
        return Self.decode(type: info.type, bytes: bytes, size: info.size)
    }

    private func query(_ code: UInt32) -> SMCKeyInfo? {
        var request = [UInt8](repeating: 0, count: 80)
        Self.writeUInt32LE(&request, 0, code)
        request[42] = 9
        var response = [UInt8](repeating: 0, count: 80)
        var responseSize = 80
        let result: kern_return_t = request.withUnsafeBytes { inputPointer in
            response.withUnsafeMutableBytes { outputPointer in
                IOConnectCallStructMethod(connection, 2, inputPointer.baseAddress, 80, outputPointer.baseAddress, &responseSize)
            }
        }
        guard result == KERN_SUCCESS, responseSize == 80, response[40] == 0 else { return nil }
        let size = Self.readUInt32LE(response, 28)
        guard size > 0, size <= 32 else { return nil }
        return SMCKeyInfo(
            size: size,
            type: Self.readUInt32LE(response, 32),
            attributes: response[36]
        )
    }

    private static func decode(type: UInt32, bytes: [UInt8], size: UInt32) -> Double? {
        if type == fourCC("flt "), size == 4 {
            let raw = readUInt32LE(bytes, 0)
            let value = Double(Float(bitPattern: raw))
            return value.isFinite ? value : nil
        }
        if type == fourCC("ioft"), size == 8 {
            var raw: UInt64 = 0
            for index in 0..<8 { raw |= UInt64(bytes[index]) << (8 * index) }
            let value = Double(raw) / 65536.0
            return value.isFinite ? value : nil
        }
        guard size == 2 else { return nil }
        let unsigned = (UInt16(bytes[0]) << 8) | UInt16(bytes[1])
        let signed = Int16(bitPattern: unsigned)
        switch type {
        case fourCC("ui16"): return Double(unsigned)
        case fourCC("si16"): return Double(signed)
        case fourCC("sp78"): return Double(signed) / 256.0
        case fourCC("sp87"): return Double(signed) / 128.0
        case fourCC("sp96"): return Double(signed) / 64.0
        case fourCC("fpe2"): return Double(unsigned) / 4.0
        default: return nil
        }
    }

    private static func fourCC(_ text: String) -> UInt32 {
        let bytes = Array(text.utf8)
        guard bytes.count >= 4 else { return 0 }
        return (UInt32(bytes[0]) << 24) | (UInt32(bytes[1]) << 16) | (UInt32(bytes[2]) << 8) | UInt32(bytes[3])
    }

    private static func writeUInt32LE(_ bytes: inout [UInt8], _ offset: Int, _ value: UInt32) {
        bytes[offset] = UInt8(value & 0xff)
        bytes[offset + 1] = UInt8((value >> 8) & 0xff)
        bytes[offset + 2] = UInt8((value >> 16) & 0xff)
        bytes[offset + 3] = UInt8((value >> 24) & 0xff)
    }

    private static func readUInt32LE(_ bytes: [UInt8], _ offset: Int) -> UInt32 {
        UInt32(bytes[offset]) |
            (UInt32(bytes[offset + 1]) << 8) |
            (UInt32(bytes[offset + 2]) << 16) |
            (UInt32(bytes[offset + 3]) << 24)
    }
}
