import SwiftUI
import PowerPuzzleCore

struct MainView: View {
    @ObservedObject var model: AppModel
    @State private var showingLogs = CommandLine.arguments.contains("--show-logs")
    @State private var showingSettings = CommandLine.arguments.contains("--show-settings")
    @State private var selectedTab: MainTab = CommandLine.arguments.contains("--show-fan") ? .fan : (CommandLine.arguments.contains("--show-flow") ? .flow : .strategy)

    var body: some View {
        ZStack {
            AppBackground()

            VStack(spacing: 0) {
                TopBarView(
                    model: model,
                    selectedTab: $selectedTab,
                    onShowLogs: { showingLogs = true },
                    onShowSettings: { showingSettings = true }
                )
                .padding(.horizontal, 22)
                .padding(.top, 16)
                .padding(.bottom, 9)

                DeploymentStripView(model: model)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 9)

                BannersView(
                    model: model,
                    onShowLogs: { showingLogs = true },
                    onShowSettings: { showingSettings = true }
                )
                .padding(.horizontal, 20)
                .padding(.top, 2)
                .padding(.bottom, 10)

                Group {
                    if selectedTab == .strategy {
                        HStack(alignment: .top, spacing: 16) {
                            ScrollViewReader { proxy in
                                ScrollView {
                                    RuleBuilderView(model: model)
                                        .id("builder")
                                }
                                .scrollIndicators(.automatic)
                                .onChange(of: model.draft.editingRuleID) { _, newValue in
                                    if newValue != nil {
                                        withAnimation(.easeInOut(duration: 0.25)) {
                                            proxy.scrollTo(model.draft.isComplete ? "policyEditor" : "builder", anchor: .top)
                                        }
                                    }
                                }
                                .onChange(of: model.draft.isComplete) { _, isComplete in
                                    if isComplete {
                                        withAnimation(.easeInOut(duration: 0.25)) {
                                            proxy.scrollTo("policyEditor", anchor: .top)
                                        }
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

                            ScrollView {
                                RuleSidebarView(model: model)
                            }
                            .scrollIndicators(.automatic)
                            .frame(width: 392)
                            .frame(maxHeight: .infinity, alignment: .top)
                        }
                        .padding(.horizontal, 20)
                        .padding(.top, 2)
                        .padding(.bottom, 12)
                    } else if selectedTab == .flow {
                        PowerFlowDashboardView(model: model)
                            .padding(.horizontal, 20)
                            .padding(.top, 2)
                            .padding(.bottom, 12)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    } else {
                        FanControlView(model: model, onShowSettings: { showingSettings = true })
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

                BuilderBarView()
            }
        }
        .frame(minWidth: 1040, minHeight: 720)
        .sheet(isPresented: $showingLogs) {
            LogsView()
        }
        .sheet(isPresented: $showingSettings) {
            SettingsView(model: model)
        }
    }
}
