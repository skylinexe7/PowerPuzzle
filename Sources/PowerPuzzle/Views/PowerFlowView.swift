import SwiftUI
import PowerPuzzleCore

// MARK: - 功率流卡片

struct PowerFlowCardView: View {
    @ObservedObject var model: AppModel
    var compact: Bool = false

    private var snapshot: PowerFlowSnapshot? { model.powerFlow }

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 11 : 14) {
            header
            if let snapshot {
                VStack(alignment: .leading, spacing: compact ? 11 : 14) {
                    BatteryGaugeView(snapshot: snapshot)
                    PowerFlowDiagramView(snapshot: snapshot, height: compact ? 180 : 220)
                    PowerFlowMetricsView(snapshot: snapshot)
                    if compact {
                        compactChipLine(snapshot)
                    } else {
                        chipBreakdown(snapshot)
                    }
                }
                .frame(maxWidth: compact ? .infinity : 560)
                .frame(maxWidth: .infinity)
            } else {
                loading
            }
        }
        .padding(compact ? 14 : 18)
        .background(PowerFlowCardBackground())
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            HStack(spacing: 7) {
                Image(systemName: "chart.xyaxis.line")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(AppTheme.info)
                Text("功率流")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
            }
            Spacer(minLength: 6)
            HStack(spacing: 5) {
                Circle()
                    .fill(snapshot == nil ? Color.secondary.opacity(0.45) : AppTheme.success)
                    .frame(width: 6, height: 6)
                Text(snapshot == nil ? "读取中" : "只读遥测")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .fixedSize()
        }
    }

    private var loading: some View {
        VStack(spacing: 9) {
            ProgressView().controlSize(.small)
            Text("正在读取本机电源遥测…")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)
            Text("适配器输入、电池充放电和整机负载会在几秒内出现。")
                .font(.system(size: 10.5))
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, minHeight: compact ? 210 : 280)
    }

    private func compactChipLine(_ snapshot: PowerFlowSnapshot) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "cpu")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(AppTheme.display)
            Text("芯片 \(PowerFlowFormat.watts(snapshot.chipTotalWatts))")
            Text("· CPU \(PowerFlowFormat.watts(snapshot.cpuWatts))")
            Text("· GPU \(gpuValue(snapshot))")
            Spacer(minLength: 0)
            if !snapshot.chipComplete {
                Text("分项不全")
                    .foregroundStyle(.secondary)
            }
        }
        .font(.system(size: 10.5, weight: .medium))
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.85)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.04)))
    }

    private func chipBreakdown(_ snapshot: PowerFlowSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            SoftDivider()
            HStack {
                Text("芯片分项")
                    .font(.system(size: 12.5, weight: .bold))
                Spacer()
                Text("SMC · 本机实测")
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
            }
            chipRow("芯片合计", PowerFlowFormat.watts(snapshot.chipTotalWatts))
            chipRow("CPU", PowerFlowFormat.watts(snapshot.cpuWatts))
            chipRow("GPU", gpuValue(snapshot))
            chipRow("神经引擎", PowerFlowFormat.watts(snapshot.aneWatts))
            chipRow("内存", PowerFlowFormat.watts(snapshot.memoryWatts))
            Text(chipNote(snapshot))
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func chipRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.system(size: 11.5, weight: .semibold))
                .monospacedDigit()
        }
    }

    private func gpuValue(_ snapshot: PowerFlowSnapshot) -> String {
        let values = [snapshot.gpuWatts, snapshot.discreteGPUWatts].compactMap { $0 }
        guard let value = values.max() else { return "未读取" }
        return PowerFlowFormat.watts(value)
    }

    private func chipNote(_ snapshot: PowerFlowSnapshot) -> String {
        var notes = ["芯片分项来自 SMC 的即时读数。"]
        if snapshot.gpuWatts != nil || snapshot.discreteGPUWatts != nil {
            notes.append("GPU 取核显与独显读数中的较高值。")
        }
        if !snapshot.chipComplete {
            notes.append("Intel 平台未提供神经引擎/内存分项，余量不计算。")
        }
        return notes.joined(separator: "")
    }
}

private struct PowerFlowCardBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        RoundedRectangle(cornerRadius: 20, style: .continuous)
            .fill(
                LinearGradient(
                    colors: colorScheme == .dark
                        ? [Color(red: 0.10, green: 0.12, blue: 0.17), Color(red: 0.055, green: 0.065, blue: 0.09)]
                        : [Color(red: 0.995, green: 0.997, blue: 1.0), Color(red: 0.94, green: 0.96, blue: 0.99)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.07), lineWidth: 1)
            )
            .shadow(color: .black.opacity(colorScheme == .dark ? 0.20 : 0.06), radius: 16, x: 0, y: 7)
    }
}

// MARK: - 电池条

private struct BatteryGaugeView: View {
    let snapshot: PowerFlowSnapshot

    private var percent: Double {
        min(100, max(0, Double(snapshot.batteryPercent ?? 0)))
    }

    private var tint: Color {
        switch snapshot.mode {
        case .charging, .full: return AppTheme.success
        case .discharging, .hybrid: return AppTheme.warning
        case .idle, .acOnly: return AppTheme.info
        case .starting, .unknown: return Color.secondary
        }
    }

    private var batteryIcon: String {
        if snapshot.isCharging { return "battery.75percent" }
        if percent >= 95 { return "battery.100percent" }
        if percent >= 60 { return "battery.75percent" }
        if percent >= 35 { return "battery.50percent" }
        if percent >= 10 { return "battery.25percent" }
        return "battery.0percent"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule(style: .continuous)
                        .fill(Color.black.opacity(0.72))
                    Capsule(style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [tint.opacity(1), tint.opacity(0.68)],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: max(percent > 0 ? 12 : 0, geometry.size.width * percent / 100))
                    HStack(spacing: 6) {
                        Image(systemName: batteryIcon)
                            .font(.system(size: 13, weight: .semibold))
                        Text(snapshot.batteryPercentDisplay)
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .monospacedDigit()
                        if snapshot.isCharging {
                            Image(systemName: "bolt.fill")
                                .font(.system(size: 11, weight: .bold))
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 12)
                    .foregroundStyle(.white)
                }
            }
            .frame(height: 32)

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(snapshot.mode.title)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(tint)
                Text("电池 \(snapshot.batteryDisplay)")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Spacer(minLength: 4)
                Text(snapshot.sourceLabel)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - 流向图

private struct PowerFlowNode: Identifiable {
    let id: String
    let title: String
    let value: String
    let icon: String
    let color: Color
    let center: CGPoint
    let size: CGSize
    let dashed: Bool
    let prominent: Bool
}

private struct PowerFlowBand {
    let start: CGPoint
    let end: CGPoint
    let thickness: CGFloat
    let color: Color
    let dashed: Bool
}

private struct PowerFlowDiagramLayout {
    let nodes: [PowerFlowNode]
    let bands: [PowerFlowBand]

    init(snapshot: PowerFlowSnapshot?, size: CGSize) {
        guard let snapshot, size.width > 220, size.height > 120 else {
            nodes = []
            bands = []
            return
        }
        let width = size.width
        let height = size.height
        let leftX: CGFloat = 42
        let centerX = width / 2
        let rightX = width - 42
        let leftWidth: CGFloat = 78
        let centerWidth: CGFloat = 88
        let sideHeight: CGFloat = 46
        let centerHeight: CGFloat = 58

        let adapter = snapshot.externalConnected ? (snapshot.adapterWatts ?? 0) : 0
        let battery = snapshot.batteryWatts ?? 0
        let charging = battery > 0.12 && snapshot.externalConnected
        let discharging = battery < -0.12
        let charge = charging ? battery : 0
        let discharge = discharging ? -battery : 0
        let adapterToMac = charging ? max(0, adapter - charge) : adapter
        let system = max(snapshot.systemWatts ?? 0, 0)
        let chip = max(0, snapshot.chipTotalWatts ?? 0)
        let residual = max(0, snapshot.residualWatts ?? 0)
        let peak = max(1, max(system, max(adapter, max(abs(battery), chip))))
        let scale = min(0.42, 28 / peak)

        func thickness(_ value: Double?) -> CGFloat {
            guard let value, value > 0.02 else { return 0 }
            return max(4, min(28, CGFloat(value) * scale))
        }

        let macY = charging ? height * 0.36 : height * 0.50
        let chargeY = macY + centerHeight / 2 + 16 + sideHeight / 2
        let hasAdapter = adapter > 0.04
        let hasBatterySource = discharging
        let adapterY = (hasAdapter && hasBatterySource) ? macY - 27 : macY
        let batteryY = (hasAdapter && hasBatterySource) ? macY + 27 : macY

        var builtNodes: [PowerFlowNode] = []
        var builtBands: [PowerFlowBand] = []

        if hasAdapter {
            builtNodes.append(PowerFlowNode(
                id: "adapter",
                title: "适配器",
                value: snapshot.adapterDisplay,
                icon: "powerplug.fill",
                color: AppTheme.info,
                center: CGPoint(x: leftX, y: adapterY),
                size: CGSize(width: leftWidth, height: sideHeight),
                dashed: false,
                prominent: false
            ))
        }
        if hasBatterySource {
            builtNodes.append(PowerFlowNode(
                id: "battery",
                title: "电池",
                value: "放电 \(PowerFlowFormat.watts(discharge))",
                icon: "battery.75percent",
                color: AppTheme.warning,
                center: CGPoint(x: leftX, y: batteryY),
                size: CGSize(width: leftWidth, height: sideHeight),
                dashed: false,
                prominent: false
            ))
        }

        builtNodes.append(PowerFlowNode(
            id: "mac",
            title: "整机",
            value: snapshot.systemDisplay,
            icon: "laptopcomputer",
            color: Color.accentColor,
            center: CGPoint(x: centerX, y: macY),
            size: CGSize(width: centerWidth, height: centerHeight),
            dashed: false,
            prominent: true
        ))

        if charging {
            builtNodes.append(PowerFlowNode(
                id: "charge",
                title: "充电",
                value: PowerFlowFormat.watts(charge),
                icon: "battery.100percent.bolt",
                color: AppTheme.success,
                center: CGPoint(x: centerX, y: chargeY),
                size: CGSize(width: leftWidth, height: sideHeight),
                dashed: false,
                prominent: false
            ))
        }

        builtNodes.append(PowerFlowNode(
            id: "chip",
            title: "芯片",
            value: snapshot.chipTotalWatts != nil
                ? (snapshot.chipComplete ? PowerFlowFormat.watts(chip) : "≥ \(PowerFlowFormat.watts(chip))")
                : "未读取",
            icon: "cpu",
            color: AppTheme.display,
            center: CGPoint(x: rightX, y: macY - 27),
            size: CGSize(width: leftWidth, height: sideHeight),
            dashed: !snapshot.chipComplete,
            prominent: false
        ))
        builtNodes.append(PowerFlowNode(
            id: "residual",
            title: "未计量",
            value: snapshot.residualDisplay,
            icon: "ellipsis",
            color: .secondary,
            center: CGPoint(x: rightX, y: macY + 27),
            size: CGSize(width: leftWidth, height: sideHeight),
            dashed: true,
            prominent: false
        ))

        let leftEdge = leftX + leftWidth / 2
        let macLeft = centerX - centerWidth / 2
        let macRight = centerX + centerWidth / 2
        let rightEdge = rightX - leftWidth / 2

        if hasAdapter {
            let bandWidth = thickness(adapterToMac)
            if bandWidth > 0 {
                builtBands.append(PowerFlowBand(
                    start: CGPoint(x: leftEdge, y: adapterY),
                    end: CGPoint(x: macLeft, y: macY - 4),
                    thickness: bandWidth,
                    color: AppTheme.info,
                    dashed: false
                ))
            }
            if charging {
                let chargeWidth = thickness(charge)
                if chargeWidth > 0 {
                    builtBands.append(PowerFlowBand(
                        start: CGPoint(x: leftEdge, y: adapterY + 9),
                        end: CGPoint(x: centerX - leftWidth / 2, y: chargeY),
                        thickness: chargeWidth,
                        color: AppTheme.success,
                        dashed: false
                    ))
                }
            }
        }
        if hasBatterySource {
            let bandWidth = thickness(discharge)
            if bandWidth > 0 {
                builtBands.append(PowerFlowBand(
                    start: CGPoint(x: leftEdge, y: batteryY),
                    end: CGPoint(x: macLeft, y: macY + 4),
                    thickness: bandWidth,
                    color: AppTheme.warning,
                    dashed: false
                ))
            }
        }

        let chipBand = chip > 0 ? min(chip, system > 0 ? system * 0.96 : chip) : 0
        builtBands.append(PowerFlowBand(
            start: CGPoint(x: macRight, y: macY - 8),
            end: CGPoint(x: rightEdge, y: macY - 27),
            thickness: chipBand > 0 ? thickness(chipBand) : 4,
            color: AppTheme.display,
            dashed: !snapshot.chipComplete || chipBand <= 0
        ))
        builtBands.append(PowerFlowBand(
            start: CGPoint(x: macRight, y: macY + 8),
            end: CGPoint(x: rightEdge, y: macY + 27),
            thickness: residual > 0 ? thickness(residual) : 4,
            color: .secondary,
            dashed: true
        ))

        nodes = builtNodes
        bands = builtBands
    }
}

private struct PowerFlowDiagramView: View {
    let snapshot: PowerFlowSnapshot?
    let height: CGFloat

    var body: some View {
        if snapshot == nil {
            EmptyView()
        } else {
            GeometryReader { geometry in
                let layout = PowerFlowDiagramLayout(snapshot: snapshot, size: geometry.size)
                ZStack {
                    Canvas { context, _ in
                        for band in layout.bands {
                            var path = Path()
                            path.move(to: band.start)
                            let controlX = (band.start.x + band.end.x) / 2
                            path.addCurve(
                                to: band.end,
                                control1: CGPoint(x: controlX, y: band.start.y),
                                control2: CGPoint(x: controlX, y: band.end.y)
                            )
                            let shading = GraphicsContext.Shading.linearGradient(
                                Gradient(colors: [band.color.opacity(0.72), band.color.opacity(0.38)]),
                                startPoint: band.start,
                                endPoint: band.end
                            )
                            context.stroke(
                                path,
                                with: shading,
                                style: StrokeStyle(
                                    lineWidth: band.thickness,
                                    lineCap: .round,
                                    dash: band.dashed ? [3, 5] : []
                                )
                            )
                        }
                    }
                    ForEach(layout.nodes) { node in
                        PowerFlowNodeView(node: node)
                            .position(node.center)
                    }
                }
            }
            .frame(height: height)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.primary.opacity(0.025))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Color.primary.opacity(0.055), lineWidth: 1)
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityText)
        }
    }

    private var accessibilityText: String {
        guard let snapshot else { return "功率流读取中" }
        return "功率流：适配器 \(snapshot.adapterDisplay)，电池 \(snapshot.batteryDisplay)，整机 \(snapshot.systemDisplay)，芯片 \(snapshot.chipPartial ? "部分读数" : "未读取")，未计量 \(snapshot.residualDisplay)"
    }
}

private struct PowerFlowNodeView: View {
    let node: PowerFlowNode

    var body: some View {
        VStack(spacing: 3) {
            HStack(spacing: 4) {
                Image(systemName: node.icon)
                    .font(.system(size: node.prominent ? 13 : 10, weight: .semibold))
                    .foregroundStyle(node.color)
                Text(node.title)
                    .font(.system(size: node.prominent ? 11.5 : 10, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            Text(node.value)
                .font(.system(size: node.prominent ? 14 : 10.5, weight: .bold, design: .rounded))
                .foregroundStyle(.primary)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(width: node.size.width, height: node.size.height)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.primary.opacity(node.prominent ? 0.085 : 0.045))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(
                    node.color.opacity(node.dashed ? 0.50 : 0.28),
                    style: StrokeStyle(lineWidth: 1, dash: node.dashed ? [4, 3] : [])
                )
        )
        .shadow(color: .black.opacity(0.06), radius: 4, x: 0, y: 2)
    }
}

// MARK: - 指标与说明

private struct PowerFlowMetricsView: View {
    let snapshot: PowerFlowSnapshot

    var body: some View {
        HStack(spacing: 8) {
            metric("外接输入", snapshot.adapterDisplay, tint: AppTheme.info)
            metric("电池净功率", snapshot.batteryDisplay, tint: batteryTint)
            metric("未计量余量", snapshot.residualDisplay, tint: .secondary)
        }
    }

    private var batteryTint: Color {
        if (snapshot.batteryWatts ?? 0) > 0.12 { return AppTheme.success }
        if (snapshot.batteryWatts ?? 0) < -0.12 { return AppTheme.warning }
        return .secondary
    }

    private func metric(_ title: String, _ value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .foregroundStyle(tint)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        )
    }
}

struct PowerFlowInfoCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            SectionHeading(
                title: "读数说明",
                subtitle: "只读采集，不修改电源策略；无需管理员权限。",
                icon: "info.circle.fill",
                tint: AppTheme.info
            )
            infoLine("适配器输入来自 SMC PSTR；电池功率为 SMC 电流 × 电压；整机功率由输入减去电池功率，或由电池放电功率推算。")
            infoLine("芯片分项来自 SMC 的 CPU 封装、核显与独显读数。Intel 平台不提供神经引擎和内存能量通道。")
            infoLine("分项不全时不计算未计量余量；界面中的「≥」表示该分项是部分读数。")
            infoLine("本应用不联网、不上传遥测，也不会为了显示功率流读取进程信息。")
        }
        .cardStyle(radius: 18, padding: 15)
    }

    private func infoLine(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 7) {
            Circle()
                .fill(AppTheme.info.opacity(0.75))
                .frame(width: 5, height: 5)
                .padding(.top, 5)
            Text(text)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - 主窗口页面

struct PowerFlowDashboardView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                PowerFlowCardView(model: model, compact: false)
                    .frame(maxWidth: 760)
                    .frame(maxWidth: .infinity)
                PowerFlowInfoCard()
                    .frame(maxWidth: 760)
                    .frame(maxWidth: .infinity)
            }
            .padding(.bottom, 18)
        }
        .scrollIndicators(.automatic)
    }
}
