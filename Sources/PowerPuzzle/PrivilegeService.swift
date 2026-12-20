import Foundation
import PowerPuzzleCore

struct HelperCallResult: Sendable {
    let ok: Bool
    let message: String?
    let commands: [CommandRecord]
    let sleepDisabled: Bool?
    let version: String?
    let rawError: String?

    var summary: String {
        if let message, !message.isEmpty { return message }
        if let rawError, !rawError.isEmpty { return rawError }
        return ok ? "成功" : "失败"
    }
}

enum PrivilegeStatus: Equatable {
    case checking
    case notInstalled
    case installed
    case needsReinstall
    case failed(String)
}

final class PrivilegeService {
    let helperPath = AppPaths.helperInstallPath
    let sudoPath = "/usr/bin/sudo"
    let osascriptPath = "/usr/bin/osascript"

    private var helperExists: Bool {
        FileManager.default.isExecutableFile(atPath: helperPath)
    }

    // MARK: 检查

    func checkStatus() -> PrivilegeStatus {
        guard helperExists else { return .notInstalled }
        let result = callHelper(HelperRequest(op: .ping))
        guard let version = result.version, result.ok else {
            let text = result.rawError ?? result.message ?? ""
            if text.localizedCaseInsensitiveContains("password") {
                return .notInstalled
            }
            return .notInstalled
        }
        if version != HelperProtocol.version {
            return .needsReinstall
        }
        return .installed
    }

    // MARK: 调用

    func apply(_ settings: PowerSettingsSnapshot) -> HelperCallResult {
        callHelper(HelperRequest(op: .apply, settings: settings))
    }

    func clearSleepDisabled() -> HelperCallResult {
        callHelper(HelperRequest(op: .clearSleepDisabled))
    }

    func sleepNow() -> HelperCallResult {
        callHelper(HelperRequest(op: .sleepNow))
    }

    func setFan(_ command: FanCommand) -> HelperCallResult {
        callHelper(HelperRequest(op: .setFan, fanCommand: command))
    }

    private func callHelper(_ request: HelperRequest) -> HelperCallResult {
        guard helperExists else {
            return HelperCallResult(ok: false, message: "本地权限组件尚未安装", commands: [], sleepDisabled: nil, version: nil, rawError: nil)
        }
        guard let input = try? JSONEncoder().encode(request) else {
            return HelperCallResult(ok: false, message: "无法构造权限组件请求", commands: [], sleepDisabled: nil, version: nil, rawError: nil)
        }

        let process = ProcessRunner.run(sudoPath, arguments: ["-n", helperPath], input: input)
        if let response = try? JSONDecoder().decode(HelperResponse.self, from: Data(process.stdout.utf8)) {
            return HelperCallResult(
                ok: response.ok,
                message: response.message,
                commands: response.commands,
                sleepDisabled: response.sleepDisabled,
                version: response.version,
                rawError: nil
            )
        }

        let stderr = process.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        let stdout = process.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        let detail: String
        if !stderr.isEmpty {
            detail = stderr
        } else if !stdout.isEmpty {
            detail = stdout
        } else {
            detail = "权限组件调用失败（退出码 \(process.exitCode)）"
        }
        return HelperCallResult(ok: false, message: nil, commands: [], sleepDisabled: nil, version: nil, rawError: detail)
    }

    // MARK: 首次安装

    struct InstallOutcome: Sendable {
        let success: Bool
        let message: String
        let debugDetail: String?
    }

    /// 通过一次系统管理员授权安装特权助手和精确 sudoers 白名单。
    /// 之后所有策略切换都通过 `sudo -n` 调用固定助手入口，不再弹密码。
    func installPrivileges() -> InstallOutcome {
        guard let scriptURL = Bundle.main.url(forResource: "install-privilege", withExtension: "sh") else {
            return InstallOutcome(success: false, message: "安装脚本缺失，请重新构建应用", debugDetail: nil)
        }
        let sourceHelperURL = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/powerpuzzle-helper")
        guard FileManager.default.isExecutableFile(atPath: sourceHelperURL.path) else {
            return InstallOutcome(success: false, message: "内置权限组件缺失，请重新构建应用", debugDetail: nil)
        }

        let username = NSUserName()
        let appleScript = """
        on run argv
            do shell script "/bin/bash " & quoted form of (item 1 of argv) & " " & quoted form of (item 2 of argv) & " " & quoted form of (item 3 of argv) with administrator privileges
        end run
        """
        let process = ProcessRunner.run(
            osascriptPath,
            arguments: [
                "-e", appleScript,
                scriptURL.path,
                username,
                sourceHelperURL.path
            ]
        )

        if process.succeeded {
            let status = checkStatus()
            if status == .installed {
                return InstallOutcome(success: true, message: "本地权限组件已安装，后续切换策略不再询问密码", debugDetail: nil)
            }
            return InstallOutcome(success: false, message: "安装脚本已结束，但权限组件自检未通过", debugDetail: process.stderr.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        let detail = process.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        if detail.localizedCaseInsensitiveContains("user canceled") || detail.contains("取消") {
            return InstallOutcome(success: false, message: "已取消管理员授权", debugDetail: detail)
        }
        if detail.localizedCaseInsensitiveContains("not authorized") || detail.localizedCaseInsensitiveContains("authorization") {
            return InstallOutcome(success: false, message: "系统没有授予管理员权限", debugDetail: detail)
        }
        return InstallOutcome(success: false, message: "安装权限组件失败，请重试", debugDetail: detail)
    }
}
