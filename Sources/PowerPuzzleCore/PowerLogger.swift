import Foundation
import Darwin

public enum LogLevel: String, Codable, Sendable {
    case info = "INFO"
    case warn = "WARN"
    case error = "ERROR"
    case debug = "DEBUG"
}

public struct LogEntry: Identifiable, Equatable, Sendable {
    public let id = UUID()
    public let date: Date
    public let level: LogLevel
    public let category: String
    public let message: String
    public let raw: String

    public init(date: Date, level: LogLevel, category: String, message: String, raw: String) {
        self.date = date
        self.level = level
        self.category = category
        self.message = message
        self.raw = raw
    }
}

/// 日志按天写入单独文件，最多保留 7 个自然日。
/// 使用 POSIX O_APPEND 写入，看门狗与 App 可同时追加而不互相截断。
public final class PowerLogger {
    public static let shared = PowerLogger()

    public let directory: URL
    private let queue = DispatchQueue(label: "com.powerpuzzle.logger")
    private let dayFormatter: DateFormatter
    private let timestampFormatter: DateFormatter
    private let filePrefix = "powerpuzzle-"
    private var lastDayString: String?

    public init(directory: URL = AppPaths.logsDirectory) {
        self.directory = directory
        let dayFormatter = DateFormatter()
        dayFormatter.locale = Locale(identifier: "en_US_POSIX")
        dayFormatter.calendar = Calendar(identifier: .gregorian)
        dayFormatter.dateFormat = "yyyy-MM-dd"
        self.dayFormatter = dayFormatter

        let timestampFormatter = DateFormatter()
        timestampFormatter.locale = Locale(identifier: "en_US_POSIX")
        timestampFormatter.calendar = Calendar(identifier: .gregorian)
        timestampFormatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        self.timestampFormatter = timestampFormatter

        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }

    public func log(_ level: LogLevel, category: String, message: String, date: Date = Date()) -> LogEntry {
        queue.sync {
            let flattened = message
                .replacingOccurrences(of: "\r\n", with: " ⏎ ")
                .replacingOccurrences(of: "\n", with: " ⏎ ")
                .replacingOccurrences(of: "\r", with: " ⏎ ")
            let timestamp = timestampFormatter.string(from: date)
            let raw = "\(timestamp) [\(level.rawValue)] [\(category)] \(flattened)"
            ensureDirectory()
            let day = dayFormatter.string(from: date)
            if lastDayString != day {
                lastDayString = day
                pruneLocked(now: date)
            }
            appendLocked(raw + "\n", day: day)
            return LogEntry(date: date, level: level, category: category, message: flattened, raw: raw)
        }
    }

    public func recentEntries(limit: Int = 500, days: Int = 7) -> [LogEntry] {
        queue.sync {
            ensureDirectory()
            let files = logFiles()
            let cutoff = Calendar.current.startOfDay(for: Date()).addingTimeInterval(-Double(max(1, days) - 1) * 86_400)
            var entries: [LogEntry] = []
            for file in files {
                let fileDay = day(from: file.lastPathComponent) ?? fileDate(file)
                guard fileDay >= cutoff else { continue }
                guard let text = try? String(contentsOf: file, encoding: .utf8) else { continue }
                for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
                    entries.append(parse(line: String(line), fallbackDate: fileDate(file)))
                }
            }
            if entries.count > limit {
                entries = Array(entries.suffix(limit))
            }
            return entries
        }
    }

    public func pruneOldLogs(now: Date = Date()) {
        queue.sync {
            pruneLocked(now: now)
        }
    }

    // MARK: - 私有（全部在 queue 上执行）

    private func ensureDirectory() {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }

    private func appendLocked(_ line: String, day: String) {
        let url = directory.appendingPathComponent("\(filePrefix)\(day).log")
        let descriptor = Darwin.open(url.path, O_WRONLY | O_CREAT | O_APPEND, mode_t(0o600))
        guard descriptor >= 0 else { return }
        defer { Darwin.close(descriptor) }
        let data = Data(line.utf8)
        data.withUnsafeBytes { buffer in
            guard let base = buffer.baseAddress else { return }
            _ = Darwin.write(descriptor, base, data.count)
        }
    }

    private func logFiles() -> [URL] {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        )) ?? []
        return files
            .filter { $0.lastPathComponent.hasPrefix(filePrefix) && $0.pathExtension == "log" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private func pruneLocked(now: Date) {
        let fm = FileManager.default
        let cutoff = Calendar.current.startOfDay(for: now).addingTimeInterval(-6 * 86_400)
        for file in logFiles() {
            let date = day(from: file.lastPathComponent) ?? fileDate(file)
            if date < cutoff {
                try? fm.removeItem(at: file)
            }
        }
    }

    private func day(from fileName: String) -> Date? {
        let name = (fileName as NSString).deletingPathExtension
        guard name.hasPrefix(filePrefix) else { return nil }
        let suffix = String(name.dropFirst(filePrefix.count))
        return dayFormatter.date(from: suffix)
    }

    private func fileDate(_ url: URL) -> Date {
        let values = try? url.resourceValues(forKeys: [.contentModificationDateKey])
        return values?.contentModificationDate ?? Date.distantPast
    }

    private func parse(line: String, fallbackDate: Date) -> LogEntry {
        let pattern = #"^(\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}\.\d{3}) \[([A-Z]+)\] \[([^\]]*)\] (.*)$"#
        if let regex = try? NSRegularExpression(pattern: pattern),
           let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
           match.numberOfRanges == 5,
           let fullRange = Range(match.range(at: 0), in: line),
           let dateRange = Range(match.range(at: 1), in: line),
           let levelRange = Range(match.range(at: 2), in: line),
           let categoryRange = Range(match.range(at: 3), in: line),
           let messageRange = Range(match.range(at: 4), in: line) {
            let date = timestampFormatter.date(from: String(line[dateRange])) ?? fallbackDate
            let level = LogLevel(rawValue: String(line[levelRange])) ?? .info
            return LogEntry(
                date: date,
                level: level,
                category: String(line[categoryRange]),
                message: String(line[messageRange]),
                raw: String(line[fullRange])
            )
        }
        let level: LogLevel
        if line.contains("[ERROR]") {
            level = .error
        } else if line.contains("[WARN]") {
            level = .warn
        } else {
            level = .info
        }
        return LogEntry(date: fallbackDate, level: level, category: "日志", message: line, raw: line)
    }
}
