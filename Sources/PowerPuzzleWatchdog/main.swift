import Foundation
import AppKit
import PowerPuzzleCore

/// 独立于主 App 的用户级看门狗。
///
/// 主 App 每 5 秒更新 heartbeat 文件。若 heartbeat 超过 30 秒未更新，
/// 且系统仍处于全局禁用睡眠状态，则通过已经安装的本地特权助手把
/// disablesleep 恢复为 0。看门狗不保存也不执行任意命令，只调用固定助手入口。
final class WatchdogProcess {
    private let heartbeatURL = AppPaths.heartbeatFile
    private let helperPath = AppPaths.helperInstallPath
    private let logger = PowerLogger.shared

    private var startedAt = Date()
    private var ignoreStaleUntil = Date()
    private var systemAsleep = false
    private var handledHeartbeat: Date?
    private var lastAttemptAt: Date?
    private var didLogMissingHelper = false

    func run() -> Never {
        AppPaths.ensureDirectories()
        startedAt = Date()
        // 给登录时同时启动的 App 30 秒时间写出第一份心跳。
        ignoreStaleUntil = startedAt.addingTimeInterval(30)

        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(willSleep), name: NSWorkspace.willSleepNotification, object: nil)
        center.addObserver(self, selector: #selector(didWake), name: NSWorkspace.didWakeNotification, object: nil)

        while true {
            RunLoop.main.run(until: Date().addingTimeInterval(5))
            tick()
        }
    }

    @objc private func willSleep() {
        systemAsleep = true
    }

    @objc private func didWake() {
        systemAsleep = false
        // 系统唤醒后主 App 也需要一点时间恢复心跳，避免把正常睡眠误判为失联。
        ignoreStaleUntil = Date().addingTimeInterval(15)
    }

    private func tick() {
        guard !systemAsleep, Date() >= ignoreStaleUntil else { return }

        let mtime = heartbeatModificationDate()
        let now = Date()
        let stale: Bool
        if let mtime {
            // 24 秒阈值 + 每 5 秒检查一次，保证强杀后约 30 秒内完成恢复。
            stale = now.timeIntervalSince(mtime) > 24
        } else {
            stale = now.timeIntervalSince(startedAt) > 30
        }
        guard stale else {
            handledHeartbeat = nil
            lastAttemptAt = nil
            return
        }

        // 同一段失联只处理一次；失败时最多每 60 秒重试一次。
        if let handledHeartbeat, let mtime, handledHeartbeat == mtime {
            return
        }
        if let lastAttemptAt, now.timeIntervalSince(lastAttemptAt) < 60 {
            return
        }
        lastAttemptAt = now

        guard FileManager.default.isExecutableFile(atPath: helperPath) else {
            if !didLogMissingHelper {
                didLogMissingHelper = true
                _ = logger.log(.error, category: "看门狗", message: "主应用心跳中断，但本地权限组件尚未安装，无法恢复全局禁睡或风扇")
            }
            return
        }

        // 只有在主应用启用了风扇控制时才由看门狗恢复风扇，避免干扰其他风扇工具。
        let settings = try? ConfigStore().load()
        let fanShouldReset = (settings?.fanControl.enabled ?? false) && !(settings?.isPaused ?? false)
        let fanResult = fanShouldReset ? requestFanAutomatic() : nil
        let sleepWasDisabled = PowerSettingsReader.readSleepDisabled() == true
        let sleepResult = sleepWasDisabled ? requestClearSleepDisabled() : nil
        let sleepOK = sleepResult?.ok ?? true
        let fanUnsupported: Bool
        let fanOK: Bool
        if let fanResult {
            fanUnsupported = fanResult.version != nil && fanResult.version != HelperProtocol.version
            fanOK = fanResult.ok || fanUnsupported
        } else {
            fanUnsupported = false
            fanOK = true
        }

        if sleepOK && fanOK {
            handledHeartbeat = mtime
            lastAttemptAt = nil
            if sleepWasDisabled, sleepResult?.ok == true {
                _ = logger.log(.warn, category: "看门狗", message: "检测到主应用心跳中断约 30 秒，已自动恢复全局禁睡为 0")
            }
            if fanResult?.ok == true {
                _ = logger.log(.warn, category: "看门狗", message: "检测到主应用心跳中断约 30 秒，已自动恢复所有风扇为系统自动")
            }
        } else {
            if let sleepResult, !sleepResult.ok {
                _ = logger.log(.error, category: "看门狗", message: "自动恢复全局禁睡失败：\(sleepResult.message ?? "未知错误")")
            }
            if let fanResult, !fanResult.ok, !fanUnsupported {
                _ = logger.log(.error, category: "看门狗", message: "自动恢复风扇系统自动失败：\(fanResult.message ?? "未知错误")")
            }
        }
    }

    private func heartbeatModificationDate() -> Date? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: heartbeatURL.path) else { return nil }
        return attributes[.modificationDate] as? Date
    }

    private func requestFanAutomatic() -> HelperResponse {
        let request = HelperRequest(op: .setFan, fanCommand: .automatic)
        guard let data = try? JSONEncoder().encode(request) else {
            return HelperResponse(ok: false, message: "无法构造看门狗风扇请求")
        }
        let process = ProcessRunner.run(
            "/usr/bin/sudo",
            arguments: ["-n", helperPath],
            input: data
        )
        if let response = try? JSONDecoder().decode(HelperResponse.self, from: Data(process.stdout.utf8)) {
            return response
        }
        let detail = process.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        return HelperResponse(ok: false, message: detail.isEmpty ? "助手调用失败" : detail)
    }

    private func requestClearSleepDisabled() -> HelperResponse {
        let request = HelperRequest(op: .clearSleepDisabled)
        guard let data = try? JSONEncoder().encode(request) else {
            return HelperResponse(ok: false, message: "无法构造看门狗请求")
        }
        let process = ProcessRunner.run(
            "/usr/bin/sudo",
            arguments: ["-n", helperPath],
            input: data
        )
        if let response = try? JSONDecoder().decode(HelperResponse.self, from: Data(process.stdout.utf8)) {
            return response
        }
        let detail = process.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        return HelperResponse(ok: false, message: detail.isEmpty ? "助手调用失败" : detail)
    }
}

let watchdog = WatchdogProcess()
watchdog.run()
