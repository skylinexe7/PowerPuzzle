import SwiftUI
import PowerPuzzleCore

private enum SleepChoice: String, CaseIterable, Identifiable {
    case never
    case idle
    case lidClose

    var id: String { rawValue }

    var title: String {
        switch self {
        case .never: return "永不"
        case .idle: return "闲置后"
        case .lidClose: return "合盖立即睡眠"
        }
    }
}

private enum DisplayChoice: String, CaseIterable, Identifiable {
    case never
    case idle

    var id: String { rawValue }

    var title: String {
        switch self {
        case .never: return "永不"
        case .idle: return "闲置后"
        }
    }
}

struct PolicyEditorView: View {
    @ObservedObject var model: AppModel

    private var draft: RuleDraft { model.draft }
    private var isEditing: Bool { draft.editingRuleID != nil }
    private var saveDisabled: Bool { !draft.isComplete }

    private var sleepChoice: SleepChoice {
        switch draft.sleep.kind {
        case .never: return .never
        case .afterMinutes: return .idle
        case .onLidClose: return .lidClose
        }
    }

    private var displayChoice: DisplayChoice {
        draft.displaySleep.kind == .never ? .never : .idle
    }

    private var isNonNativeNeverSleepRule: Bool {
        guard draft.lid == .closed, draft.sleep.kind == .never,
              let power = draft.power, let hasDisplay = draft.hasExternalDisplay else {
            return false
        }
        return !((power == .ac) && hasDisplay)
    }

    private var isNativeNeverSleepRule: Bool {
        draft.lid == .closed && draft.sleep.kind == .never &&
            draft.power == .ac && draft.hasExternalDisplay == true
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeading(
                title: isEditing ? "修改策略" : "选择策略",
                subtitle: "这条规则命中后，系统怎么睡、怎么关屏、能不能被网络唤醒。",
                icon: "slider.horizontal.3",
                tint: AppTheme.info
            )

            VStack(alignment: .leading, spacing: 14) {
                nameRow
                SoftDivider()
                sleepRow
                SoftDivider()
                displayRow
                SoftDivider()
                wakeRow
                if isNonNativeNeverSleepRule {
                    warningCard(
                        icon: "exclamationmark.triangle.fill",
                        tint: AppTheme.warning,
                        text: "这条规则会靠「全局禁用睡眠」让 Mac 合盖保持清醒；装包或离开前请先暂停规则。"
                    )
                } else if isNativeNeverSleepRule {
                    warningCard(
                        icon: "checkmark.shield.fill",
                        tint: AppTheme.success,
                        text: "这是原生合盖主机组合：只设置插电不闲置睡眠，不启用全局禁用睡眠。"
                    )
                }
                if draft.lid == .open, draft.sleep.kind == .onLidClose {
                    warningCard(
                        icon: "info.circle.fill",
                        tint: AppTheme.info,
                        text: "「合盖立即睡眠」只对合盖组合生效。当前是开盖组合，请改用「永不」或「闲置后」。"
                    )
                }
                if draft.lid == .closed,
                   draft.sleep.kind == .afterMinutes,
                   let power = draft.power,
                   let hasDisplay = draft.hasExternalDisplay,
                   !(power == .ac && hasDisplay) {
                    warningCard(
                        icon: "info.circle.fill",
                        tint: AppTheme.info,
                        text: "这个合盖组合不是原生 clamshell；合上盖子时系统会直接睡眠，「闲置后」的定时无法在合盖后继续生效。若希望合盖保持清醒，请选择「永不」。"
                    )
                }
            }

            HStack(spacing: 9) {
                Spacer()
                if isEditing {
                    Button("取消编辑") {
                        withAnimation(.spring(response: 0.32, dampingFraction: 0.78)) {
                            model.cancelEditing()
                        }
                    }
                    .buttonStyle(SoftButtonStyle(tint: .secondary))
                }
                Button(isEditing ? "保存修改" : "保存规则") {
                    model.saveDraft()
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(saveDisabled)
                .opacity(saveDisabled ? 0.5 : 1)
                .help("保存后立即匹配当前状态")
            }
        }
        .cardStyle(radius: 18, padding: 17, tint: nil)
        .transition(.asymmetric(
            insertion: .move(edge: .bottom).combined(with: .opacity),
            removal: .opacity
        ))
    }

    // MARK: 名称

    private var nameRow: some View {
        HStack(spacing: 10) {
            Text("规则名称")
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 64, alignment: .leading)
            TextField("可选，例如：合盖主机、装包防发热", text: $model.draft.name)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12))
            if let combo = draft.combo {
                Text(combo.label)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule(style: .continuous).fill(Color.primary.opacity(0.05)))
                    .lineLimit(1)
                    .fixedSize()
            }
        }
    }

    // MARK: 睡眠

    private var sleepRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 10) {
                Text("睡眠")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 64, alignment: .leading)
                HStack(spacing: 6) {
                    ForEach(SleepChoice.allCases) { choice in
                        let disabled = choice == .lidClose && draft.lid != .closed
                        PolicyOptionPill(
                            title: choice.title,
                            isSelected: sleepChoice == choice,
                            tint: AppTheme.info,
                            disabled: disabled,
                            help: disabled ? "仅合盖组合可用；开盖组合请选择其他选项" : nil
                        ) {
                            switch choice {
                            case .never:
                                model.setDraftSleepPolicy(.never)
                            case .idle:
                                let minutes = allowedSleepMinutes.contains(draft.sleep.minutes ?? 5) ? (draft.sleep.minutes ?? 5) : 5
                                model.setDraftSleepPolicy(.after(minutes: minutes))
                            case .lidClose:
                                model.setDraftSleepPolicy(.onLidClose)
                            }
                        }
                    }
                    if sleepChoice == .idle {
                        minutePicker(
                            minutes: draft.sleep.minutes ?? 5,
                            tint: AppTheme.info
                        ) { minutes in
                            model.setDraftSleepPolicy(.after(minutes: minutes))
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            explanation("永不：不因闲置进入系统睡眠。闲置后：达到所选分钟数进入睡眠。合盖立即睡眠：合上盖的瞬间处理（仅合盖组合可用）。")
        }
    }

    private var displayRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 10) {
                Text("关屏")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 64, alignment: .leading)
                HStack(spacing: 6) {
                    ForEach(DisplayChoice.allCases) { choice in
                        PolicyOptionPill(
                            title: choice.title,
                            isSelected: displayChoice == choice,
                            tint: AppTheme.display,
                            disabled: false,
                            help: nil
                        ) {
                            switch choice {
                            case .never:
                                model.setDraftDisplaySleepPolicy(.never)
                            case .idle:
                                let minutes = allowedSleepMinutes.contains(draft.displaySleep.minutes ?? 5) ? (draft.displaySleep.minutes ?? 5) : 5
                                model.setDraftDisplaySleepPolicy(.after(minutes: minutes))
                            }
                        }
                    }
                    if displayChoice == .idle {
                        minutePicker(
                            minutes: draft.displaySleep.minutes ?? 5,
                            tint: AppTheme.display
                        ) { minutes in
                            model.setDraftDisplaySleepPolicy(.after(minutes: minutes))
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            explanation("只关闭显示器，不让系统进入睡眠；与上面的睡眠策略互不替代。")
        }
    }

    private func minutePicker(minutes: Int, tint: Color, onSelect: @escaping (Int) -> Void) -> some View {
        Picker("", selection: Binding(
            get: { minutes },
            set: { onSelect($0) }
        )) {
            ForEach(allowedSleepMinutes, id: \.self) { value in
                Text("\(value) 分钟").tag(value)
            }
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .frame(width: 92)
        .help("选择闲置分钟数")
    }

    // MARK: 网络唤醒

    private var wakeRow: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .center, spacing: 10) {
                Text("网络唤醒")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 64, alignment: .leading)
                Toggle("", isOn: Binding(
                    get: { draft.wakeOnNetwork && draft.power != .battery },
                    set: { model.setDraftWakeOnNetwork($0) }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .disabled(draft.power == .battery)
                .help(draft.power == .battery ? "电池组合不使用网络唤醒" : "允许网络唤醒 Mac")
                Text(draft.power == .battery ? "电池组合不使用此项，已固定关闭" : (draft.wakeOnNetwork ? "允许网络唤醒" : "不允许网络唤醒"))
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(draft.power == .battery ? Color.secondary : Color.primary.opacity(0.85))
                Spacer(minLength: 0)
            }
            explanation("仅对插电组合有意义；电池组合不可用，会被保存为关闭。")
        }
    }

    private func explanation(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10.5))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.leading, 74)
    }

    private func warningCard(icon: String, tint: Color, text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(tint)
            Text(text)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.primary.opacity(0.82))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(tint.opacity(0.08)))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(tint.opacity(0.18), lineWidth: 1))
    }
}

struct PolicyOptionPill: View {
    let title: String
    let isSelected: Bool
    let tint: Color
    let disabled: Bool
    let help: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(isSelected ? Color.white : tint)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    Capsule(style: .continuous)
                        .fill(isSelected ? tint : tint.opacity(0.08))
                )
                .overlay(
                    Capsule(style: .continuous)
                        .stroke(tint.opacity(isSelected ? 0 : 0.22), lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.36 : 1)
        .help(help ?? "")
    }
}
