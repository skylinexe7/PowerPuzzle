import SwiftUI
import PowerPuzzleCore

enum MainTab {
    case strategy
    case flow
    case fan
}

struct TopBarView: View {
    @ObservedObject var model: AppModel
    @Binding var selectedTab: MainTab
    let onShowLogs: () -> Void
    let onShowSettings: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(red: 0.13, green: 0.48, blue: 0.95), Color(red: 0.46, green: 0.28, blue: 0.88)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                Image(systemName: "puzzlepiece.extension.fill")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: 44, height: 44)
            .shadow(color: Color.accentColor.opacity(0.25), radius: 8, x: 0, y: 4)

            VStack(alignment: .leading, spacing: 2) {
                Text("PowerPuzzle")
                    .font(.system(size: 23, weight: .bold, design: .rounded))
                HStack(spacing: 6) {
                    TopTabButton(
                        title: "策略",
                        icon: "puzzlepiece.extension",
                        tint: AppTheme.power,
                        selected: selectedTab == .strategy
                    ) { selectedTab = .strategy }
                    TopTabButton(
                        title: "功率流",
                        icon: "chart.xyaxis.line",
                        tint: AppTheme.info,
                        selected: selectedTab == .flow
                    ) { selectedTab = .flow }
                    TopTabButton(
                        title: "风扇",
                        icon: "fanblades",
                        tint: AppTheme.warning,
                        selected: selectedTab == .fan
                    ) { selectedTab = .fan }
                    if model.isSwitchPending {
                        HStack(spacing: 4) {
                            ProgressView()
                                .controlSize(.mini)
                                .scaleEffect(0.72)
                            Text("确认中")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            Spacer(minLength: 8)

            HStack(spacing: 6) {
                Text("当前")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.tertiary)
                    .padding(.trailing, 1)
                StateChip(
                    icon: model.currentState.power.iconName,
                    text: model.currentState.power.label,
                    color: AppTheme.power
                )
                StateChip(
                    icon: "laptopcomputer",
                    text: model.currentState.lid.label,
                    color: AppTheme.lid
                )
                StateChip(
                    icon: "display",
                    text: model.currentState.hasExternalDisplay ? "有外接屏" : "无外接屏",
                    color: AppTheme.display
                )
            }

            HStack(spacing: 7) {
                Button {
                    model.togglePause()
                } label: {
                    Label(model.isPaused ? "恢复" : "暂停", systemImage: model.isPaused ? "play.fill" : "pause.fill")
                }
                .buttonStyle(SoftButtonStyle(tint: model.isPaused ? AppTheme.success : AppTheme.warning))
                .help(model.isPaused ? "恢复所有规则" : "暂停所有规则并恢复系统默认")
                .accessibilityLabel(model.isPaused ? "恢复所有规则" : "暂停所有规则")

                Button(action: onShowLogs) {
                    Label("日志", systemImage: "list.bullet.rectangle")
                }
                .buttonStyle(SoftButtonStyle(tint: .secondary))
                .help("查看最近 7 天运行日志")

                Button(action: onShowSettings) {
                    Label("设置", systemImage: "gearshape")
                }
                .buttonStyle(SoftButtonStyle(tint: .secondary))
                .help("打开设置")
            }
        }
    }
}

struct StateChip: View {
    let icon: String
    let text: String
    let color: Color

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(color)
            Text(text)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.primary.opacity(0.88))
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(Capsule(style: .continuous).fill(color.opacity(0.11)))
        .overlay(Capsule(style: .continuous).stroke(color.opacity(0.22), lineWidth: 0.8))
        .fixedSize()
    }
}


struct TopTabButton: View {
    let title: String
    let icon: String
    let tint: Color
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 9.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 10.5, weight: .semibold))
            }
            .foregroundStyle(selected ? tint : .secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                Capsule(style: .continuous)
                    .fill(selected ? tint.opacity(0.13) : Color.clear)
            )
            .overlay(
                Capsule(style: .continuous)
                    .stroke(selected ? tint.opacity(0.25) : Color.primary.opacity(0.08), lineWidth: 0.8)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
