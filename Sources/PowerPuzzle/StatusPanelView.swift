import SwiftUI
import PowerPuzzleCore

struct StatusPanelView: View {
    @ObservedObject var model: AppModel
    let onOpenMain: () -> Void
    let onQuit: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    header
                    if model.permissionStatus != .installed, model.permissionStatus != .checking {
                        permissionRow
                    }
                    if let warning = model.lowBatteryWarning {
                        messageRow(icon: "battery.25", title: "低电量提示", message: warning, tint: AppTheme.warning)
                    }
                    if let failure = model.executionState.failureMessage {
                        messageRow(icon: "exclamationmark.triangle.fill", title: "策略执行失败", message: failure, tint: AppTheme.danger)
                    }
                    PowerFlowCardView(model: model, compact: true)
                    TemporaryHoldCardView(model: model)
                    statusCard
                }
                .padding(14)
            }
            .scrollIndicators(.automatic)
            Divider()
                .opacity(0.45)
            actionButtons
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Color(nsColor: .windowBackgroundColor).opacity(0.55))
        }
        .frame(width: 380, height: 760)
    }

    private var header: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(red: 0.13, green: 0.48, blue: 0.95), Color(red: 0.46, green: 0.28, blue: 0.88)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                Image(systemName: "puzzlepiece.extension.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: 36, height: 36)

            VStack(alignment: .leading, spacing: 2) {
                Text("PowerPuzzle")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                Text("当前 · \(model.currentState.label)")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                Text("规则 · \(activeRuleText)")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            Button(action: onOpenMain) {
                Image(systemName: "macwindow")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 32, height: 32)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.07)))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("打开主界面")
            .accessibilityLabel("打开主界面")
        }
    }

    private var permissionRow: some View {
        let reinstall = model.permissionStatus == .needsReinstall
        return HStack(alignment: .center, spacing: 9) {
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(AppTheme.warning)
            VStack(alignment: .leading, spacing: 2) {
                Text(reinstall ? "需要重新安装本地权限组件" : "安装本地权限组件")
                    .font(.system(size: 12, weight: .bold))
                Text(model.isInstallingPermissions ? "等待管理员授权…" : "首次授权后，规则和合盖不睡眠可用")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            if model.isInstallingPermissions {
                ProgressView().controlSize(.small)
            } else {
                Button(reinstall ? "重新安装" : "安装") {
                    model.installPrivileges()
                }
                .buttonStyle(SoftButtonStyle(tint: AppTheme.warning, filled: true))
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(AppTheme.warning.opacity(0.09))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .stroke(AppTheme.warning.opacity(0.20), lineWidth: 1)
        )
    }

    private func messageRow(icon: String, title: String, message: String, tint: Color) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 11.5, weight: .bold))
                Text(message)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(tint.opacity(0.08)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(tint.opacity(0.2), lineWidth: 1))
    }

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("当前策略", systemImage: "square.stack.3d.up.fill")
                    .font(.system(size: 12.5, weight: .bold))
                Spacer()
                if model.isPaused {
                    StatusBadge(text: "已暂停", color: AppTheme.warning)
                } else if model.isLidHoldActive {
                    StatusBadge(text: "合盖不睡眠", color: AppTheme.lid)
                }
            }

            statusLine("生效规则", activeRuleText)
            statusLine("合盖预演", model.deploymentInfo.summary)
            if let warning = model.deploymentInfo.warning {
                Text(warning)
                    .font(.system(size: 10.5))
                    .foregroundStyle(AppTheme.warning)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .cardStyle(radius: 16, padding: 13)
    }

    private var activeRuleText: String {
        if model.isPaused { return "已暂停 · 系统默认" }
        if let active = model.activeRule { return active.displayName }
        if let matched = model.matchedRule { return "\(matched.displayName)（待执行）" }
        return "系统默认（未覆盖）"
    }

    private func statusLine(_ title: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 56, alignment: .leading)
            Text(value)
                .font(.system(size: 11.5, weight: .semibold))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }

    private var actionButtons: some View {
        HStack(spacing: 8) {
            Button {
                model.togglePause()
            } label: {
                Label(model.isPaused ? "恢复规则" : "暂停规则", systemImage: model.isPaused ? "play.fill" : "pause.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(SoftButtonStyle(tint: model.isPaused ? AppTheme.success : AppTheme.warning, filled: true))

            Button(action: onOpenMain) {
                Label("主界面", systemImage: "macwindow")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(SoftButtonStyle(tint: .secondary))

            Button(action: onQuit) {
                Label("退出", systemImage: "power")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(SoftButtonStyle(tint: .secondary))
        }
    }
}


/// 仅用于开发验收截图：给状态面板加一个可见背景，便于在独立窗口中渲染。
struct StatusPanelSnapshotView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        StatusPanelView(model: model, onOpenMain: {}, onQuit: {})
            .background(Color(nsColor: .windowBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(Color.primary.opacity(0.10), lineWidth: 1)
            )
    }
}
