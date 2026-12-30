import Foundation
import IOKit

// MARK: - 风扇控制模型

public enum FanTrigger: String, Codable, CaseIterable, Identifiable, Sendable {
    case alwaysOn
    case c40
    case c50
    case c60
    case c80

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .alwaysOn: return "常开"
        case .c40: return "40°C"
        case .c50: return "50°C"
        case .c60: return "60°C"
        case .c80: return "80°C+"
        }
    }

    public var threshold: Int? {
        switch self {
        case .alwaysOn: return nil
        case .c40: return 40
        case .c50: return 50
        case .c60: return 60
        case .c80: return 80
        }
    }
}

public enum FanSpeedSetting: String, Codable, CaseIterable, Identifiable, Sendable {
    case automatic
    case p25
    case p50
    case p75
    case p100
    case custom
    case curve

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .automatic: return "默认"
        case .p25: return "25%"
        case .p50: return "50%"
        case .p75: return "75%"
        case .p100: return "100%"
        case .custom: return "自定义"
        case .curve: return "曲线"
        }
    }

    /// nil 表示交还系统自动控制或使用每风扇自定义 RPM。
    public var percent: Int? {
        switch self {
        case .automatic, .custom, .curve: return nil
        case .p25: return 25
        case .p50: return 50
        case .p75: return 75
        case .p100: return 100
        }
    }
}

/// 单个风扇的自定义目标转速（RPM）。
public struct FanRPMTarget: Codable, Equatable, Sendable, Identifiable {
    public var index: Int
    public var rpm: Int

    public var id: Int { index }

    public init(index: Int, rpm: Int) {
        self.index = index
        self.rpm = rpm
    }
}

/// 发给特权助手 / 风扇控制器的目标指令。
public enum FanCommandMode: String, Codable, Sendable {
    case automatic
    case percent
    case custom
}

public struct FanCommand: Codable, Equatable, Sendable {
    public var mode: FanCommandMode
    public var speed: FanSpeedSetting?
    public var targets: [FanRPMTarget]?

    public init(mode: FanCommandMode, speed: FanSpeedSetting? = nil, targets: [FanRPMTarget]? = nil) {
        self.mode = mode
        self.speed = speed
        self.targets = targets
    }

    public static let automatic = FanCommand(mode: .automatic)

    public static func percent(_ speed: FanSpeedSetting) -> FanCommand {
        FanCommand(mode: .percent, speed: speed)
    }

    public static func custom(_ targets: [FanRPMTarget]) -> FanCommand {
        FanCommand(mode: .custom, targets: targets)
    }
}

public struct FanControlSettings: Codable, Equatable, Sendable {
    public var enabled: Bool
    public var trigger: FanTrigger
    public var speed: FanSpeedSetting
    /// 每个风扇独立的自定义目标转速；仅在 speed == .custom 时生效。
    public var customRPMs: [FanRPMTarget]
    /// 温度曲线；仅在 speed == .curve 时生效。
    public var curve: FanCurve

    private enum CodingKeys: String, CodingKey {
        case enabled
        case trigger
        case speed
        case customRPMs
        case curve
    }

    public init(
        enabled: Bool = false,
        trigger: FanTrigger = .c60,
        speed: FanSpeedSetting = .automatic,
        customRPMs: [FanRPMTarget] = [],
        curve: FanCurve = FanCurve()
    ) {
        self.enabled = enabled
        self.trigger = trigger
        self.speed = speed
        self.customRPMs = customRPMs
        self.curve = curve
    }

    /// 旧配置没有 customRPMs 字段，必须按空数组兼容解码。
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        trigger = try container.decodeIfPresent(FanTrigger.self, forKey: .trigger) ?? .c60
        speed = try container.decodeIfPresent(FanSpeedSetting.self, forKey: .speed) ?? .automatic
        customRPMs = try container.decodeIfPresent([FanRPMTarget].self, forKey: .customRPMs) ?? []
        curve = try container.decodeIfPresent(FanCurve.self, forKey: .curve) ?? FanCurve()
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(enabled, forKey: .enabled)
        try container.encode(trigger, forKey: .trigger)
        try container.encode(speed, forKey: .speed)
        try container.encode(customRPMs, forKey: .customRPMs)
        try container.encode(curve, forKey: .curve)
    }
}

public enum FanPolicy {
    /// 温度触发回差，避免阈值附近来回切换。
    public static let hysteresisCelsius = 2.0

    public static func desiredSpeed(
        settings: FanControlSettings,
        temperatureCelsius: Double?,
        currentlyForced: Bool,
        paused: Bool
    ) -> FanSpeedSetting {
        guard settings.enabled, !paused else { return .automatic }
        if settings.speed == .curve {
            guard let temperature = temperatureCelsius, temperature.isFinite else { return .automatic }
            return .curve
        }
        if settings.speed == .custom {
            guard !settings.customRPMs.isEmpty else { return .automatic }
        } else {
            guard settings.speed.percent != nil else { return .automatic }
        }

        switch settings.trigger {
        case .alwaysOn:
            return settings.speed
        case .c40, .c50, .c60, .c80:
            guard let threshold = settings.trigger.threshold,
                  let temperature = temperatureCelsius,
                  temperature.isFinite else {
                return .automatic
            }
            let activation = Double(threshold) - (currentlyForced ? hysteresisCelsius : 0)
            return temperature >= activation ? settings.speed : .automatic
        }
    }
}

public enum FanMode: String, Codable, Sendable {
    case automatic
    case manual
}

public struct FanReading: Codable, Equatable, Sendable, Identifiable {
    public var index: Int
    public var actualRPM: Double?
    public var minRPM: Double?
    public var maxRPM: Double?
    public var targetRPM: Double?
    public var mode: FanMode?

    public init(
        index: Int,
        actualRPM: Double? = nil,
        minRPM: Double? = nil,
        maxRPM: Double? = nil,
        targetRPM: Double? = nil,
        mode: FanMode? = nil
    ) {
        self.index = index
        self.actualRPM = actualRPM
        self.minRPM = minRPM
        self.maxRPM = maxRPM
        self.targetRPM = targetRPM
        self.mode = mode
    }

    public var id: Int { index }

    public var displayName: String { "风扇 \(index + 1)" }

    public var actualDisplay: String {
        guard let actualRPM, actualRPM.isFinite else { return "— RPM" }
        return "\(Int(actualRPM.rounded())) RPM"
    }

    public var rangeDisplay: String {
        guard let minRPM, let maxRPM, minRPM.isFinite, maxRPM.isFinite else { return "—" }
        return "\(Int(minRPM.rounded()))–\(Int(maxRPM.rounded())) RPM"
    }
}

public struct FanTelemetrySnapshot: Equatable, Sendable {
    public var timestamp: Date
    public var temperatureCelsius: Double?
    public var sensorReadings: [String: Double]
    public var fans: [FanReading]
    public var source: String

    public init(
        timestamp: Date = Date(),
        temperatureCelsius: Double? = nil,
        sensorReadings: [String: Double] = [:],
        fans: [FanReading] = [],
        source: String = "未检测到 SMC"
    ) {
        self.timestamp = timestamp
        self.temperatureCelsius = temperatureCelsius
        self.sensorReadings = sensorReadings
        self.fans = fans
        self.source = source
    }
}

public struct FanApplyResult: Equatable, Sendable {
    public var fanCount: Int
    public var speed: FanSpeedSetting
    public var targetsRPM: [Double]
    public var message: String

    public init(fanCount: Int, speed: FanSpeedSetting, targetsRPM: [Double], message: String) {
        self.fanCount = fanCount
        self.speed = speed
        self.targetsRPM = targetsRPM
        self.message = message
    }
}

public enum FanControllerError: Error, LocalizedError, Equatable {
    case smcUnavailable
    case noFans
    case unsupportedMode
    case invalidFanRange(String)
    case missingCustomTarget(Int)
    case invalidCustomTargets
    case writeFailed(String)
    case verificationFailed(String)

    public var errorDescription: String? {
        switch self {
        case .smcUnavailable: return "无法连接 AppleSMC"
        case .noFans: return "本机未检测到可控风扇"
        case .unsupportedMode: return "本机风扇不支持 F0Md / FS! 控制键"
        case .invalidFanRange(let detail): return "风扇转速范围无效：\(detail)"
        case .missingCustomTarget(let index): return "缺少风扇 \(index + 1) 的自定义转速"
        case .invalidCustomTargets: return "自定义风扇转速列表无效"
        case .writeFailed(let detail): return "SMC 写入失败：\(detail)"
        case .verificationFailed(let detail): return "风扇状态校验失败：\(detail)"
        }
    }
}

// MARK: - 只读遥测

public final class FanTelemetryReader {
    private let device: FanSMCDevice?

    public init() {
        self.device = FanSMCDevice()
    }

    public func read() -> FanTelemetrySnapshot {
        guard let device, device.isOpen else {
            return FanTelemetrySnapshot(source: "未检测到 SMC")
        }

        var snapshot = FanTelemetrySnapshot(source: "SMC 本机实测")
        let sensorKeys = ["TC0F", "TC0P", "TG0D", "TG0P", "TB0T"]
        var readings: [String: Double] = [:]
        for key in sensorKeys {
            if let value = device.read(key), value.isFinite, value > 1, value < 120 {
                readings[key] = value
            }
        }
        snapshot.sensorReadings = readings
        snapshot.temperatureCelsius = readings.values.max()

        let count = device.fanCount()
        snapshot.fans = (0..<count).compactMap { device.fanReading(index: $0) }
        return snapshot
    }
}

// MARK: - 写入控制

public final class FanController {
    private let device: FanSMCDevice

    public init?() {
        guard let device = FanSMCDevice(), device.isOpen else { return nil }
        self.device = device
    }

    public func apply(_ command: FanCommand) throws -> FanApplyResult {
        switch command.mode {
        case .automatic:
            return try apply(FanSpeedSetting.automatic)
        case .percent:
            guard let speed = command.speed, speed.percent != nil else {
                throw FanControllerError.invalidCustomTargets
            }
            return try apply(speed)
        case .custom:
            guard let targets = command.targets, !targets.isEmpty else {
                throw FanControllerError.invalidCustomTargets
            }
            return try applyCustom(targets)
        }
    }

    public func apply(_ speed: FanSpeedSetting) throws -> FanApplyResult {
        let count = device.fanCount()
        guard count > 0 else { throw FanControllerError.noFans }

        if speed == .automatic {
            for index in 0..<count {
                do {
                    try setMode(index: index, manual: false)
                } catch {
                    throw FanControllerError.writeFailed("风扇 \(index + 1) 恢复自动失败：\(error.localizedDescription)")
                }
            }
            Thread.sleep(forTimeInterval: 0.45)
            for index in 0..<count {
                if device.fanMode(index: index) == .manual {
                    throw FanControllerError.verificationFailed("风扇 \(index + 1) 仍处于手动模式")
                }
            }
            return FanApplyResult(
                fanCount: count,
                speed: .automatic,
                targetsRPM: [],
                message: "所有 \(count) 个风扇已恢复系统自动"
            )
        }

        guard let percent = speed.percent else { throw FanControllerError.unsupportedMode }
        var targets: [Double] = []

        for index in 0..<count {
            guard let minimum = device.read("F\(index)Mn"),
                  let maximum = device.read("F\(index)Mx"),
                  minimum.isFinite, maximum.isFinite,
                  minimum > 0, maximum > minimum else {
                restoreAutomaticQuietly(count: count)
                throw FanControllerError.invalidFanRange("风扇 \(index + 1) 的最小/最大转速无法读取")
            }
            let target = minimum + (maximum - minimum) * Double(percent) / 100.0
            targets.append(target)
            do {
                try setMode(index: index, manual: true)
                guard device.writeValue("F\(index)Tg", target) else {
                    restoreAutomaticQuietly(count: count)
                    throw FanControllerError.writeFailed("风扇 \(index + 1) 目标转速写入失败")
                }
            } catch let error as FanControllerError {
                throw error
            } catch {
                restoreAutomaticQuietly(count: count)
                throw FanControllerError.writeFailed("风扇 \(index + 1) 控制键写入失败：\(error.localizedDescription)")
            }
        }

        Thread.sleep(forTimeInterval: 0.45)
        for index in 0..<count {
            guard device.fanMode(index: index) == .manual else {
                restoreAutomaticQuietly(count: count)
                throw FanControllerError.verificationFailed("风扇 \(index + 1) 未进入手动模式")
            }
        }

        return FanApplyResult(
            fanCount: count,
            speed: speed,
            targetsRPM: targets,
            message: "所有 \(count) 个风扇已同步到 \(speed.title)"
        )
    }

    private func applyCustom(_ targets: [FanRPMTarget]) throws -> FanApplyResult {
        let count = device.fanCount()
        guard count > 0 else { throw FanControllerError.noFans }

        var requested: [Int: Int] = [:]
        for target in targets {
            guard target.index >= 0, target.index < count, requested[target.index] == nil else {
                throw FanControllerError.invalidCustomTargets
            }
            requested[target.index] = target.rpm
        }

        var applied: [Double] = []
        for index in 0..<count {
            guard let rpm = requested[index] else {
                throw FanControllerError.missingCustomTarget(index)
            }
            guard let minimum = device.read("F\(index)Mn"),
                  let maximum = device.read("F\(index)Mx"),
                  minimum.isFinite, maximum.isFinite,
                  minimum > 0, maximum > minimum else {
                restoreAutomaticQuietly(count: count)
                throw FanControllerError.invalidFanRange("风扇 \(index + 1) 的最小/最大转速无法读取")
            }
            let target = Swift.max(minimum, Swift.min(Double(rpm), maximum))
            applied.append(target)
            do {
                try setMode(index: index, manual: true)
                guard device.writeValue("F\(index)Tg", target) else {
                    restoreAutomaticQuietly(count: count)
                    throw FanControllerError.writeFailed("风扇 \(index + 1) 自定义转速写入失败")
                }
            } catch let error as FanControllerError {
                throw error
            } catch {
                restoreAutomaticQuietly(count: count)
                throw FanControllerError.writeFailed("风扇 \(index + 1) 控制键写入失败：\(error.localizedDescription)")
            }
        }

        Thread.sleep(forTimeInterval: 0.45)
        for index in 0..<count {
            guard device.fanMode(index: index) == .manual else {
                restoreAutomaticQuietly(count: count)
                throw FanControllerError.verificationFailed("风扇 \(index + 1) 未进入手动模式")
            }
        }

        return FanApplyResult(
            fanCount: count,
            speed: .custom,
            targetsRPM: applied,
            message: "所有 \(count) 个风扇已按各自自定义转速设置"
        )
    }

    private func setMode(index: Int, manual: Bool) throws {
        if device.read("F\(index)Md") != nil {
            guard device.writeValue("F\(index)Md", manual ? 1 : 0) else {
                throw FanControllerError.writeFailed("F\(index)Md")
            }
            return
        }
        // 较老的 Intel 机型用 FS! 的位掩码表示手动模式。
        guard let raw = device.read("FS! "), raw.isFinite else {
            throw FanControllerError.unsupportedMode
        }
        var bits = UInt16(clamping: Int(raw.rounded()))
        let mask = UInt16(1 << index)
        if manual { bits |= mask } else { bits &= ~mask }
        guard device.writeValue("FS! ", Double(bits)) else {
            throw FanControllerError.writeFailed("FS!")
        }
    }

    private func restoreAutomaticQuietly(count: Int) {
        for index in 0..<count {
            _ = try? setMode(index: index, manual: false)
        }
    }
}

// MARK: - 诊断探针

/// 只读诊断：用于确认本机 SMC 是否暴露特定功率键。不参与正常控制流程。
public enum SMCKeyProbe {
    public static func read(_ keys: [String]) -> [String: Double] {
        guard let device = FanSMCDevice() else { return [:] }
        var result: [String: Double] = [:]
        for key in keys {
            if let value = device.read(key) {
                result[key] = value
            }
        }
        return result
    }
}

// MARK: - AppleSMC 访问

private final class FanSMCDevice {
    private var connection: io_connect_t = 0
    private var metadata: [UInt32: KeyInfo] = [:]

    private struct KeyInfo {
        let size: UInt32
        let type: UInt32
        let attributes: UInt8
    }

    var isOpen: Bool { connection != 0 }

    init?() {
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
        guard connection != 0 else { return nil }
    }

    deinit {
        if connection != 0 { IOServiceClose(connection) }
    }

    func read(_ key: String) -> Double? {
        guard let info = info(key), let bytes = readBytes(key, info: info) else { return nil }
        return Self.decode(type: info.type, bytes: bytes, size: info.size)
    }

    func writeValue(_ key: String, _ value: Double) -> Bool {
        guard let info = info(key) else { return false }
        guard let bytes = Self.encode(value: value, type: info.type, size: info.size) else { return false }
        return writeBytes(key, info: info, bytes: bytes)
    }

    func fanCount() -> Int {
        if let raw = read("FNum"), raw.isFinite, raw >= 0, raw <= 12 {
            return Int(raw.rounded())
        }
        // 兜底：扫描 F0Ac、F1Ac ... 直到遇到不存在的键。
        var count = 0
        for index in 0..<12 {
            guard read("F\(index)Ac") != nil else { break }
            count += 1
        }
        return count
    }

    func fanReading(index: Int) -> FanReading? {
        let actual = read("F\(index)Ac")
        if actual == nil, read("F\(index)Mn") == nil, read("F\(index)Mx") == nil {
            return nil
        }
        return FanReading(
            index: index,
            actualRPM: actual,
            minRPM: read("F\(index)Mn"),
            maxRPM: read("F\(index)Mx"),
            targetRPM: read("F\(index)Tg"),
            mode: fanMode(index: index)
        )
    }

    func fanMode(index: Int) -> FanMode? {
        if let raw = read("F\(index)Md") {
            return raw > 0.5 ? .manual : .automatic
        }
        if let raw = read("FS! ") {
            let bits = UInt16(clamping: Int(raw.rounded()))
            return (bits & UInt16(1 << index)) != 0 ? .manual : .automatic
        }
        return nil
    }

    // MARK: 底层读写

    private func info(_ key: String) -> KeyInfo? {
        guard connection != 0 else { return nil }
        let code = Self.fourCC(key)
        if let cached = metadata[code] { return cached }
        guard let queried = query(code) else { return nil }
        metadata[code] = queried
        return queried
    }

    private func query(_ code: UInt32) -> KeyInfo? {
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
        return KeyInfo(
            size: size,
            type: Self.readUInt32LE(response, 32),
            attributes: response[36]
        )
    }

    private func readBytes(_ key: String, info: KeyInfo) -> [UInt8]? {
        var request = [UInt8](repeating: 0, count: 80)
        Self.writeUInt32LE(&request, 0, Self.fourCC(key))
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
        return Array(response[48..<80])
    }

    private func writeBytes(_ key: String, info: KeyInfo, bytes: [UInt8]) -> Bool {
        guard connection != 0, bytes.count == Int(info.size), bytes.count <= 32 else { return false }
        var request = [UInt8](repeating: 0, count: 80)
        Self.writeUInt32LE(&request, 0, Self.fourCC(key))
        Self.writeUInt32LE(&request, 28, info.size)
        request[42] = 6
        for (offset, byte) in bytes.enumerated() {
            request[48 + offset] = byte
        }
        var response = [UInt8](repeating: 0, count: 80)
        var responseSize = 80
        let result: kern_return_t = request.withUnsafeBytes { inputPointer in
            response.withUnsafeMutableBytes { outputPointer in
                IOConnectCallStructMethod(connection, 2, inputPointer.baseAddress, 80, outputPointer.baseAddress, &responseSize)
            }
        }
        return result == KERN_SUCCESS && responseSize == 80 && response[40] == 0
    }

    // MARK: 编解码

    private static func encode(value: Double, type: UInt32, size: UInt32) -> [UInt8]? {
        guard value.isFinite else { return nil }
        if type == fourCC("flt "), size == 4 {
            let raw = Float(value).bitPattern
            return [
                UInt8(raw & 0xff),
                UInt8((raw >> 8) & 0xff),
                UInt8((raw >> 16) & 0xff),
                UInt8((raw >> 24) & 0xff)
            ]
        }
        if type == fourCC("fpe2"), size == 2 {
            let raw = UInt16(clamping: Int((value * 4).rounded()))
            return [UInt8((raw >> 8) & 0xff), UInt8(raw & 0xff)]
        }
        if type == fourCC("ui8 "), size == 1 {
            return [UInt8(clamping: Int(value.rounded()))]
        }
        if type == fourCC("ui16"), size == 2 {
            let raw = UInt16(clamping: Int(value.rounded()))
            return [UInt8((raw >> 8) & 0xff), UInt8(raw & 0xff)]
        }
        return nil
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
        if type == fourCC("ui8 "), size == 1 {
            return Double(bytes[0])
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
