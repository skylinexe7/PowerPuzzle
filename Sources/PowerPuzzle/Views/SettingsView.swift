import SwiftUI
import AppKit
import PowerPuzzleCore

struct SettingsView: View {
    @ObservedObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            header
            SoftDivider()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    lowBatterySection
                    startupSection
                    menuBarSection
                    permissionSection
                    baselineSection
                    aboutSection
                    BuilderCardView()
                }
                .padding(20)
            }
        }
        .frame(minWidth: 690, idealWidth: 710, minHeight: 690, idealHeight: 770)
        .background(AppBackground())
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "gearshape.fill")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(AppTheme.info)
                .frame(width: 38, height: 38)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(AppTheme.info.opacity(0.12)))
            VStack(alignment: .leading, spacing: 2) {
                Text("设置")
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                Text("低电量保护、启动后台项、菜单栏、本地权限组件与系统基准。")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("关闭") { dismiss() }
                .buttonStyle(SoftButtonStyle(tint: .secondary))
                .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
    }

    // MARK: 低电量

    private var lowBatterySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeading(
                title: "低电量保护",
                subtitle: "全局保护项，不是单条规则。低于阈值时提醒，更低时强制恢复睡眠。",
                icon: "battery.50",
                tint: AppTheme.warning
            )

            Toggle(isOn: Binding(
                get: { model.settings.lowBatteryProtectionEnabled },
                set: { model.setLowBatteryProtectionEnabled($0) }
            )) {
                Text("启用低电量保护")
                    .font(.system(size: 12.5, weight: .semibold))
            }
            .toggleStyle(.switch)
            .controlSize(.small)

            HStack(spacing: 8) {
                Image(systemName: model.currentState.power == .ac ? "bolt.fill" : "battery.75")
                    .foregroundStyle(model.currentState.power == .ac ? AppTheme.power : AppTheme.success)
                Text("当前电量：\(model.effectiveBatteryPercent.map { "\($0)%" } ?? "未知")")
                    .font(.system(size: 11.5, weight: .medium))
                if model.simulatedBatteryEnabled {
                    StatusBadge(text: "模拟中", color: AppTheme.warning, icon: "flask")
                }
                if model.lowBatteryForced {
                    StatusBadge(text: "保护生效中", color: AppTheme.danger, icon: "exclamationmark")
                }
                Spacer()
                if model.currentState.power == .ac {
                    Text("当前插电，低电量规则不会触发")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                }
            }

            VStack(spacing: 8) {
                thresholdRow(
                    title: "预警阈值",
                    value: model.settings.lowBatteryWarningPercent,
                    range: 10...95,
                    disabled: !model.settings.lowBatteryProtectionEnabled,
                    note: "当前策略可能阻止睡眠时发送系统通知"
                ) { model.setLowBatteryWarningPercent($0) }

                thresholdRow(
                    title: "强制睡眠阈值",
                    value: model.settings.lowBatteryCriticalPercent,
                    range: 1...max(1, model.settings.lowBatteryWarningPercent - 5),
                    disabled: !model.settings.lowBatteryProtectionEnabled,
                    note: "低于此值强制接管并让 Mac 睡眠"
                ) { model.setLowBatteryCriticalPercent($0) }
            }

            Text("预警只在电池供电、当前规则或合盖预置可能阻止睡眠时发送。强制睡眠在低于强制阈值时触发，不依赖当前规则；接上电源或电量回升到强制阈值以上 5% 后解除。")
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            SoftDivider()

            VStack(alignment: .leading, spacing: 8) {
                Toggle(isOn: Binding(
                    get: { model.simulatedBatteryEnabled },
                    set: { model.setSimulatedBatteryEnabled($0) }
                )) {
                    HStack(spacing: 7) {
                        Image(systemName: "flask.fill")
                            .foregroundStyle(AppTheme.info)
                        Text("使用模拟电量（仅验证用）")
                            .font(.system(size: 12, weight: .semibold))
                    }
                }
                .toggleStyle(.switch)
                .controlSize(.small)

                if model.simulatedBatteryEnabled {
                    HStack(spacing: 10) {
                        Stepper(value: Binding(
                            get: { model.simulatedBatteryPercent },
                            set: { model.setSimulatedBatteryPercent($0) }
                        ), in: 1...100, step: 1) {
                            Text("模拟电量：\(model.simulatedBatteryPercent)%")
                                .font(.system(size: 11.5, weight: .medium))
                                .monospacedDigit()
                        }
                        .controlSize(.small)
                        .frame(width: 210)
                        HStack(spacing: 5) {
                            ForEach([5, 10, 15, 20], id: \.self) { value in
                                Button("\(value)%") {
                                    model.setSimulatedBatteryPercent(value)
                                }
                                .buttonStyle(SoftButtonStyle(tint: AppTheme.info))
                            }
                        }
                    }
                }

                Text("模拟电量每次启动应用自动关闭，不会写入配置。只有在电池供电时才会参与判断；当前插电时请先拔掉电源再验证。")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .cardStyle(radius: 17, padding: 16)
    }

    private func thresholdRow(
        title: String,
        value: Int,
        range: ClosedRange<Int>,
        disabled: Bool,
        note: String,
        onChange: @escaping (Int) -> Void
    ) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
                .frame(width: 90, alignment: .leading)
            Stepper(value: Binding(
                get: { value },
                set: { onChange($0) }
            ), in: range, step: 1) {
                Text("\(value)%")
                    .font(.system(size: 12, weight: .bold))
                    .monospacedDigit()
                    .frame(width: 46, alignment: .leading)
            }
            .controlSize(.small)
            .disabled(disabled)
            .opacity(disabled ? 0.5 : 1)
            Text(note)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
    }

    // MARK: 启动与后台

    private var startupSection: some View {
        VStack(alignment: .leading, spacing: 11) {
            SectionHeading(
                title: "启动与后台",
                subtitle: "登录后在菜单栏自动运行；崩溃兜底看门狗独立于主应用。",
                icon: "power",
                tint: AppTheme.success
            )

            Toggle(isOn: Binding(
                get: { model.settings.launchAtLogin },
                set: { model.setLaunchAtLogin($0) }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("登录时自动启动")
                        .font(.system(size: 12.5, weight: .semibold))
                    Text("使用当前应用的位置，登录后自动出现在菜单栏。")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
            }
            .toggleStyle(.switch)
            .controlSize(.small)

            HStack(spacing: 8) {
                Image(systemName: "heart.text.square.fill")
                    .foregroundStyle(AppTheme.info)
                Text("崩溃兜底看门狗")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                if model.permissionStatus == .installed {
                    StatusBadge(text: "已启用", color: AppTheme.success, icon: "checkmark")
                } else {
                    StatusBadge(text: "安装权限组件后启用", color: AppTheme.warning, icon: "clock")
                }
            }
            Text("主应用每 5 秒写一次心跳。若约 30 秒没有心跳且系统仍处于全局禁用睡眠状态，看门狗会自动把全局禁睡恢复为 0，并写入日志。")
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if model.agentMessages.contains(where: { $0.contains("失败") }) {
                Text("部分后台项配置失败，详情请查看运行日志。")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(AppTheme.danger)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .cardStyle(radius: 17, padding: 16)
    }

    // MARK: 菜单栏

    private var menuBarSection: some View {
        VStack(alignment: .leading, spacing: 11) {
            SectionHeading(
                title: "菜单栏",
                subtitle: "点击打开，或让鼠标悬停自动打开面板。",
                icon: "menubar.rectangle",
                tint: AppTheme.info
            )

            Toggle(isOn: Binding(
                get: { model.settings.menuBarHoverOpen },
                set: { model.setMenuBarHoverOpen($0) }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("鼠标悬停打开菜单栏面板")
                        .font(.system(size: 12.5, weight: .semibold))
                    Text("停留 0.3 秒自动打开；焦点离开面板 1.2 秒后自动收起。点击打开的面板仍由点击关闭。")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .toggleStyle(.switch)
            .controlSize(.small)

            Text("关闭时只响应点击；右键始终保留原生菜单。")
                .font(.system(size: 10.5))
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .cardStyle(radius: 17, padding: 16)
    }

    // MARK: 权限组件

    private var permissionSection: some View {
        VStack(alignment: .leading, spacing: 11) {
            SectionHeading(
                title: "本地权限组件",
                subtitle: "首次授权一次，之后切换策略不再弹密码。",
                icon: "lock.shield.fill",
                tint: AppTheme.warning
            )

            HStack(spacing: 9) {
                Circle()
                    .fill(permissionColor)
                    .frame(width: 8, height: 8)
                Text(permissionStatusText)
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                if model.isInstallingPermissions {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.mini)
                        Text("等待管理员授权…")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Button(model.permissionStatus == .installed ? "重新安装" : "安装权限组件") {
                        model.installPrivileges()
                    }
                    .buttonStyle(PrimaryButtonStyle(tint: AppTheme.warning))
                }
            }

            if let message = model.permissionMessage, !message.isEmpty {
                Text(message)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(AppTheme.danger)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Text("授权只写入一个固定的本地助手入口；应用通过标准输入发送结构化的电源设置请求，助手逐项校验取值范围后才调用系统电源工具。不会开放任意管理员命令，也不会联网。")
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .cardStyle(radius: 17, padding: 16)
    }

    private var permissionColor: Color {
        switch model.permissionStatus {
        case .installed: return AppTheme.success
        case .checking: return AppTheme.info
        case .notInstalled, .needsReinstall: return AppTheme.warning
        case .failed: return AppTheme.danger
        }
    }

    private var permissionStatusText: String {
        switch model.permissionStatus {
        case .checking: return "正在检查…"
        case .notInstalled: return "尚未安装"
        case .installed: return "已安装，可以使用"
        case .needsReinstall: return "版本不匹配，需要重新安装"
        case .failed(let message): return "检查失败：\(message)"
        }
    }

    // MARK: 系统基准

    private var baselineSection: some View {
        VStack(alignment: .leading, spacing: 11) {
            SectionHeading(
                title: "系统基准",
                subtitle: "首次启动时采集；暂停、退出或组合未覆盖时恢复到这里。",
                icon: "arrow.counterclockwise.circle.fill",
                tint: AppTheme.info
            )

            if let baseline = model.settings.baseline {
                VStack(alignment: .leading, spacing: 6) {
                    baselineRow(label: "插电", value: baseline.ac, icon: "bolt.fill", tint: AppTheme.power)
                    baselineRow(label: "电池", value: baseline.battery, icon: "battery.75", tint: AppTheme.success)
                }
                HStack(spacing: 8) {
                    Text("采集时间：\(Self.dateFormatter.string(from: baseline.capturedAt))")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    if baseline.sleepDisabledAtCapture {
                        StatusBadge(text: "采集时全局禁睡为开", color: AppTheme.warning, icon: "exclamationmark")
                    }
                    Spacer()
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([model.configStore.fileURL])
                    } label: {
                        Label("配置文件", systemImage: "doc")
                    }
                    .buttonStyle(SoftButtonStyle(tint: .secondary))
                }
                Text("全局禁用睡眠不会作为基准保留：暂停、退出、启动对账时始终恢复为关。")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("尚未采集系统基准。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }
        }
        .cardStyle(radius: 17, padding: 16)
    }

    private func baselineRow(label: String, value: SourceSettings, icon: String, tint: Color) -> some View {
        HStack(spacing: 7) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 16)
            Text(label)
                .font(.system(size: 11.5, weight: .semibold))
                .frame(width: 34, alignment: .leading)
            Text("睡眠 \(value.sleep) 分钟 · 关屏 \(value.displaySleep) 分钟 · 网络唤醒\(value.womp == 1 ? "开" : "关")")
                .font(.system(size: 11))
                .foregroundStyle(.primary.opacity(0.82))
        }
    }

    // MARK: 关于

    private var aboutSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeading(
                title: "关于",
                subtitle: "本机自用工具，不联网、不收集数据。",
                icon: "info.circle.fill",
                tint: .secondary
            )

            HStack(spacing: 14) {
                Text("版本 \(model.appVersion)")
                Text("·")
                Text(architectureLabel)
                Text("·")
                Text("不联网")
                Spacer()
                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([AppPaths.logsDirectory])
                } label: {
                    Label("日志目录", systemImage: "folder")
                }
                .buttonStyle(SoftButtonStyle(tint: .secondary))
            }
            .font(.system(size: 11))
            .foregroundStyle(.secondary)

            Text("配置目录：\(AppPaths.dataDirectory.path)")
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
        }
        .cardStyle(radius: 17, padding: 16)
    }

    private var architectureLabel: String {
        #if arch(x86_64)
        return "Intel x86_64"
        #elseif arch(arm64)
        return "Apple 芯片"
        #else
        return "未知架构"
        #endif
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()
}
