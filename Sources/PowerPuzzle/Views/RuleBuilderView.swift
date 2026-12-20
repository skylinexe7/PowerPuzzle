import SwiftUI
import PowerPuzzleCore

struct RuleBuilderView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeading(
                title: "规则拼图",
                subtitle: "从下方三列拖动积木到槽位，拼出「供电 × 盖子 × 外接屏」组合，再选策略。",
                icon: "puzzlepiece.extension.fill",
                tint: AppTheme.info
            )
            RuleSlotView(model: model)
            PieceLibraryView(model: model)
            if model.draft.isComplete {
                PolicyEditorView(model: model)
                    .id("policyEditor")
            }
        }
        .animation(.spring(response: 0.40, dampingFraction: 0.84), value: model.draft.isComplete)
        .animation(.spring(response: 0.36, dampingFraction: 0.86), value: model.draft.editingRuleID)
        .padding(.bottom, 18)
    }
}
