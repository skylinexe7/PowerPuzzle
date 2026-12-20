import Foundation

// MARK: - 特权助手协议

public enum HelperOperation: String, Codable, Sendable {
    case apply
    case clearSleepDisabled
    case sleepNow
    case setFan
    case ping
}

public struct HelperRequest: Codable, Equatable, Sendable {
    public var op: HelperOperation
    public var settings: PowerSettingsSnapshot?
    public var fanCommand: FanCommand?

    public init(
        op: HelperOperation,
        settings: PowerSettingsSnapshot? = nil,
        fanCommand: FanCommand? = nil
    ) {
        self.op = op
        self.settings = settings
        self.fanCommand = fanCommand
    }
}

public struct CommandRecord: Codable, Equatable, Sendable {
    public var command: String
    public var exitCode: Int32
    public var stdout: String?
    public var stderr: String?

    public init(command: String, exitCode: Int32, stdout: String? = nil, stderr: String? = nil) {
        self.command = command
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
    }

    public var succeeded: Bool { exitCode == 0 }
}

public struct HelperResponse: Codable, Equatable, Sendable {
    public var ok: Bool
    public var message: String?
    public var commands: [CommandRecord]
    public var sleepDisabled: Bool?
    public var version: String?

    public init(
        ok: Bool,
        message: String? = nil,
        commands: [CommandRecord] = [],
        sleepDisabled: Bool? = nil,
        version: String? = nil
    ) {
        self.ok = ok
        self.message = message
        self.commands = commands
        self.sleepDisabled = sleepDisabled
        self.version = version
    }
}

public struct PmsetInvocation: Equatable, Sendable {
    public let arguments: [String]

    public init(arguments: [String]) {
        self.arguments = arguments
    }

    public var commandLine: String {
        (["/usr/bin/pmset"] + arguments).joined(separator: " ")
    }
}

public enum HelperValidationError: Error, LocalizedError, Equatable {
    case malformedJSON
    case unknownKey(String)
    case missingKey(String)
    case invalidOperation
    case unexpectedSettings
    case missingSettings
    case invalidValue(String)
    case outOfRange(String)

    public var errorDescription: String? {
        switch self {
        case .malformedJSON:
            return "请求不是有效的 JSON 对象"
        case .unknownKey(let key):
            return "请求包含未知字段：\(key)"
        case .missingKey(let key):
            return "请求缺少字段：\(key)"
        case .invalidOperation:
            return "不支持的请求类型"
        case .unexpectedSettings:
            return "该请求类型不接受电源设置"
        case .missingSettings:
            return "应用策略请求缺少电源设置"
        case .invalidValue(let key):
            return "字段类型无效：\(key)"
        case .outOfRange(let detail):
            return "字段超出允许范围：\(detail)"
        }
    }
}

public enum HelperProtocol {
    public static let version = "3"
    public static let maximumMinutes = 1440

    // MARK: 校验

    /// 解码并严格校验。特权助手与 App 都使用这一份校验逻辑。
    public static func decodeRequest(_ data: Data) throws -> HelperRequest {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw HelperValidationError.malformedJSON
        }

        guard let opString = root["op"] as? String else {
            throw HelperValidationError.missingKey("op")
        }
        guard let op = HelperOperation(rawValue: opString) else {
            throw HelperValidationError.invalidOperation
        }

        let allowedTopKeys: Set<String>
        switch op {
        case .apply: allowedTopKeys = ["op", "settings"]
        case .setFan: allowedTopKeys = ["op", "fanCommand"]
        case .clearSleepDisabled, .sleepNow, .ping: allowedTopKeys = ["op"]
        }
        if let unknown = Set(root.keys).subtracting(allowedTopKeys).first {
            throw HelperValidationError.unknownKey(unknown)
        }

        if op == .apply {
            guard let settingsObject = root["settings"] else {
                throw HelperValidationError.missingSettings
            }
            guard let settings = settingsObject as? [String: Any] else {
                throw HelperValidationError.invalidValue("settings")
            }
            try validateSettingsObject(settings)
        } else if let settings = root["settings"], !(settings is NSNull) {
            throw HelperValidationError.unexpectedSettings
        }

        if op == .setFan {
            guard let fanObject = root["fanCommand"] else {
                throw HelperValidationError.missingKey("fanCommand")
            }
            guard let fanCommand = fanObject as? [String: Any] else {
                throw HelperValidationError.invalidValue("fanCommand")
            }
            try validateFanCommandObject(fanCommand)
        }

        let request: HelperRequest
        do {
            request = try JSONDecoder().decode(HelperRequest.self, from: data)
        } catch {
            throw HelperValidationError.malformedJSON
        }

        guard request.op == op else { throw HelperValidationError.invalidOperation }
        if op == .apply {
            guard let settings = request.settings else {
                throw HelperValidationError.missingSettings
            }
            try validate(settings)
        } else if request.settings != nil {
            throw HelperValidationError.unexpectedSettings
        }
        if op == .setFan {
            guard let command = request.fanCommand else {
                throw HelperValidationError.missingKey("fanCommand")
            }
            try validateFanCommand(command)
        }
        return request
    }

    private static func validateFanCommandObject(_ object: [String: Any]) throws {
        let allowedKeys: Set<String> = ["mode", "speed", "targets"]
        if let unknown = Set(object.keys).subtracting(allowedKeys).first {
            throw HelperValidationError.unknownKey("fanCommand.\(unknown)")
        }
        guard let modeString = object["mode"] as? String,
              let mode = FanCommandMode(rawValue: modeString) else {
            throw HelperValidationError.missingKey("fanCommand.mode")
        }
        switch mode {
        case .automatic:
            if let speed = object["speed"], !(speed is NSNull) {
                throw HelperValidationError.invalidValue("fanCommand.speed")
            }
            if let targets = object["targets"], !(targets is NSNull) {
                throw HelperValidationError.invalidValue("fanCommand.targets")
            }
        case .percent:
            guard let speedValue = object["speed"] as? String,
                  let speed = FanSpeedSetting(rawValue: speedValue),
                  speed.percent != nil else {
                throw HelperValidationError.invalidValue("fanCommand.speed")
            }
            if let targets = object["targets"], !(targets is NSNull) {
                throw HelperValidationError.invalidValue("fanCommand.targets")
            }
        case .custom:
            if let speed = object["speed"], !(speed is NSNull) {
                throw HelperValidationError.invalidValue("fanCommand.speed")
            }
            guard let targets = object["targets"] as? [Any], !targets.isEmpty else {
                throw HelperValidationError.missingKey("fanCommand.targets")
            }
            var seen: Set<Int> = []
            for (offset, item) in targets.enumerated() {
                guard let target = item as? [String: Any] else {
                    throw HelperValidationError.invalidValue("fanCommand.targets[\(offset)]")
                }
                let allowedTargetKeys: Set<String> = ["index", "rpm"]
                if let unknown = Set(target.keys).subtracting(allowedTargetKeys).first {
                    throw HelperValidationError.unknownKey("fanCommand.targets[\(offset)].\(unknown)")
                }
                guard let index = target["index"], isJSONInteger(index) else {
                    throw HelperValidationError.invalidValue("fanCommand.targets[\(offset)].index")
                }
                guard let rpm = target["rpm"], isJSONInteger(rpm) else {
                    throw HelperValidationError.invalidValue("fanCommand.targets[\(offset)].rpm")
                }
                let indexValue = (index as! NSNumber).intValue
                let rpmValue = (rpm as! NSNumber).intValue
                guard (0...64).contains(indexValue) else {
                    throw HelperValidationError.outOfRange("fanCommand.targets[\(offset)].index：\(indexValue)")
                }
                guard (0...20000).contains(rpmValue) else {
                    throw HelperValidationError.outOfRange("fanCommand.targets[\(offset)].rpm：\(rpmValue)")
                }
                guard seen.insert(indexValue).inserted else {
                    throw HelperValidationError.invalidValue("fanCommand.targets 重复风扇 \(indexValue)")
                }
            }
        }
    }

    private static func validateFanCommand(_ command: FanCommand) throws {
        switch command.mode {
        case .automatic:
            guard command.speed == nil, command.targets == nil else {
                throw HelperValidationError.invalidValue("fanCommand")
            }
        case .percent:
            guard let speed = command.speed, speed.percent != nil, command.targets == nil else {
                throw HelperValidationError.invalidValue("fanCommand.speed")
            }
        case .custom:
            guard command.speed == nil,
                  let targets = command.targets,
                  !targets.isEmpty,
                  targets.allSatisfy({ (0...64).contains($0.index) && (0...20000).contains($0.rpm) }),
                  Set(targets.map(\.index)).count == targets.count else {
                throw HelperValidationError.invalidValue("fanCommand.targets")
            }
        }
    }

    private static func validateSettingsObject(_ settings: [String: Any]) throws {
        let allowedSettingsKeys: Set<String> = ["ac", "battery", "sleepDisabled"]
        if let unknown = Set(settings.keys).subtracting(allowedSettingsKeys).first {
            throw HelperValidationError.unknownKey("settings.\(unknown)")
        }
        for key in ["ac", "battery"] {
            guard let sourceObject = settings[key] else {
                throw HelperValidationError.missingKey("settings.\(key)")
            }
            guard let source = sourceObject as? [String: Any] else {
                throw HelperValidationError.invalidValue("settings.\(key)")
            }
            let allowedSourceKeys: Set<String> = ["sleep", "displaySleep", "womp"]
            if let unknown = Set(source.keys).subtracting(allowedSourceKeys).first {
                throw HelperValidationError.unknownKey("settings.\(key).\(unknown)")
            }
            for field in allowedSourceKeys {
                guard let raw = source[field] else {
                    throw HelperValidationError.missingKey("settings.\(key).\(field)")
                }
                guard isJSONInteger(raw) else {
                    throw HelperValidationError.invalidValue("settings.\(key).\(field)")
                }
            }
        }
        guard let rawSleepDisabled = settings["sleepDisabled"] else {
            throw HelperValidationError.missingKey("settings.sleepDisabled")
        }
        guard isJSONBool(rawSleepDisabled) else {
            throw HelperValidationError.invalidValue("settings.sleepDisabled")
        }
    }

    private static func isJSONBool(_ value: Any) -> Bool {
        guard let number = value as? NSNumber else { return false }
        return CFGetTypeID(number) == CFBooleanGetTypeID()
    }

    private static func isJSONInteger(_ value: Any) -> Bool {
        guard let number = value as? NSNumber else { return false }
        if CFGetTypeID(number) == CFBooleanGetTypeID() { return false }
        let double = number.doubleValue
        return double.isFinite && double.rounded() == double
    }

    private static func validate(_ settings: PowerSettingsSnapshot) throws {
        for (label, source) in [("插电", settings.ac), ("电池", settings.battery)] {
            try validate(minutes: source.sleep, label: "\(label)睡眠")
            try validate(minutes: source.displaySleep, label: "\(label)关屏")
            guard (0...1).contains(source.womp) else {
                throw HelperValidationError.outOfRange("\(label)网络唤醒：\(source.womp)")
            }
        }
    }

    private static func validate(minutes: Int, label: String) throws {
        guard (0...maximumMinutes).contains(minutes) else {
            throw HelperValidationError.outOfRange("\(label)：\(minutes)")
        }
    }

    // MARK: pmset 参数生成

    public static func invocations(for request: HelperRequest) throws -> [PmsetInvocation] {
        switch request.op {
        case .ping:
            return []
        case .sleepNow:
            return [PmsetInvocation(arguments: ["sleepnow"])]
        case .clearSleepDisabled:
            return [PmsetInvocation(arguments: ["-a", "disablesleep", "0"])]
        case .setFan:
            guard let command = request.fanCommand else {
                throw HelperValidationError.missingKey("fanCommand")
            }
            try validateFanCommand(command)
            return []
        case .apply:
            guard let settings = request.settings else {
                throw HelperValidationError.missingSettings
            }
            try validate(settings)
            return [
                PmsetInvocation(arguments: [
                    "-c", "sleep", String(settings.ac.sleep),
                    "displaysleep", String(settings.ac.displaySleep),
                    "womp", String(settings.ac.womp)
                ]),
                PmsetInvocation(arguments: [
                    "-b", "sleep", String(settings.battery.sleep),
                    "displaysleep", String(settings.battery.displaySleep),
                    "womp", String(settings.battery.womp)
                ]),
                PmsetInvocation(arguments: [
                    "-a", "disablesleep", settings.sleepDisabled ? "1" : "0"
                ])
            ]
        }
    }
}
