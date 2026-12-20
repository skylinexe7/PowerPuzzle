import Foundation

// MARK: - 子进程

public struct ProcessResult: Equatable, Sendable {
    public let exitCode: Int32
    public let stdout: String
    public let stderr: String

    public var succeeded: Bool { exitCode == 0 }
}

public enum ProcessRunner {
    public static func run(
        _ executable: String,
        arguments: [String],
        input: Data? = nil
    ) -> ProcessResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments

        let stdinPipe = Pipe()
        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardInput = stdinPipe
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        do {
            try process.run()
        } catch {
            return ProcessResult(exitCode: -1, stdout: "", stderr: "无法启动进程：\(error.localizedDescription)")
        }

        if let input {
            stdinPipe.fileHandleForWriting.write(input)
        }
        stdinPipe.fileHandleForWriting.closeFile()

        let stdoutData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
        let stderrData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        return ProcessResult(
            exitCode: process.terminationStatus,
            stdout: String(data: stdoutData, encoding: .utf8) ?? "",
            stderr: String(data: stderrData, encoding: .utf8) ?? ""
        )
    }
}

// MARK: - pmset 读取与解析

public struct CustomPowerSettings: Equatable, Sendable {
    public var ac: SourceSettings
    public var battery: SourceSettings

    public init(ac: SourceSettings, battery: SourceSettings) {
        self.ac = ac
        self.battery = battery
    }
}

public enum PowerSettingsParser {
    /// 解析 `pmset -g custom`。
    public static func parseCustom(_ output: String) -> CustomPowerSettings? {
        enum Section { case unknown, ac, battery }

        var section: Section = .unknown
        var acValues: [String: Int] = [:]
        var batteryValues: [String: Int] = [:]

        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }

            let lower = line.lowercased()
            if lower == "ac power:" || lower == "ac power" {
                section = .ac
                continue
            }
            if lower == "battery power:" || lower == "battery power" {
                section = .battery
                continue
            }
            if line.hasSuffix(":") { continue }

            let parts = line.split(whereSeparator: \.isWhitespace)
            guard parts.count >= 2, let value = Int(parts[1]) else { continue }
            let key = String(parts[0]).lowercased()
            guard key == "sleep" || key == "displaysleep" || key == "womp" else { continue }
            switch section {
            case .ac:
                acValues[key] = value
            case .battery:
                batteryValues[key] = value
            case .unknown:
                break
            }
        }

        guard
            let acSleep = acValues["sleep"],
            let acDisplay = acValues["displaysleep"],
            let acWomp = acValues["womp"],
            let batterySleep = batteryValues["sleep"],
            let batteryDisplay = batteryValues["displaysleep"],
            let batteryWomp = batteryValues["womp"]
        else {
            return nil
        }

        return CustomPowerSettings(
            ac: SourceSettings(sleep: acSleep, displaySleep: acDisplay, womp: acWomp),
            battery: SourceSettings(sleep: batterySleep, displaySleep: batteryDisplay, womp: batteryWomp)
        )
    }

    /// 解析 `pmset -g` 中的 SleepDisabled。未出现时按 0 处理。
    public static func parseSleepDisabled(_ output: String) -> Bool {
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let parts = rawLine.split(whereSeparator: \.isWhitespace)
            guard parts.first?.lowercased() == "sleepdisabled" else { continue }
            guard parts.count >= 2 else { return false }
            return parts[1] == "1"
        }
        return false
    }
}

public enum PowerSettingsReader {
    public static let pmsetPath = "/usr/bin/pmset"

    public static func readCustom() -> CustomPowerSettings? {
        let result = ProcessRunner.run(pmsetPath, arguments: ["-g", "custom"])
        guard result.succeeded else { return nil }
        return PowerSettingsParser.parseCustom(result.stdout)
    }

    public static func readLive() -> String? {
        let result = ProcessRunner.run(pmsetPath, arguments: ["-g"])
        guard result.succeeded else { return nil }
        return result.stdout
    }

    public static func readSleepDisabled() -> Bool? {
        guard let live = readLive() else { return nil }
        return PowerSettingsParser.parseSleepDisabled(live)
    }
}
