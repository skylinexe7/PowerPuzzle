import Foundation

public enum ConfigStoreError: Error, LocalizedError {
    case decodeFailed(String)
    case encodeFailed(String)

    public var errorDescription: String? {
        switch self {
        case .decodeFailed(let detail): return "配置文件无法读取：\(detail)"
        case .encodeFailed(let detail): return "配置文件无法写入：\(detail)"
        }
    }
}

public final class ConfigStore {
    public let fileURL: URL

    public init(fileURL: URL = AppPaths.configFile) {
        self.fileURL = fileURL
    }

    private static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    private static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    /// 文件不存在时返回 nil；损坏时抛出错误。
    public func load() throws -> AppSettings? {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return nil }
        do {
            let data = try Data(contentsOf: fileURL)
            return try Self.decoder().decode(AppSettings.self, from: data)
        } catch {
            throw ConfigStoreError.decodeFailed(error.localizedDescription)
        }
    }

    public func save(_ settings: AppSettings) throws {
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            let data = try Self.encoder().encode(settings)
            try data.write(to: fileURL, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
        } catch {
            throw ConfigStoreError.encodeFailed(error.localizedDescription)
        }
    }

    /// 配置损坏时保留现场，避免用户数据被直接覆盖。
    @discardableResult
    public func preserveCorruptFile() -> URL? {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let backup = fileURL
            .deletingLastPathComponent()
            .appendingPathComponent("config.corrupt-\(formatter.string(from: Date())).json")
        do {
            try FileManager.default.moveItem(at: fileURL, to: backup)
            return backup
        } catch {
            return nil
        }
    }
}
