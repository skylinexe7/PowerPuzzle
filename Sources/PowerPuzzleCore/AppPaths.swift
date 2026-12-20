import Foundation

public enum AppPaths {
    /// 仅用于自动化验收时隔离配置；正常启动不设置该变量。
    /// 正式环境固定为 ~/Library/Application Support/PowerPuzzle。
    public static var dataDirectory: URL {
        if let override = ProcessInfo.processInfo.environment["POWERPUZZLE_DATA_DIR"], !override.isEmpty {
            return URL(fileURLWithPath: override, isDirectory: true)
        }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
        return base.appendingPathComponent("PowerPuzzle", isDirectory: true)
    }

    public static var configFile: URL {
        dataDirectory.appendingPathComponent("config.json")
    }

    public static var logsDirectory: URL {
        dataDirectory.appendingPathComponent("Logs", isDirectory: true)
    }

    public static var heartbeatFile: URL {
        dataDirectory.appendingPathComponent("heartbeat")
    }

    public static var launchAgentsDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents", isDirectory: true)
    }

    public static var helperInstallPath: String {
        "/Library/PrivilegedHelperTools/com.powerpuzzle.helper"
    }

    public static var sudoersPath: String {
        "/etc/sudoers.d/powerpuzzle"
    }

    public static func ensureDirectories() {
        let fm = FileManager.default
        for directory in [dataDirectory, logsDirectory] {
            try? fm.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        }
    }
}
