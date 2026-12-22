import SwiftUI
import PowerPuzzleCore

enum TemporaryHoldMode {
    case screen
    case lid

    var title: String { self == .screen ? "保持屏幕" : "合盖不睡眠" }
    var icon: String { self == .screen ? "lightbulb.fill" : "moon.zzz.fill" }
    var tint: Color { self == .screen ? AppTheme.warning : AppTheme.lid }
    var sourceHint: String {
        self == .screen ? "用电源断言保持显示器与系统空闲不休眠" : "临时设置全局禁用睡眠，合盖后仍保持唤醒"
    }
}

struct TemporaryHoldCardView: View {
    @ObservedObject var model: AppModel

    private var disabledHint: String? {
        if !model.helperReady { return "安装本地权限组件后可用" }
        if model.isPaused { return "规则已暂停，恢复后可用" }
        if model.lowBatteryForced { return "低电量保护生效中，暂不可用" }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeading(
                title: "临时保持",
                subtitle: "不影响规则优先级，定时结束后自动恢复规则。",
                icon: "timer",
                tint: AppTheme.warning
            )

            holdRow(.screen)
            if let hold = model.screenHold {
                HoldProgressBarView(
                    title: TemporaryHoldMode.screen.title,
                    icon: TemporaryHoldMode.screen.icon,
                    tint: TemporaryHoldMode.screen.tint,
                    hold: hold,
                    now: model.holdClock
                )
            }

            holdRow(.lid)
            if let hold = model.lidHold {
                HoldProgressBarView(
                    title: TemporaryHoldMode.lid.title,
                    icon: TemporaryHoldMode.lid.icon,
                    tint: TemporaryHoldMode.lid.tint,
                    hold: hold,
                    now: model.holdClock
                )
            }

            if let error = model.temporaryHoldError, !error.isEmpty {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                    Text(error)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(AppTheme.danger)
            }

            if let disabledHint {
                HStack(spacing: 5) {
                    Image(systemName: "lock.fill")
                    Text(disabledHint)
                }
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.secondary)
            }

            Text("定时结束、暂停、退出或低电量强制保护会关闭临时保持。")
                .font(.system(size: 10.5))
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .cardStyle(radius: 18, padding: 15, tint: TemporaryHoldMode.screen.tint.opacity(0.5))
    }

    @ViewBuilder
    private func holdRow(_ mode: TemporaryHoldMode) -> some View {
        let hold = mode == .screen ? model.screenHold : model.lidHold
        let selected = mode == .screen ? model.selectedScreenDuration : model.selectedLidDuration
        let customMinutes = mode == .screen ? model.screenCustomMinutes : model.lidCustomMinutes
        let selectedCustomMinutes = selected == .custom ? customMinutes : nil
        let isOn = hold != nil
        let enabled = model.canUseTemporaryHolds

        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(mode.tint.opacity(isOn ? 0.18 : 0.10))
                Image(systemName: mode.icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(isOn ? mode.tint : .secondary)
            }
            .frame(width: 32, height: 32)

            VStack(alignment: .leading, spacing: 2) {
                Text(mode.title)
                    .font(.system(size: 13, weight: .semibold))
                Text(statusText(for: hold))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(isOn ? mode.tint : .secondary)
                    .monospacedDigit()
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            Menu {
                ForEach(HoldDuration.allCases) { duration in
                    Button {
                        if mode == .screen {
                            model.selectScreenDuration(duration)
                        } else {
                            model.selectLidDuration(duration)
                        }
                    } label: {
                        let title = duration == .custom ? "自定义" : duration.title
                        if selected == duration {
                            Label(title, systemImage: "checkmark")
                        } else {
                            Text(title)
                        }
                    }
                }
                if isOn {
                    Divider()
                    Button("关闭") {
                        if mode == .screen { model.stopScreenHold() } else { model.stopLidHold() }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "clock")
                    Text(selected.compactTitle(customMinutes: selectedCustomMinutes))
                }
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(enabled ? .secondary : .tertiary)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(Capsule(style: .continuous).fill(Color.primary.opacity(0.06)))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .disabled(!enabled)
            .help("选择保持时长；选择后立即开始，已开启时会重新计时；自定义 1–1440 分钟")
            .accessibilityLabel("\(mode.title)定时，当前 \(selected.title(customMinutes: selectedCustomMinutes))")

            HoldSwitch(
                isOn: isOn,
                tint: mode.tint,
                enabled: enabled,
                help: enabled ? (isOn ? "关闭\(mode.title)" : "开启\(mode.title)") : (disabledHint ?? "不可用"),
                accessibilityLabel: isOn ? "关闭\(mode.title)" : "开启\(mode.title)"
            ) {
                if mode == .screen {
                    model.setScreenHoldActive(!isOn)
                } else {
                    model.setLidHoldActive(!isOn)
                }
            }
            }

            if selected == .custom {
                CustomDurationEditor(model: model, mode: mode, enabled: enabled)
            }
        }
        .padding(.vertical, 2)
    }

    private func statusText(for hold: TemporaryHoldState?) -> String {
        guard let hold else { return "已关闭" }
        if hold.isUnlimited { return "不限时" }
        guard let remaining = hold.remaining(at: model.holdClock) else { return "不限时" }
        return "剩余 \(HoldTimeFormatter.remainingText(remaining))"
    }
}

struct CustomDurationEditor: View {
    @ObservedObject var model: AppModel
    let mode: TemporaryHoldMode
    let enabled: Bool
    @State private var minutesText = ""
    @State private var hint: String?

    private var currentMinutes: Int {
        mode == .screen ? model.screenCustomMinutes : model.lidCustomMinutes
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text("自定义")
                TextField("分钟", text: $minutesText)
                    .frame(width: 58)
                    .multilineTextAlignment(.trailing)
                    .textFieldStyle(.roundedBorder)
                    .monospacedDigit()
                    .disabled(!enabled)
                    .onSubmit { apply() }
                    .help("输入 1–1440 分钟，按回车或点「应用」生效")
                Text("分钟")
                Button("应用") { apply() }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .disabled(!enabled)
                Text("1–1440")
            }
            if let hint {
                Text(hint)
                    .font(.system(size: 10))
                    .foregroundStyle(AppTheme.warning)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(.system(size: 10.5))
        .foregroundStyle(.secondary)
        .padding(.leading, 42)
        .onAppear { minutesText = String(currentMinutes) }
        .onChange(of: currentMinutes) { _, newValue in
            minutesText = String(newValue)
        }
        .onChange(of: minutesText) { _, _ in
            hint = nil
        }
    }

    private func apply() {
        let trimmed = minutesText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let raw = Int(trimmed) else {
            hint = "请输入 1–1440 的整数分钟"
            return
        }
        let clamped = HoldDuration.clampedCustomMinutes(raw)
        if mode == .screen {
            model.setScreenCustomMinutes(clamped)
        } else {
            model.setLidCustomMinutes(clamped)
        }
        minutesText = String(clamped)
        hint = raw == clamped ? nil : "已夹紧为 \(clamped) 分钟"
    }
}

struct HoldProgressBarView: View {
    let title: String
    let icon: String
    let tint: Color
    let hold: TemporaryHoldState
    let now: Date

    private var remaining: TimeInterval? {
        hold.remaining(at: now)
    }

    private var progress: Double {
        hold.remainingProgress(at: now) ?? 1
    }

    var body: some View {
        ZStack(alignment: .leading) {
            Capsule(style: .continuous)
                .fill(Color.primary.opacity(0.08))

            GeometryReader { geometry in
                Capsule(style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [tint.opacity(0.96), tint.opacity(0.68)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: max(8, geometry.size.width * progress))
            }

            HStack(spacing: 9) {
                ZStack {
                    Circle().fill(Color.white.opacity(0.18))
                    Image(systemName: icon)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .frame(width: 28, height: 28)

                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white)
                    Text(remaining.map { "剩余 \(HoldTimeFormatter.remainingText($0))" } ?? "不限时")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.84))
                        .monospacedDigit()
                }

                Spacer(minLength: 6)

                HStack(spacing: 4) {
                    Image(systemName: "clock")
                        .font(.system(size: 10, weight: .semibold))
                    Text(remaining.map { HoldTimeFormatter.remainingText($0, compact: true) } ?? "∞")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .monospacedDigit()
                }
                .foregroundStyle(.white.opacity(0.92))
            }
            .padding(.horizontal, 11)
        }
        .frame(height: 50)
        .clipShape(Capsule(style: .continuous))
        .overlay(
            Capsule(style: .continuous)
                .stroke(tint.opacity(0.35), lineWidth: 1)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        let remainingText = remaining.map { "剩余 \(HoldTimeFormatter.remainingText($0))" } ?? "不限时"
        return "\(title)，\(remainingText)"
    }
}


private struct HoldSwitch: View {
    let isOn: Bool
    let tint: Color
    let enabled: Bool
    let help: String
    let accessibilityLabel: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule(style: .continuous)
                    .fill(isOn ? tint : Color.primary.opacity(0.18))
                Circle()
                    .fill(Color.white)
                    .frame(width: 18, height: 18)
                    .padding(2)
                    .shadow(color: .black.opacity(0.18), radius: 1.5, x: 0, y: 1)
            }
            .frame(width: 38, height: 22)
            .animation(.easeOut(duration: 0.15), value: isOn)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
        .help(help)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityValue(isOn ? "已开启" : "已关闭")
        .accessibilityAddTraits(.isButton)
    }
}
