import Foundation
import PowerPuzzleCore

final class AgentService {
    static let mainLabel = "com.powerpuzzle.app.launch"
    static let watchdogLabel = "com.powerpuzzle.watchdog"

    private let fm = FileManager.default

    private var disabledForTesting: Bool {
        if ProcessInfo.processInfo.environment["POWERPUZZLE_NO_AGENTS"] == "1" { return true }
        return CommandLine.arguments.contains("--no-agents")
    }

    private var launchAgentsDirectory: URL {
        AppPaths.launchAgentsDirectory
    }

    private var mainPlistURL: URL {
        launchAgentsDirectory.appendingPathComponent("\(Self.mainLabel).plist")
    }

    private var watchdogPlistURL: URL {
        launchAgentsDirectory.appendingPathComponent("\(Self.watchdogLabel).plist")
    }

    private var appExecutable: String {
        Bundle.main.executableURL?.path ?? CommandLine.arguments[0]
    }

    private var watchdogExecutable: String {
        Bundle.main.bundleURL
            .appendingPathComponent("Contents/Helpers/PowerPuzzleWatchdog")
            .path
    }

    /// 返回需要记录到日志的消息（失败与测试禁用提示）。
    @discardableResult
    func sync(launchAtLogin: Bool, helperAvailable: Bool) -> [String] {
        if disabledForTesting {
            return []
        }
        var messages: [String] = []

        // 登录自启：只写/删 LaunchAgent 文件。不在运行中 bootstrap 自己，
        // 避免当前 App 被再次拉起或退出时丢失恢复系统默认的机会。
        do {
            try fm.createDirectory(at: launchAgentsDirectory, withIntermediateDirectories: true)
            if launchAtLogin {
                let content = mainAgentPlist()
                let changed = try writeIfChanged(content, to: mainPlistURL, permissions: 0o644)
                if changed {
                    messages.append("已更新登录自启配置")
                }
            } else if fm.fileExists(atPath: mainPlistURL.path) {
                try fm.removeItem(at: mainPlistURL)
                messages.append("已关闭登录自启")
            }
        } catch {
            messages.append("登录自启配置失败：\(error.localizedDescription)")
        }

        // 看门狗独立于登录自启，只要特权助手存在就保持运行。
        do {
            if helperAvailable, fm.isExecutableFile(atPath: watchdogExecutable) {
                let content = watchdogAgentPlist()
                let changed = try writeIfChanged(content, to: watchdogPlistURL, permissions: 0o644)
                let loaded = isJobLoaded(Self.watchdogLabel)
                if changed || !loaded {
                    reloadJob(Self.watchdogLabel, plistURL: watchdogPlistURL)
                }
            } else {
                bootout(Self.watchdogLabel)
                if fm.fileExists(atPath: watchdogPlistURL.path) {
                    try fm.removeItem(at: watchdogPlistURL)
                }
            }
        } catch {
            messages.append("崩溃兜底看门狗配置失败：\(error.localizedDescription)")
        }

        return messages
    }

    // MARK: plist

    private func mainAgentPlist() -> Data {
        let logDirectory = AppPaths.logsDirectory.path
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>Label</key>
            <string>\(Self.mainLabel)</string>
            <key>ProgramArguments</key>
            <array>
                <string>\(escape(appExecutable))</string>
                <string>--background</string>
            </array>
            <key>RunAtLoad</key>
            <true/>
            <key>LimitLoadToSessionType</key>
            <string>Aqua</string>
            <key>ProcessType</key>
            <string>Interactive</string>
            <key>StandardOutPath</key>
            <string>\(escape(logDirectory + "/launchagent.out.log"))</string>
            <key>StandardErrorPath</key>
            <string>\(escape(logDirectory + "/launchagent.err.log"))</string>
        </dict>
        </plist>
        """
        return Data(xml.utf8)
    }

    private func watchdogAgentPlist() -> Data {
        let logDirectory = AppPaths.logsDirectory.path
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>Label</key>
            <string>\(Self.watchdogLabel)</string>
            <key>ProgramArguments</key>
            <array>
                <string>\(escape(watchdogExecutable))</string>
            </array>
            <key>RunAtLoad</key>
            <true/>
            <key>KeepAlive</key>
            <true/>
            <key>LimitLoadToSessionType</key>
            <string>Aqua</string>
            <key>ProcessType</key>
            <string>Background</string>
            <key>Nice</key>
            <integer>10</integer>
            <key>StandardOutPath</key>
            <string>\(escape(logDirectory + "/watchdog.out.log"))</string>
            <key>StandardErrorPath</key>
            <string>\(escape(logDirectory + "/watchdog.err.log"))</string>
        </dict>
        </plist>
        """
        return Data(xml.utf8)
    }

    private func escape(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }

    private func writeIfChanged(_ data: Data, to url: URL, permissions: Int) throws -> Bool {
        if let existing = try? Data(contentsOf: url), existing == data {
            return false
        }
        try data.write(to: url, options: .atomic)
        try? fm.setAttributes([.posixPermissions: permissions], ofItemAtPath: url.path)
        return true
    }

    // MARK: launchctl

    private func jobTarget(_ label: String) -> String {
        "gui/\(getuid())/\(label)"
    }

    private func isJobLoaded(_ label: String) -> Bool {
        ProcessRunner.run("/bin/launchctl", arguments: ["print", jobTarget(label)]).succeeded
    }

    private func bootout(_ label: String) {
        _ = ProcessRunner.run("/bin/launchctl", arguments: ["bootout", jobTarget(label)])
    }

    private func reloadJob(_ label: String, plistURL: URL) {
        bootout(label)
        let result = ProcessRunner.run("/bin/launchctl", arguments: ["bootstrap", "gui/\(getuid())", plistURL.path])
        if !result.succeeded {
            // 刚 bootout 的服务偶尔需要几毫秒才完全卸载，重试一次。
            usleep(150_000)
            _ = ProcessRunner.run("/bin/launchctl", arguments: ["bootstrap", "gui/\(getuid())", plistURL.path])
        }
    }
}
