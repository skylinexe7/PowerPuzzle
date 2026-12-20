import SwiftUI
import PowerPuzzleCore

struct RuleSidebarView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            TemporaryHoldCardView(model: model)
            CoverageOverviewView(model: model)
            rulesCard
        }
        .padding(.bottom, 18)
    }

    private var rulesCard: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .firstTextBaseline) {
                SectionHeading(
                    title: "规则列表",
                    subtitle: "启用的规则会在对应组合命中后执行。",
                    icon: "list.bullet.rectangle.fill",
                    tint: AppTheme.success
                )
                Spacer(minLength: 6)
                Text("\(model.settings.rules.count) 条")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule(style: .continuous).fill(Color.primary.opacity(0.05)))
                    .fixedSize()
            }

            if model.settings.rules.isEmpty {
                EmptyStateView(
                    icon: "puzzlepiece.extension",
                    title: "还没有规则",
                    message: "在上方拖动积木拼出第一条规则。\n没有规则的组合会使用系统默认策略。"
                )
            } else {
                LazyVStack(spacing: 10) {
                    ForEach(model.settings.rules) { rule in
                        RuleCardView(model: model, rule: rule)
                    }
                }
            }
        }
        .cardStyle(radius: 18, padding: 15)
    }
}

// MARK: - 覆盖总览

struct CoverageOverviewView: View {
    @ObservedObject var model: AppModel

    private var combos: [RuleCombo] {
        PowerSource.allCases.flatMap { power in
            LidState.allCases.flatMap { lid in
                [true, false].map { hasDisplay in
                    RuleCombo(power: power, lid: lid, hasExternalDisplay: hasDisplay)
                }
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .firstTextBaseline) {
                SectionHeading(
                    title: "覆盖总览",
                    subtitle: "8 种组合里，已启用的规则覆盖了多少；未覆盖的组合走系统默认。",
                    icon: "square.grid.2x2.fill",
                    tint: AppTheme.info
                )
                Spacer(minLength: 6)
                VStack(alignment: .trailing, spacing: 0) {
                    Text("\(RuleCatalog.coveredCount(in: model.settings.rules)) / 8")
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                    Text("已覆盖")
                        .font(.system(size: 9.5))
                        .foregroundStyle(.tertiary)
                }
                .fixedSize()
            }

            LazyVGrid(
                columns: [GridItem(.flexible(), spacing: 7), GridItem(.flexible(), spacing: 7)],
                spacing: 7
            ) {
                ForEach(combos, id: \.self) { combo in
                    CoverageCell(model: model, combo: combo)
                }
            }
        }
        .cardStyle(radius: 18, padding: 15)
    }
}

private struct CoverageCell: View {
    @ObservedObject var model: AppModel
    let combo: RuleCombo

    private var enabledRule: Rule? {
        RuleCatalog.enabledRule(in: model.settings.rules, for: combo)
    }

    private var disabledRule: Rule? {
        guard enabledRule == nil else { return nil }
        return RuleCatalog.anyRule(in: model.settings.rules, for: combo)
    }

    private var isCurrent: Bool {
        model.currentState.combo == combo
    }

    private var isActive: Bool {
        guard model.executionState == .applied else { return false }
        return model.activeRule?.combo == combo
    }

    private var statusText: String {
        if let enabledRule { return enabledRule.sleep.summary }
        if disabledRule != nil { return "已停用 · 系统默认" }
        return "系统默认"
    }

    private var borderColor: Color {
        if isCurrent { return .accentColor }
        if enabledRule != nil { return AppTheme.success.opacity(isActive ? 0.65 : 0.25) }
        return Color.primary.opacity(0.13)
    }

    private var fillColor: Color {
        if enabledRule != nil { return AppTheme.success.opacity(isActive ? 0.12 : 0.055) }
        return Color.primary.opacity(0.025)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Circle().fill(AppTheme.power).frame(width: 5, height: 5)
                Circle().fill(AppTheme.lid).frame(width: 5, height: 5)
                Circle().fill(AppTheme.display).frame(width: 5, height: 5)
                Text(combo.compactLabel)
                    .font(.system(size: 10.5, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                if isCurrent {
                    Image(systemName: "location.fill")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(Color.accentColor)
                } else if isActive {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(AppTheme.success)
                }
            }
            Text(statusText)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(enabledRule == nil ? .tertiary : .secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, minHeight: 49, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(fillColor))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(
                    borderColor,
                    style: StrokeStyle(lineWidth: isCurrent ? 1.6 : 0.9, dash: enabledRule == nil && !isCurrent ? [4, 3] : [])
                )
        )
        .help("\(combo.label)\n\(enabledRule?.displayName ?? (disabledRule?.displayName ?? "系统默认"))\n\(statusText)")
        .animation(.easeInOut(duration: 0.2), value: isCurrent)
        .animation(.easeInOut(duration: 0.2), value: isActive)
    }
}

// MARK: - 规则卡片

private struct RuleCardView: View {
    @ObservedObject var model: AppModel
    let rule: Rule
    @State private var showDeleteConfirm = false

    private var status: RuleRunStatus { model.ruleRunStatus(for: rule) }

    private var accent: Color {
        switch status {
        case .active: return AppTheme.success
        case .needsPermission, .lowBatteryProtected: return AppTheme.warning
        case .failed: return AppTheme.danger
        case .switching: return AppTheme.info
        case .inactive: return .accentColor
        }
    }

    private var highlighted: Bool {
        status != .inactive
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(rule.displayName)
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .lineLimit(1)
                        if let badge = status.badgeText {
                            StatusBadge(
                                text: badge,
                                color: accent,
                                icon: status == .active ? "bolt.fill" : (status == .failed ? "exclamationmark" : "clock")
                            )
                        }
                    }
                    Text(rule.combo.label)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Toggle("", isOn: Binding(
                    get: { rule.isEnabled },
                    set: { model.setRuleEnabled(rule.id, $0) }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
                .help(rule.isEnabled ? "停用规则" : "启用规则")
                .accessibilityLabel("\(rule.displayName) 启用状态")
            }

            VStack(alignment: .leading, spacing: 4) {
                policyLine(icon: "moon.fill", text: rule.sleep.summary, tint: AppTheme.info)
                policyLine(icon: "display", text: rule.displaySleep.summary, tint: AppTheme.display)
                policyLine(
                    icon: "wifi",
                    text: rule.power == .battery ? "电池组合不使用网络唤醒" : (rule.wakeOnNetwork ? "允许网络唤醒" : "不允许网络唤醒"),
                    tint: rule.power == .battery ? .secondary : AppTheme.lid
                )
            }

            HStack(spacing: 7) {
                if status == .active {
                    Text("已应用到系统")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(AppTheme.success)
                } else if status == .needsPermission {
                    Text("安装权限后才会更改系统")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(AppTheme.warning)
                } else if status == .lowBatteryProtected {
                    Text("低电量保护正在接管")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(AppTheme.warning)
                } else if !rule.isEnabled {
                    Text("已停用")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.tertiary)
                }
                Spacer(minLength: 0)
                Button {
                    model.loadRuleForEditing(rule.id)
                } label: {
                    Label("编辑", systemImage: "pencil")
                }
                .buttonStyle(SoftButtonStyle(tint: highlighted ? accent : .secondary))
                .help("把这条规则载入上方拼图")
                Button {
                    showDeleteConfirm = true
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 11, weight: .semibold))
                        .frame(width: 26, height: 24)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.secondary.opacity(0.8))
                .help("删除规则")
            }
        }
        .padding(13)
        .background(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(Color(nsColor: .underPageBackgroundColor).opacity(0.58))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .strokeBorder(highlighted ? accent.opacity(0.65) : Color.primary.opacity(0.08), lineWidth: highlighted ? 1.5 : 1)
        )
        .overlay(alignment: .leading) {
            if highlighted {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(accent)
                    .frame(width: 3)
                    .padding(.vertical, 12)
                    .offset(x: 0.5)
            }
        }
        .opacity(rule.isEnabled ? 1 : 0.76)
        .animation(.easeInOut(duration: 0.2), value: status)
        .confirmationDialog(
            "删除规则「\(rule.displayName)」？",
            isPresented: $showDeleteConfirm,
            titleVisibility: .visible
        ) {
            Button("删除规则", role: .destructive) {
                model.deleteRule(rule.id)
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("删除后，组合「\(rule.combo.label)」将改为使用系统默认策略。")
        }
    }

    private func policyLine(icon: String, text: String, tint: Color) -> some View {
        HStack(spacing: 7) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 15)
            Text(text)
                .font(.system(size: 11))
                .foregroundStyle(.primary.opacity(0.78))
                .lineLimit(1)
        }
    }
}
