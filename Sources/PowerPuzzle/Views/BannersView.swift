import SwiftUI
import PowerPuzzleCore

struct BannerCard<Actions: View>: View {
    let icon: String
    let title: String
    let message: String?
    let tint: Color
    @ViewBuilder var actions: () -> Actions

    var body: some View {
        HStack(alignment: .top, spacing: 11) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 26, height: 26)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(tint.opacity(0.14)))
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 12.5, weight: .bold))
                if let message, !message.isEmpty {
                    Text(message)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
            }
            Spacer(minLength: 8)
            actions()
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(tint.opacity(0.075))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .stroke(tint.opacity(0.22), lineWidth: 1)
        )
    }
}

struct BannersView: View {
    @ObservedObject var model: AppModel
    let onShowLogs: () -> Void
    let onShowSettings: () -> Void

    var body: some View {
        VStack(spacing: 9) {
            pauseBanner
            permissionBanner
            failureBanner
            lowBatteryBanner
            autoMatchBanner
            installedPermissionMessageBanner
            startupNoticeBanner
            persistenceErrorBanner
        }
    }

    @ViewBuilder
    private var pauseBanner: some View {
        if model.isPaused {
            BannerCard(
                icon: "pause.circle.fill",
                title: "已暂停规则",
                message: "当前系统使用默认电源策略，所有规则暂不执行。",
                tint: AppTheme.warning
            ) {
                Button("恢复规则") { model.setPaused(false) }
                    .buttonStyle(BannerButtonStyle(tint: AppTheme.success, filled: true))
            }
        }
    }

    @ViewBuilder
    private var permissionBanner: some View {
        if model.permissionStatus != .installed, model.permissionStatus != .checking {
            let reinstall = model.permissionStatus == .needsReinstall
            BannerCard(
                icon: "lock.shield.fill",
                title: reinstall ? "需要重新安装本地权限组件" : "安装本地权限组件",
                message: permissionBannerMessage,
                tint: AppTheme.warning
            ) {
                if model.isInstallingPermissions {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.mini)
                        Text("等待管理员授权…")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Button(reinstall ? "重新安装" : "安装权限组件") {
                        model.installPrivileges()
                    }
                    .buttonStyle(BannerButtonStyle(tint: AppTheme.warning, filled: true))
                }
            }
        }
    }

    private var permissionBannerMessage: String {
        var text = "只首次需要管理员密码，之后切换策略不再询问。组件只接受固定的电源设置请求，不授予任意管理员命令。"
        if let message = model.permissionMessage, !message.isEmpty {
            text += "\n" + message
        }
        return text
    }

    @ViewBuilder
    private var failureBanner: some View {
        if let failure = model.executionState.failureMessage {
            BannerCard(
                icon: "exclamationmark.triangle.fill",
                title: "策略执行失败",
                message: failure,
                tint: AppTheme.danger
            ) {
                HStack(spacing: 7) {
                    Button("重试") { model.retryApply() }
                        .buttonStyle(BannerButtonStyle(tint: AppTheme.danger, filled: true))
                    Button("查看日志", action: onShowLogs)
                        .buttonStyle(BannerButtonStyle(tint: AppTheme.danger, filled: false))
                }
            }
        }
    }

    @ViewBuilder
    private var lowBatteryBanner: some View {
        if let warning = model.lowBatteryWarning {
            let tint = model.lowBatteryForced ? AppTheme.danger : AppTheme.warning
            BannerCard(
                icon: model.lowBatteryForced ? "battery.0" : "battery.25",
                title: model.lowBatteryForced ? "低电量保护已触发" : "低电量提醒",
                message: warning,
                tint: tint
            ) {
                Button("设置") { onShowSettings() }
                    .buttonStyle(BannerButtonStyle(tint: tint, filled: false))
            }
        }
    }

    @ViewBuilder
    private var autoMatchBanner: some View {
        if let notice = model.autoMatchNotice, !notice.isEmpty {
            BannerCard(
                icon: "arrow.triangle.2.circlepath",
                title: "已自动匹配已有规则",
                message: notice,
                tint: AppTheme.info
            ) {
                Button {
                    model.dismissAutoMatchNotice()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var installedPermissionMessageBanner: some View {
        if model.permissionStatus == .installed, let message = model.permissionMessage, !message.isEmpty {
            BannerCard(
                icon: "exclamationmark.triangle.fill",
                title: "权限组件需要处理",
                message: message,
                tint: AppTheme.danger
            ) {
                HStack(spacing: 7) {
                    Button("重新安装") { model.installPrivileges() }
                        .buttonStyle(BannerButtonStyle(tint: AppTheme.danger, filled: true))
                    Button {
                        model.dismissPermissionMessage()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .bold))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder
    private var startupNoticeBanner: some View {
        if let notice = model.startupNotice, !notice.isEmpty {
            BannerCard(
                icon: "checkmark.seal.fill",
                title: "已完成",
                message: notice,
                tint: AppTheme.info
            ) {
                Button {
                    model.dismissStartupNotice()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var persistenceErrorBanner: some View {
        if let error = model.persistenceError, !error.isEmpty {
            BannerCard(
                icon: "externaldrive.badge.exclamationmark",
                title: "配置保存失败",
                message: error,
                tint: AppTheme.danger
            ) {
                Button {
                    model.dismissPersistenceError()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }
        }
    }
}

struct BannerButtonStyle: ButtonStyle {
    let tint: Color
    var filled: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(filled ? Color.white : tint)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule(style: .continuous).fill(filled ? tint.opacity(configuration.isPressed ? 0.75 : 1) : tint.opacity(configuration.isPressed ? 0.20 : 0.10)))
            .overlay(Capsule(style: .continuous).stroke(filled ? Color.clear : tint.opacity(0.25), lineWidth: 1))
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
    }
}
