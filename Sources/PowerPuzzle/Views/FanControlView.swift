import SwiftUI
import PowerPuzzleCore

private struct FanRPMInputRow: View {
    @ObservedObject var model: AppModel
    let fan: FanReading
    let enabled: Bool
    @State private var text = ""
    @State private var hint: String?

    private var current: Int {
        model.fanCustomRPM(for: fan.index) ?? Int(fan.minRPM ?? 0)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                Image(systemName: "fanblades.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(AppTheme.warning)
                    .frame(width: 18)
                VStack(alignment: .leading, spacing: 1) {
                    Text(fan.displayName)
                        .font(.system(size: 11.5, weight: .semibold))
                    Text("范围 \(fan.rangeDisplay)")
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 6)
                TextField("RPM", text: $text)
                    .frame(width: 86)
                    .multilineTextAlignment(.trailing)
                    .textFieldStyle(.roundedBorder)
                    .monospacedDigit()
                    .disabled(!enabled)
                    .onSubmit { apply() }
                    .help("输入 RPM 后按回车或点「确认」检查上下限")
                Text("RPM")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                Button("确认") { apply() }
                    .buttonStyle(SoftButtonStyle(tint: AppTheme.info))
                    .controlSize(.small)
                    .disabled(!enabled)
                    .help("点击后检查并夹紧到该风扇的最小–最大 RPM")
            }
            if let hint {
                Text(hint)
                    .font(.system(size: 10))
                    .foregroundStyle(AppTheme.warning)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 26)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.03)))
        .onAppear { text = String(current) }
        .onChange(of: current) { _, newValue in
            text = String(newValue)
        }
    }

    private func apply() {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let raw = Int(value) else {
            hint = "请输入整数 RPM"
            return
        }
        let lower = Int((fan.minRPM ?? 0).rounded(.up))
        let upper = Int((fan.maxRPM ?? Double(max(raw, lower))).rounded(.down))
        let clamped = min(max(raw, lower), max(lower, upper))
        model.setFanCustomRPM(index: fan.index, rpm: clamped)
        text = String(clamped)
        hint = raw == clamped ? nil : "已检查并夹紧到 \(clamped) RPM"
    }
}

struct FanControlView: View {
    @ObservedObject var model: AppModel
    let onShowSettings: () -> Void

    private var fanSettings: FanControlSettings { model.settings.fanControl }
    private var snapshot: PowerFlowSnapshot? { model.powerFlow }
    private var fans: [FanReading] { snapshot?.fanReadings ?? [] }
    private var temperature: Double? { snapshot?.fanTemperatureCelsius }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                controlCard
                liveCard
                cautionCard
            }
            .padding(.horizontal, 20)
            .padding(.top, 2)
            .padding(.bottom, 18)
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "fanblades.fill")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(AppTheme.info)
                .frame(width: 38, height: 38)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(AppTheme.info.opacity(0.12)))
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text("风扇控制")
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                    StatusBadge(text: "预设同步 · 曲线可调", color: AppTheme.info, icon: "arrow.triangle.2.circlepath")
                }
                Text("按温度触发，通过 AppleSMC 调整风扇；预设档位同步，自定义档位可按风扇独立设置，曲线模式按温度连续调节。")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            statusChip
        }
    }

    private var statusChip: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(statusColor)
                .frame(width: 6, height: 6)
            Text(statusText)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(Capsule(style: .continuous).fill(statusColor.opacity(0.10)))
        .overlay(Capsule(style: .continuous).stroke(statusColor.opacity(0.22), lineWidth: 0.8))
    }

    private var controlCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                SectionHeading(
                    title: fanSettings.speed == .curve ? "风扇规则" : "触发规则",
                    subtitle: fanSettings.speed == .curve
                        ? "曲线模式按温度连续调节；左右风扇同步使用同一目标转速。"
                        : "温度达到阈值时设置转速；回落后恢复系统默认。",
                    icon: "thermometer.medium",
                    tint: AppTheme.warning
                )
                Spacer(minLength: 8)
                Toggle(isOn: Binding(
                    get: { fanSettings.enabled },
                    set: { model.setFanControlEnabled($0) }
                )) {
                    Text(fanSettings.enabled ? "已启用" : "未启用")
                        .font(.system(size: 11.5, weight: .semibold))
                }
                .toggleStyle(.switch)
                .controlSize(.small)
                .fixedSize()
            }

            if fanSettings.speed != .curve {
                VStack(alignment: .leading, spacing: 7) {
                    optionLabel("温度触发", detail: "达到所选条件后开始控制")
                    Picker("温度触发", selection: Binding(
                        get: { fanSettings.trigger },
                        set: { model.setFanTrigger($0) }
                    )) {
                        ForEach(FanTrigger.allCases) { trigger in
                            Text(trigger.title).tag(trigger)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .disabled(!fanSettings.enabled)
                    .opacity(fanSettings.enabled ? 1 : 0.48)
                }
            } else {
                HStack(spacing: 7) {
                    Image(systemName: "info.circle.fill")
                        .foregroundStyle(AppTheme.info)
                    Text("曲线模式按温度连续调节，不使用温度触发阈值。")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
            }

            VStack(alignment: .leading, spacing: 7) {
                optionLabel("风扇转速", detail: "预设档位同步；自定义可按风扇独立设置；曲线可按温度调节")
                Picker("风扇转速", selection: Binding(
                    get: { fanSettings.speed },
                    set: { model.setFanSpeed($0) }
                )) {
                    ForEach(FanSpeedSetting.allCases) { speed in
                        Text(speed.title).tag(speed)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .disabled(!fanSettings.enabled)
                .opacity(fanSettings.enabled ? 1 : 0.48)
            }

            if fanSettings.speed == .custom {
                customRPMEditor
            }
            if fanSettings.speed == .curve {
                fanCurveEditor
            }

            HStack(alignment: .center, spacing: 10) {
                Image(systemName: "info.circle.fill")
                    .foregroundStyle(AppTheme.info)
                Text(ruleSummary)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                if fanSettings.enabled, fanSettings.speed != .automatic {
                    Button("恢复默认") {
                        model.setFanSpeed(.automatic)
                    }
                    .buttonStyle(SoftButtonStyle(tint: AppTheme.info))
                    .disabled(model.fanApplyPending)
                    .help("立即将所有风扇交还系统自动控制")
                }
            }
        }
        .cardStyle(radius: 18, padding: 17)
    }

    private var fanCurveEditor: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("温度曲线")
                    .font(.system(size: 11.5, weight: .semibold))
                Text("左右风扇同步 · 拖动圆点调整")
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                Spacer(minLength: 0)
                if let range = model.fanCurveRange {
                    Text("同步范围 \(range.minRPM)–\(range.maxRPM) RPM")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            if let range = model.fanCurveRange {
                FanCurveEditor(
                    fractions: fanSettings.curve.fractions,
                    range: range,
                    enabled: fanSettings.enabled
                ) { fractions in
                    model.setFanCurve(FanCurve(fractions: fractions))
                }
            } else {
                Text("正在读取风扇的最小/最大转速，读取后显示可调曲线。")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 160, alignment: .center)
            }
        }
        .padding(11)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(AppTheme.info.opacity(0.055)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(AppTheme.info.opacity(0.14), lineWidth: 0.8))
        .opacity(fanSettings.enabled ? 1 : 0.48)
    }

    private var customRPMEditor: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("自定义转速")
                    .font(.system(size: 11.5, weight: .semibold))
                Text("每个风扇独立 · 输入后点「确认」检查并夹紧到该风扇的最小–最大转速")
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                Spacer(minLength: 0)
            }
            if fans.isEmpty {
                Text("正在读取风扇范围，读取后为每个风扇生成独立的 RPM 输入。")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 7) {
                    ForEach(fans) { fan in
                        FanRPMInputRow(model: model, fan: fan, enabled: fanSettings.enabled)
                    }
                }
            }
        }
        .padding(11)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(AppTheme.info.opacity(0.055)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(AppTheme.info.opacity(0.14), lineWidth: 0.8))
        .opacity(fanSettings.enabled ? 1 : 0.48)
    }

    private var liveCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeading(
                title: "实时状态",
                subtitle: temperatureDetail,
                icon: "gauge.with.dots.needle.67percent",
                tint: AppTheme.success
            )

            HStack(spacing: 10) {
                metricTile(
                    title: "CPU/GPU 温度",
                    value: temperatureText,
                    icon: "thermometer.medium",
                    tint: temperatureColor
                )
                metricTile(
                    title: "已应用",
                    value: (!fanSettings.enabled || !model.helperReady) ? "—" : model.fanAppliedSpeed.title,
                    icon: "fanblades.fill",
                    tint: (!fanSettings.enabled || !model.helperReady) ? .secondary : (model.fanAppliedSpeed == .automatic ? .secondary : AppTheme.warning)
                )
                metricTile(
                    title: "风扇数量",
                    value: fans.isEmpty ? "—" : "\(fans.count)",
                    icon: "circle.grid.2x2.fill",
                    tint: AppTheme.info
                )
            }

            if fans.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "fanblades")
                        .foregroundStyle(.secondary)
                    Text(snapshot == nil ? "正在读取本机风扇遥测…" : "未检测到风扇转速；本机可能不支持 SMC 风扇控制。")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 6)
            } else {
                VStack(spacing: 7) {
                    ForEach(fans) { fan in
                        fanRow(fan)
                    }
                }
            }

            if let error = model.fanApplyError, fanSettings.enabled {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(AppTheme.danger)
                    Text(error)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(AppTheme.danger)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
            }

            if model.fanApplyPending {
                HStack(spacing: 7) {
                    ProgressView().controlSize(.mini)
                    Text("正在写入 SMC…")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .cardStyle(radius: 18, padding: 17)
    }

    private var cautionCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(AppTheme.warning)
                Text("使用说明")
                    .font(.system(size: 12, weight: .bold))
            }
            Text("温度取 CPU/GPU 传感器的最高值。达到阈值后：预设档位会同步到所有风扇；自定义档位按每个风扇各自的 RPM 独立设置，并自动限制在该风扇的最小–最大转速范围内。回落到阈值下方 2°C 后交还系统自动控制。选择「默认」始终等于系统自动；选择「常开」会持续强制所选转速。")
                .font(.system(size: 10.8))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Text("只有启用风扇控制后，本应用才会接管风扇；未启用时不会改动系统或其他工具当前的风扇设置。风扇写入需要本地权限组件（特权助手）执行。升级本版本后若提示版本不匹配，请打开设置重新安装一次权限组件。暂停规则、退出应用或主应用心跳中断时，已接管的风扇会恢复系统自动。")
                .font(.system(size: 10.8))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if !model.helperReady {
                Button {
                    onShowSettings()
                } label: {
                    Label(model.permissionStatus == .needsReinstall ? "打开设置更新权限组件" : "打开设置安装权限组件", systemImage: "gearshape")
                }
                .buttonStyle(SoftButtonStyle(tint: AppTheme.warning))
                .padding(.top, 2)
            }
        }
        .cardStyle(radius: 18, padding: 17)
    }

    private func fanRow(_ fan: FanReading) -> some View {
        HStack(spacing: 10) {
            Image(systemName: fan.mode == .manual ? "fanblades.fill" : "fanblades")
                .foregroundStyle(fan.mode == .manual ? AppTheme.warning : AppTheme.info)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(fan.displayName)
                        .font(.system(size: 12, weight: .semibold))
                    if let mode = fan.mode {
                        Text(mode == .manual ? "手动" : "自动")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(mode == .manual ? AppTheme.warning : AppTheme.success)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule(style: .continuous).fill((mode == .manual ? AppTheme.warning : AppTheme.success).opacity(0.12)))
                    }
                }
                Text("范围 \(fan.rangeDisplay)\(fan.targetRPM.map { String(format: " · 目标 %.0f RPM", $0) } ?? "")")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 6)
            Text(fan.actualDisplay)
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.primary.opacity(0.9))
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.primary.opacity(0.035)))
        .accessibilityElement(children: .combine)
    }

    private func metricTile(title: String, value: String, icon: String, tint: Color) -> some View {
        HStack(spacing: 9) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 26, height: 26)
                .background(Circle().fill(tint.opacity(0.12)))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                Text(value)
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.03)))
    }

    private func optionLabel(_ title: String, detail: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
            Text(detail)
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
            Spacer(minLength: 0)
        }
    }

    private var ruleSummary: String {
        if !fanSettings.enabled {
            return "风扇控制未启用；本应用不干预风扇。"
        }
        if fanSettings.speed == .automatic {
            return "转速选择了「默认」，始终由系统自动调节。"
        }
        if fanSettings.speed == .curve {
            return "曲线模式：按温度连续调节，左右风扇同步使用同一目标转速（\(fanSettings.curve.fractions.count) 个温度点）。"
        }
        if fanSettings.speed == .custom {
            if fanSettings.trigger == .alwaysOn {
                return "常开：每个风扇使用各自的自定义 RPM，并限制在各自转速范围内。"
            }
            return "温度达到 \(fanSettings.trigger.title) 时，每个风扇使用各自的自定义 RPM。"
        }
        if fanSettings.trigger == .alwaysOn {
            return "常开：所有风扇始终同步到 \(fanSettings.speed.title)。"
        }
        return "温度达到 \(fanSettings.trigger.title) 时，所有风扇同步到 \(fanSettings.speed.title)。"
    }

    private var statusText: String {
        if !fanSettings.enabled { return "未启用" }
        if !model.helperReady { return model.permissionStatus == .needsReinstall ? "需要更新权限组件" : "需要安装权限组件" }
        if model.fanApplyPending { return "正在应用" }
        if let error = model.fanApplyError { return error }
        if model.fanAppliedSpeed == .automatic { return "系统自动" }
        return "已强制 \(model.fanAppliedSpeed.title)"
    }

    private var statusColor: Color {
        if !fanSettings.enabled { return .secondary }
        if !model.helperReady { return AppTheme.warning }
        if model.fanApplyError != nil { return AppTheme.danger }
        if model.fanAppliedSpeed == .automatic { return AppTheme.success }
        return AppTheme.info
    }

    private var temperatureText: String {
        guard let temperature, temperature.isFinite else { return "—" }
        return String(format: "%.1f°C", temperature)
    }

    private var temperatureDetail: String {
        if snapshot == nil { return "正在读取风扇与温度遥测…" }
        if fans.isEmpty { return "SMC 遥测未返回风扇转速。" }
        return "温度取 CPU/GPU 传感器最高值；风扇数据来自 AppleSMC。"
    }

    private var temperatureColor: Color {
        guard let temperature else { return .secondary }
        if temperature >= 80 { return AppTheme.danger }
        if temperature >= 60 { return AppTheme.warning }
        return AppTheme.success
    }
}

private struct FanCurveEditor: View {
    let input: [Double]
    let range: FanRPMRange
    let enabled: Bool
    let onChange: ([Double]) -> Void
    @State private var fractions: [Double]
    @State private var dragIndex: Int?

    private let yTicks: [Double] = [0, 0.25, 0.5, 0.75, 1]

    init(fractions: [Double], range: FanRPMRange, enabled: Bool, onChange: @escaping ([Double]) -> Void) {
        let normalized = FanCurve.normalized(fractions)
        self.input = normalized
        self.range = range
        self.enabled = enabled
        self.onChange = onChange
        _fractions = State(initialValue: normalized)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            GeometryReader { geometry in
                let plot = CGRect(
                    x: 54,
                    y: 14,
                    width: max(1, geometry.size.width - 70),
                    height: max(1, geometry.size.height - 34)
                )
                ZStack(alignment: .topLeading) {
                    Canvas { context, _ in
                        var grid = Path()
                        for tick in yTicks {
                            let y = plot.maxY - CGFloat(tick) * plot.height
                            grid.move(to: CGPoint(x: plot.minX, y: y))
                            grid.addLine(to: CGPoint(x: plot.maxX, y: y))
                        }
                        for temperature in FanCurve.temperatures {
                            let x = xPosition(temperature, in: plot)
                            grid.move(to: CGPoint(x: x, y: plot.minY))
                            grid.addLine(to: CGPoint(x: x, y: plot.maxY))
                        }
                        context.stroke(grid, with: .color(Color.primary.opacity(0.08)), lineWidth: 0.8)

                        let curve = curvePath(in: plot)
                        var area = curve
                        area.addLine(to: CGPoint(x: plot.maxX, y: plot.maxY))
                        area.addLine(to: CGPoint(x: plot.minX, y: plot.maxY))
                        area.closeSubpath()
                        context.fill(area, with: .color(AppTheme.info.opacity(0.07)))
                        context.stroke(
                            curve,
                            with: .color(AppTheme.info),
                            style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round)
                        )
                    }

                    ForEach(yTicks, id: \.self) { tick in
                        let y = plot.maxY - CGFloat(tick) * plot.height
                        Text(rpmLabel(tick))
                            .font(.system(size: 9.5))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                            .frame(width: 46, alignment: .trailing)
                            .position(x: 27, y: y)
                    }

                    ForEach(FanCurve.temperatures.indices, id: \.self) { index in
                        let temperature = FanCurve.temperatures[index]
                        Text("\(Int(temperature))°")
                            .font(.system(size: 9.5))
                            .foregroundStyle(.secondary)
                            .position(x: xPosition(temperature, in: plot), y: plot.maxY + 15)
                    }

                    ForEach(fractions.indices, id: \.self) { index in
                        let position = pointPosition(index: index, fraction: fractions[index], in: plot)
                        Circle()
                            .fill(AppTheme.info)
                            .frame(width: 10, height: 10)
                            .overlay(Circle().stroke(Color.black.opacity(0.35), lineWidth: 1))
                            .frame(width: 28, height: 28)
                            .contentShape(Circle())
                            .position(position)
                            .gesture(
                                DragGesture(minimumDistance: 0, coordinateSpace: .named("fanCurveChart"))
                                    .onChanged { value in
                                        guard enabled else { return }
                                        dragIndex = index
                                        let raw = 1.0 - Double((value.location.y - plot.minY) / plot.height)
                                        fractions[index] = min(1, max(0, raw))
                                    }
                                    .onEnded { _ in
                                        guard enabled else { return }
                                        dragIndex = nil
                                        onChange(fractions)
                                    }
                            )
                            .disabled(!enabled)
                            .help("\(Int(FanCurve.temperatures[index]))°C：\(rpmLabel(fractions[index])) RPM")
                    }
                }
                .coordinateSpace(name: "fanCurveChart")
            }
            .frame(height: 232)

            HStack(spacing: 6) {
                Image(systemName: "hand.draw.fill")
                    .font(.system(size: 9.5))
                Text("拖动圆点上下调整 RPM；松开后应用。")
                Spacer(minLength: 0)
                if let dragIndex {
                    Text("\(Int(FanCurve.temperatures[dragIndex]))°C → \(rpmLabel(fractions[dragIndex])) RPM")
                        .monospacedDigit()
                }
            }
            .font(.system(size: 10))
            .foregroundStyle(.secondary)
        }
        .onChange(of: input) { _, newValue in
            let normalized = FanCurve.normalized(newValue)
            if normalized != fractions {
                fractions = normalized
            }
        }
    }

    private func rpmLabel(_ fraction: Double) -> String {
        let value = Double(range.minRPM) + min(1, max(0, fraction)) * Double(range.maxRPM - range.minRPM)
        return Int(value.rounded()).formatted()
    }

    private func xPosition(_ temperature: Double, in plot: CGRect) -> CGFloat {
        let span = FanCurve.temperatures.last! - FanCurve.temperatures.first!
        let progress = (temperature - FanCurve.temperatures.first!) / span
        return plot.minX + CGFloat(progress) * plot.width
    }

    private func pointPosition(index: Int, fraction: Double, in plot: CGRect) -> CGPoint {
        CGPoint(
            x: xPosition(FanCurve.temperatures[index], in: plot),
            y: plot.maxY - CGFloat(min(1, max(0, fraction))) * plot.height
        )
    }

    private func curvePath(in plot: CGRect) -> Path {
        var path = Path()
        for index in fractions.indices {
            let point = pointPosition(index: index, fraction: fractions[index], in: plot)
            if index == 0 {
                path.move(to: point)
            } else {
                path.addLine(to: point)
            }
        }
        return path
    }
}
