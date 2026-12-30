import Foundation

/// 左右风扇同步使用的转速区间。
public struct FanRPMRange: Equatable, Sendable {
    public var minRPM: Int
    public var maxRPM: Int

    public init(minRPM: Int, maxRPM: Int) {
        self.minRPM = minRPM
        self.maxRPM = maxRPM
    }

    public var isValid: Bool { minRPM >= 0 && maxRPM > minRPM }
}

/// 40–90°C 的温度曲线，控制点固定在 40/50/60/70/80/90°C。
/// 存储 0–1 的归一化比例，运行时再映射到本机风扇同步区间。
public struct FanCurve: Codable, Equatable, Sendable {
    public static let temperatures: [Double] = [40, 50, 60, 70, 80, 90]
    public static let defaultFractions: [Double] = [0.12, 0.22, 0.38, 0.58, 0.80, 1.0]

    public var fractions: [Double]

    public init(fractions: [Double] = FanCurve.defaultFractions) {
        self.fractions = FanCurve.normalized(fractions)
    }

    private enum CodingKeys: String, CodingKey {
        case fractions
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let values = try container.decodeIfPresent([Double].self, forKey: .fractions) ?? []
        fractions = FanCurve.normalized(values)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(fractions, forKey: .fractions)
    }

    public static func normalized(_ values: [Double]) -> [Double] {
        var result: [Double] = []
        result.reserveCapacity(temperatures.count)
        for index in temperatures.indices {
            let value = index < values.count && values[index].isFinite ? values[index] : defaultFractions[index]
            result.append(min(1, max(0, value)))
        }
        return result
    }

    /// 在 40–90°C 之间线性插值；超出端点时保持端点值。
    public func fraction(at temperature: Double) -> Double {
        guard temperature.isFinite else { return fractions[0] }
        if temperature <= FanCurve.temperatures[0] { return fractions[0] }
        if temperature >= FanCurve.temperatures[FanCurve.temperatures.count - 1] { return fractions[fractions.count - 1] }
        for index in 0..<(FanCurve.temperatures.count - 1) {
            let lower = FanCurve.temperatures[index]
            let upper = FanCurve.temperatures[index + 1]
            if temperature <= upper {
                let t = (temperature - lower) / (upper - lower)
                return fractions[index] + (fractions[index + 1] - fractions[index]) * t
            }
        }
        return fractions[fractions.count - 1]
    }

    public func rpm(at temperature: Double, range: FanRPMRange) -> Int {
        guard range.isValid else { return max(0, range.minRPM) }
        let value = Double(range.minRPM) + fraction(at: temperature) * Double(range.maxRPM - range.minRPM)
        return min(range.maxRPM, max(range.minRPM, Int(value.rounded())))
    }
}
