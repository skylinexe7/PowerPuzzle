import SwiftUI
import PowerPuzzleCore

/// 始终可见的合盖布防状态，回答“现在合上盖子会发生什么”。
struct DeploymentStripView: View {
    @ObservedObject var model: AppModel

    private var deployment: DeploymentInfo { model.deploymentInfo }

    private var tint: Color {
        if deployment.isLowBatteryOverridden { return AppTheme.danger }
        if deployment.warning != nil { return AppTheme.warning }
        if deployment.isPaused { return AppTheme.warning }
        if deployment.isNeverSleep, deployment.isNativeClamshell { return AppTheme.success }
        if deployment.targetRuleID != nil { return AppTheme.info }
        return .secondary
    }

    private var headline: String {
        if deployment.isPaused {
            return "已暂停，合盖遵循系统默认"
        }
        return "现在合盖将：\(deployment.summary)"
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: deployment.isPaused ? "pause.circle.fill" : "eye.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(tint)
            Text("合盖预演")
                .font(.system(size: 10.5, weight: .bold))
                .foregroundStyle(.secondary)
            Text(headline)
                .font(.system(size: 12.5, weight: .bold))
                .foregroundStyle(deployment.isPaused ? .secondary : tint)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            if deployment.requiresGlobalSleepDisabled {
                StatusBadge(text: "会开启全局禁用睡眠", color: AppTheme.warning, icon: "exclamationmark.triangle.fill")
            } else if deployment.isNeverSleep, deployment.isNativeClamshell, !deployment.isPaused {
                StatusBadge(text: "原生合盖，不开启全局禁睡", color: AppTheme.success, icon: "checkmark")
            }
            Spacer(minLength: 8)
            if let warning = deployment.warning {
                Text(warning)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(AppTheme.warning)
                    .lineLimit(1)
            } else if let name = deployment.targetRuleName, !deployment.isPaused {
                Text(name)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(tint.opacity(0.065))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(tint.opacity(0.20), lineWidth: 1)
        )
        .help(tooltip)
    }

    private var tooltip: String {
        var lines = ["合盖预演基于当前供电、当前外接屏，预判合盖后的组合。"]
        if let name = deployment.targetRuleName {
            lines.append("预测命中规则：\(name)")
        } else if deployment.isPaused {
            lines.append("当前已暂停，不执行任何规则。")
        } else {
            lines.append("预测组合没有启用规则，合盖后遵循系统默认。")
        }
        if let warning = deployment.warning {
            lines.append(warning)
        }
        if let causesSleep = model.appleClamshellCausesSleep {
            lines.append("系统当前报告：\(causesSleep ? "合盖会导致睡眠" : "合盖不会导致睡眠")")
        }
        return lines.joined(separator: "\n")
    }
}
