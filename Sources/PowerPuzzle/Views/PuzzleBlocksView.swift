import SwiftUI
import UniformTypeIdentifiers
import PowerPuzzleCore

// MARK: - 图标

struct LidGlyph: View {
    let isClosed: Bool
    var color: Color = .primary

    var body: some View {
        ZStack(alignment: .bottom) {
            RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                .stroke(color, lineWidth: 1.5)
                .frame(width: 16, height: isClosed ? 5 : 11)
                .offset(y: isClosed ? -2.5 : -4)
            Capsule(style: .continuous)
                .fill(color)
                .frame(width: 22, height: 2)
                .offset(y: isClosed ? 0 : -1)
        }
        .frame(width: 24, height: 18)
    }
}

struct PieceGlyph: View {
    let piece: DraftPiece
    var size: CGFloat = 16

    var body: some View {
        switch piece {
        case .lid(let state):
            LidGlyph(isClosed: state == .closed)
        case .power(let source):
            Image(systemName: source == .ac ? "bolt.fill" : "battery.75")
                .font(.system(size: size, weight: .semibold))
        case .externalDisplay(let hasDisplay):
            Image(systemName: "display")
                .font(.system(size: size, weight: .semibold))
                .opacity(hasDisplay ? 1 : 0.55)
                .overlay(alignment: .bottomTrailing) {
                    if !hasDisplay {
                        Image(systemName: "minus.circle.fill")
                            .font(.system(size: 8, weight: .bold))
                            .offset(x: 4, y: 4)
                    }
                }
        }
    }
}

// MARK: - 投放代理

struct PieceDropDelegate: DropDelegate {
    @Binding var isTargeted: Bool
    let onDropIdentifier: (String) -> Void

    func validateDrop(info: DropInfo) -> Bool {
        info.hasItemsConforming(to: [.plainText])
    }

    func dropEntered(info: DropInfo) {
        withAnimation(.easeInOut(duration: 0.15)) {
            isTargeted = true
        }
    }

    func dropExited(info: DropInfo) {
        withAnimation(.easeInOut(duration: 0.15)) {
            isTargeted = false
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .copy)
    }

    func performDrop(info: DropInfo) -> Bool {
        withAnimation(.easeInOut(duration: 0.12)) {
            isTargeted = false
        }
        guard let provider = info.itemProviders(for: [.plainText]).first else { return false }
        provider.loadObject(ofClass: NSString.self) { object, _ in
            guard let identifier = object as? String,
                  DraftPiece(identifier: identifier) != nil else { return }
            DispatchQueue.main.async {
                onDropIdentifier(identifier)
            }
        }
        return true
    }
}

// MARK: - 槽位中的积木与占位

struct PuzzleTokenView: View {
    let piece: DraftPiece
    let onRemove: () -> Void

    private var tint: Color { AppTheme.color(for: piece.dimension) }

    var body: some View {
        HStack(spacing: 8) {
            PieceGlyph(piece: piece, size: 14)
                .frame(width: 22)
            Text(piece.label)
                .font(.system(size: 12.5, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            Spacer(minLength: 2)
            Button(action: onRemove) {
                Image(systemName: "xmark")
                    .font(.system(size: 8.5, weight: .heavy))
                    .frame(width: 19, height: 19)
                    .background(Circle().fill(Color.white.opacity(0.20)))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white.opacity(0.95))
            .help("移除这块积木")
            .accessibilityLabel("移除\(piece.label)")
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [tint, tint.opacity(0.82)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .stroke(Color.white.opacity(0.18), lineWidth: 1)
        )
        .shadow(color: tint.opacity(0.28), radius: 7, x: 0, y: 3)
        .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        .onDrag {
            NSItemProvider(object: piece.identifier as NSString)
        }
        .help("可再拖动到下方移除区")
        .transition(.scale(scale: 0.86).combined(with: .opacity))
    }
}

struct SlotPlaceholderView: View {
    let dimension: BlockDimension

    private var tint: Color { AppTheme.color(for: dimension) }
    private var iconName: String {
        switch dimension {
        case .power: return "bolt.fill"
        case .lid: return "laptopcomputer"
        case .externalDisplay: return "display"
        }
    }

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: iconName)
                .font(.system(size: 12, weight: .semibold))
            Text(dimension.title)
                .font(.system(size: 12, weight: .semibold))
        }
        .foregroundStyle(tint.opacity(0.72))
        .frame(maxWidth: .infinity, minHeight: 50)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(tint.opacity(0.045))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(tint.opacity(0.30), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
        )
    }
}

// MARK: - 规则槽位

struct RuleSlotView: View {
    @ObservedObject var model: AppModel
    @State private var isTargeted = false
    @State private var isRemovalTargeted = false

    private var draft: RuleDraft { model.draft }

    private var pieceForPower: DraftPiece? {
        draft.power.map { .power($0) }
    }

    private var pieceForLid: DraftPiece? {
        draft.lid.map { .lid($0) }
    }

    private var pieceForDisplay: DraftPiece? {
        draft.externalDisplay.map { .externalDisplay($0) }
    }

    private var hasAnyPiece: Bool {
        !draft.isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Text("规则槽位")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.secondary)
                if let editingID = draft.editingRuleID,
                   let rule = model.settings.rules.first(where: { $0.id == editingID }) {
                    StatusBadge(text: "正在编辑「\(rule.displayName)」", color: AppTheme.info, icon: "pencil")
                } else if model.draft.isComplete {
                    StatusBadge(text: "拼好了，在下方选择策略", color: AppTheme.success, icon: "checkmark")
                } else {
                    Text("把三块积木拖进来，拼成一条规则")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
                Spacer()
                if hasAnyPiece {
                    Button("清空") {
                        withAnimation(.spring(response: 0.32, dampingFraction: 0.76)) {
                            model.clearDraft()
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .help("清空当前槽位")
                }
            }

            HStack(spacing: 8) {
                slotContent(powerPiece: pieceForPower)
                Text("+")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.tertiary)
                slotContent(lidPiece: pieceForLid)
                Text("+")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.tertiary)
                slotContent(displayPiece: pieceForDisplay)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 82)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(isTargeted ? Color.accentColor.opacity(0.09) : Color(nsColor: .underPageBackgroundColor).opacity(0.70))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(
                        isTargeted ? Color.accentColor.opacity(0.80) : Color.primary.opacity(0.16),
                        style: StrokeStyle(lineWidth: isTargeted ? 1.8 : 1.2, dash: [8, 5])
                    )
            )
            .shadow(color: isTargeted ? Color.accentColor.opacity(0.12) : .clear, radius: 10)
            .animation(.easeInOut(duration: 0.16), value: isTargeted)
            .onDrop(of: [.plainText], delegate: PieceDropDelegate(isTargeted: $isTargeted) { identifier in
                guard let piece = DraftPiece(identifier: identifier) else { return }
                withAnimation(.spring(response: 0.34, dampingFraction: 0.72)) {
                    model.setDraftPiece(piece)
                }
            })

            if hasAnyPiece {
                HStack(spacing: 7) {
                    Image(systemName: "arrow.uturn.backward.circle")
                        .font(.system(size: 11, weight: .semibold))
                    Text("拖出槽位，或点积木上的 × 删除；把积木拖到这里也可以移除")
                        .font(.system(size: 10.5))
                    Spacer()
                }
                .foregroundStyle(isRemovalTargeted ? AppTheme.danger : Color.secondary)
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(isRemovalTargeted ? AppTheme.danger.opacity(0.09) : Color.primary.opacity(0.035))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(AppTheme.danger.opacity(isRemovalTargeted ? 0.50 : 0.16), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                )
                .onDrop(of: [.plainText], delegate: PieceDropDelegate(isTargeted: $isRemovalTargeted) { identifier in
                    guard let piece = DraftPiece(identifier: identifier) else { return }
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.76)) {
                        model.removeDraftPiece(dimension: piece.dimension)
                    }
                })
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    @ViewBuilder
    private func slotContent(powerPiece: DraftPiece?) -> some View {
        if let piece = powerPiece {
            PuzzleTokenView(piece: piece) {
                withAnimation(.spring(response: 0.32, dampingFraction: 0.76)) {
                    model.removeDraftPiece(dimension: .power)
                }
            }
            .id(piece.identifier)
        } else {
            SlotPlaceholderView(dimension: .power)
        }
    }

    @ViewBuilder
    private func slotContent(lidPiece: DraftPiece?) -> some View {
        if let piece = lidPiece {
            PuzzleTokenView(piece: piece) {
                withAnimation(.spring(response: 0.32, dampingFraction: 0.76)) {
                    model.removeDraftPiece(dimension: .lid)
                }
            }
            .id(piece.identifier)
        } else {
            SlotPlaceholderView(dimension: .lid)
        }
    }

    @ViewBuilder
    private func slotContent(displayPiece: DraftPiece?) -> some View {
        if let piece = displayPiece {
            PuzzleTokenView(piece: piece) {
                withAnimation(.spring(response: 0.32, dampingFraction: 0.76)) {
                    model.removeDraftPiece(dimension: .externalDisplay)
                }
            }
            .id(piece.identifier)
        } else {
            SlotPlaceholderView(dimension: .externalDisplay)
        }
    }
}

// MARK: - 三列积木库

struct PieceLibraryView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("积木库")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.secondary)
                Text("拖动任意积木到上方槽位，或点 + 放入")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
                Spacer()
            }
            HStack(alignment: .top, spacing: 10) {
                LibraryColumn(
                    title: "外置显示器",
                    color: AppTheme.display,
                    pieces: [.externalDisplay(true), .externalDisplay(false)],
                    model: model
                )
                LibraryColumn(
                    title: "供电",
                    color: AppTheme.power,
                    pieces: [.power(.ac), .power(.battery)],
                    model: model
                )
                LibraryColumn(
                    title: "盖子",
                    color: AppTheme.lid,
                    pieces: [.lid(.open), .lid(.closed)],
                    model: model
                )
            }
        }
    }
}

private struct LibraryColumn: View {
    let title: String
    let color: Color
    let pieces: [DraftPiece]
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 5) {
                Circle()
                    .fill(color)
                    .frame(width: 6, height: 6)
                Text(title)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(color)
                Spacer()
            }
            ForEach(pieces, id: \.identifier) { piece in
                LibraryBlockView(
                    piece: piece,
                    isSelected: isSelected(piece),
                    tint: color,
                    onInsert: {
                        withAnimation(.spring(response: 0.34, dampingFraction: 0.72)) {
                            model.setDraftPiece(piece)
                        }
                    }
                )
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(color.opacity(0.035))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .stroke(color.opacity(0.14), lineWidth: 1)
        )
    }

    private func isSelected(_ piece: DraftPiece) -> Bool {
        switch piece {
        case .power(let value):
            return model.draft.power == value
        case .lid(let value):
            return model.draft.lid == value
        case .externalDisplay(let value):
            return model.draft.hasExternalDisplay == value
        }
    }
}

private struct LibraryBlockView: View {
    let piece: DraftPiece
    let isSelected: Bool
    let tint: Color
    let onInsert: () -> Void

    var body: some View {
        HStack(spacing: 7) {
            PieceGlyph(piece: piece, size: 13)
                .frame(width: 20)
                .foregroundStyle(tint)
            Text(piece.label)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.primary.opacity(0.90))
                .lineLimit(1)
            Spacer(minLength: 2)
            if isSelected {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(tint)
                    .help("已在规则槽位中")
            } else {
                Button(action: onInsert) {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(tint.opacity(0.78))
                }
                .buttonStyle(.plain)
                .help("放入规则槽")
                .accessibilityLabel("放入\(piece.label)")
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(tint.opacity(isSelected ? 0.14 : 0.07))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .stroke(tint.opacity(isSelected ? 0.42 : 0.14), lineWidth: isSelected ? 1.2 : 0.8)
        )
        .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .onDrag {
            NSItemProvider(object: piece.identifier as NSString)
        }
        .help("拖动到上方规则槽")
    }
}
