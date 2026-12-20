import Foundation
import PowerPuzzleCore
import Darwin

func emit(_ response: HelperResponse) -> Never {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.withoutEscapingSlashes]
    if let data = try? encoder.encode(response) {
        FileHandle.standardOutput.write(data)
        FileHandle.standardOutput.write(Data("\n".utf8))
    }
    exit(response.ok ? 0 : 1)
}

func runPmset(_ invocation: PmsetInvocation) -> CommandRecord {
    let result = ProcessRunner.run(
        PowerSettingsReader.pmsetPath,
        arguments: invocation.arguments
    )
    return CommandRecord(
        command: invocation.commandLine,
        exitCode: result.exitCode,
        stdout: result.stdout.trimmingCharacters(in: .whitespacesAndNewlines),
        stderr: result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
    )
}

func commandFailureMessage(_ commands: [CommandRecord]) -> String {
    if let failed = commands.first(where: { !$0.succeeded }) {
        let detail = failed.stderr?.isEmpty == false ? failed.stderr! : "退出码 \(failed.exitCode)"
        return "电源设置命令执行失败：\(detail)"
    }
    return "电源设置命令执行失败"
}

func verify(_ desired: PowerSettingsSnapshot) -> String? {
    guard let custom = PowerSettingsReader.readCustom() else {
        return "写入后无法读取系统电源设置，校验失败"
    }
    guard let sleepDisabled = PowerSettingsReader.readSleepDisabled() else {
        return "写入后无法读取全局禁睡状态，校验失败"
    }

    func mismatch(_ source: SourceSettings, _ expected: SourceSettings, label: String) -> String? {
        if source.sleep != expected.sleep {
            return "\(label)睡眠时间校验不一致（期望 \(expected.sleep)，实际 \(source.sleep)）"
        }
        if source.displaySleep != expected.displaySleep {
            return "\(label)关屏时间校验不一致（期望 \(expected.displaySleep)，实际 \(source.displaySleep)）"
        }
        if source.womp != expected.womp {
            return "\(label)网络唤醒校验不一致（期望 \(expected.womp)，实际 \(source.womp)）"
        }
        return nil
    }

    if let message = mismatch(custom.ac, desired.ac, label: "插电") { return message }
    if let message = mismatch(custom.battery, desired.battery, label: "电池") { return message }
    if sleepDisabled != desired.sleepDisabled {
        return "全局禁睡状态校验不一致（期望 \(desired.sleepDisabled ? "开" : "关")，实际 \(sleepDisabled ? "开" : "关")）"
    }
    return nil
}

func handle(_ data: Data) -> HelperResponse {
    do {
        let request = try HelperProtocol.decodeRequest(data)
        switch request.op {
        case .ping:
            return HelperResponse(ok: true, message: "本地权限组件可用", commands: [], sleepDisabled: PowerSettingsReader.readSleepDisabled(), version: HelperProtocol.version)

        case .apply:
            guard let desired = request.settings else {
                return HelperResponse(ok: false, message: "缺少电源策略", version: HelperProtocol.version)
            }
            let invocations = try HelperProtocol.invocations(for: request)
            var commands: [CommandRecord] = []
            for invocation in invocations {
                let record = runPmset(invocation)
                commands.append(record)
                if !record.succeeded {
                    return HelperResponse(
                        ok: false,
                        message: commandFailureMessage(commands),
                        commands: commands,
                        sleepDisabled: PowerSettingsReader.readSleepDisabled(),
                        version: HelperProtocol.version
                    )
                }
            }
            if let problem = verify(desired) {
                return HelperResponse(
                    ok: false,
                    message: problem,
                    commands: commands,
                    sleepDisabled: PowerSettingsReader.readSleepDisabled(),
                    version: HelperProtocol.version
                )
            }
            return HelperResponse(
                ok: true,
                message: "电源策略已写入并校验通过",
                commands: commands,
                sleepDisabled: desired.sleepDisabled,
                version: HelperProtocol.version
            )

        case .clearSleepDisabled:
            let invocation = PmsetInvocation(arguments: ["-a", "disablesleep", "0"])
            let record = runPmset(invocation)
            guard record.succeeded else {
                return HelperResponse(ok: false, message: commandFailureMessage([record]), commands: [record], version: HelperProtocol.version)
            }
            let stillDisabled = PowerSettingsReader.readSleepDisabled() ?? true
            if stillDisabled {
                return HelperResponse(ok: false, message: "清除全局禁睡后校验仍为开启", commands: [record], sleepDisabled: true, version: HelperProtocol.version)
            }
            return HelperResponse(ok: true, message: "已恢复允许系统睡眠", commands: [record], sleepDisabled: false, version: HelperProtocol.version)

        case .sleepNow:
            let invocation = PmsetInvocation(arguments: ["sleepnow"])
            let record = runPmset(invocation)
            return HelperResponse(
                ok: record.succeeded,
                message: record.succeeded ? "已请求立即睡眠" : commandFailureMessage([record]),
                commands: [record],
                version: HelperProtocol.version
            )

        case .setFan:
            guard let command = request.fanCommand else {
                return HelperResponse(ok: false, message: "缺少风扇转速指令", version: HelperProtocol.version)
            }
            guard let controller = FanController() else {
                return HelperResponse(ok: false, message: "无法连接 AppleSMC", version: HelperProtocol.version)
            }
            do {
                let result = try controller.apply(command)
                return HelperResponse(
                    ok: true,
                    message: result.message,
                    commands: [],
                    version: HelperProtocol.version
                )
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                return HelperResponse(ok: false, message: message, commands: [], version: HelperProtocol.version)
            }
        }
    } catch {
        let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        return HelperResponse(ok: false, message: message, commands: [], version: HelperProtocol.version)
    }
}

let input = FileHandle.standardInput.readDataToEndOfFile()
let response = handle(input)
emit(response)
