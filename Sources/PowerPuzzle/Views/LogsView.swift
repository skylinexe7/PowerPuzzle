import SwiftUI
import AppKit
import PowerPuzzleCore

private enum LogFilter: String, CaseIterable, Identifiable {
    case all = "全部"
    case warnings = "警告与错误"
    case errors = "仅错误"

    var id: String { rawValue }
}

struct LogsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var entries: [LogEntry] = []
    @State private var filter: LogFilter = .all
    @State private var searchText = ""
    @State private var lastReload = Date()

    private var filteredEntries: [LogEntry] {
        entries.filter { entry in
            switch filter {
            case .all:
                break
            case .warnings:
                if entry.level == .info || entry.level == .debug { return false }
            case .errors:
                if entry.level != .error { return false }
            }
            let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !query.isEmpty {
                return entry.message.localizedCaseInsensitiveContains(query) ||
                    entry.category.localizedCaseInsensitiveContains(query) ||
                    entry.level.rawValue.localizedCaseInsensitiveContains(query)
            }
            return true
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            SoftDivider()
            controls
            SoftDivider()
            logList
            SoftDivider()
            footer
        }
        .frame(minWidth: 920, minHeight: 580)
        .background(AppBackground())
        .onAppear(perform: reload)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "list.bullet.rectangle.fill")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(AppTheme.info)
                .frame(width: 38, height: 38)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(AppTheme.info.opacity(0.12)))
            VStack(alignment: .leading, spacing: 2) {
                Text("运行日志")
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                Text("记录状态变化、命中的规则、执行的命令与结果；按天轮转，保留最近 7 天。")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                reload()
            } label: {
                Label("刷新", systemImage: "arrow.clockwise")
            }
            .buttonStyle(SoftButtonStyle(tint: AppTheme.info))

            Button {
                NSWorkspace.shared.activateFileViewerSelecting([AppPaths.logsDirectory])
            } label: {
                Label("在访达中显示", systemImage: "folder")
            }
            .buttonStyle(SoftButtonStyle(tint: .secondary))

            Button("关闭") {
                dismiss()
            }
            .buttonStyle(SoftButtonStyle(tint: .secondary))
            .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
    }

    private var controls: some View {
        HStack(spacing: 12) {
            Picker("", selection: $filter) {
                ForEach(LogFilter.allCases) { item in
                    Text(item.rawValue).tag(item)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(width: 300)

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.tertiary)
                TextField("搜索类别或内容", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.05)))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(Color.primary.opacity(0.08), lineWidth: 1))

            Spacer()
            Text("显示 \(filteredEntries.count) 条 / 共 \(entries.count) 条")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 11)
    }

    @ViewBuilder
    private var logList: some View {
        if filteredEntries.isEmpty {
            VStack {
                Spacer()
                EmptyStateView(
                    icon: "doc.text.magnifyingglass",
                    title: entries.isEmpty ? "还没有日志" : "没有符合条件的日志",
                    message: entries.isEmpty ? "启动后会在这里显示状态监听和策略执行的记录。" : "试试切换筛选条件或清空搜索关键词。"
                )
                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .textBackgroundColor).opacity(0.38))
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(filteredEntries) { entry in
                        logRow(entry)
                        Divider()
                            .opacity(0.30)
                    }
                }
                .padding(.vertical, 4)
            }
            .background(Color(nsColor: .textBackgroundColor).opacity(0.38))
        }
    }

    private func logRow(_ entry: LogEntry) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(Self.timeFormatter.string(from: entry.date))
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 132, alignment: .leading)
            Text(levelLabel(entry.level))
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(levelColor(entry.level))
                .frame(width: 42, alignment: .leading)
            Text(entry.category)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.primary.opacity(0.75))
                .frame(width: 62, alignment: .leading)
            Text(entry.message)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(entry.level == .error ? AppTheme.danger.opacity(0.95) : Color.primary.opacity(0.86))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 6)
    }

    private func levelLabel(_ level: LogLevel) -> String {
        switch level {
        case .info: return "信息"
        case .warn: return "警告"
        case .error: return "错误"
        case .debug: return "调试"
        }
    }

    private func levelColor(_ level: LogLevel) -> Color {
        switch level {
        case .info: return .secondary
        case .warn: return AppTheme.warning
        case .error: return AppTheme.danger
        case .debug: return .secondary.opacity(0.7)
        }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Text("日志目录：\(AppPaths.logsDirectory.path)")
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(AppPaths.logsDirectory.path, forType: .string)
            } label: {
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 10, weight: .semibold))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("复制日志目录路径")
            Spacer()
            Text("最近刷新：\(Self.timeFormatter.string(from: lastReload))")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.tertiary)
                .monospacedDigit()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
    }

    private func reload() {
        entries = Array(PowerLogger.shared.recentEntries(limit: 700, days: 7).reversed())
        lastReload = Date()
    }

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "MM-dd HH:mm:ss.SSS"
        return formatter
    }()
}
