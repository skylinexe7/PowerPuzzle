import SwiftUI
import PowerPuzzleCore

enum AppTheme {
    static let power = Color(red: 0.93, green: 0.47, blue: 0.13)
    static let lid = Color(red: 0.20, green: 0.45, blue: 0.94)
    static let display = Color(red: 0.56, green: 0.31, blue: 0.91)
    static let success = Color(red: 0.11, green: 0.60, blue: 0.34)
    static let warning = Color(red: 0.92, green: 0.53, blue: 0.10)
    static let danger = Color(red: 0.84, green: 0.21, blue: 0.20)
    static let info = Color(red: 0.14, green: 0.43, blue: 0.90)

    static func color(for dimension: BlockDimension) -> Color {
        switch dimension {
        case .power: return power
        case .lid: return lid
        case .externalDisplay: return display
        }
    }
}

struct AppBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
            LinearGradient(
                colors: [
                    Color.accentColor.opacity(colorScheme == .dark ? 0.13 : 0.06),
                    Color.clear,
                    AppTheme.display.opacity(colorScheme == .dark ? 0.06 : 0.025)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
        .ignoresSafeArea()
    }
}

struct CardModifier: ViewModifier {
    var radius: CGFloat = 18
    var padding: CGFloat = 16
    var tint: Color?
    var shadow: Bool = true
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor).opacity(colorScheme == .dark ? 0.84 : 1))
                    .overlay(
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .fill((tint ?? .clear).opacity(tint == nil ? 0 : (colorScheme == .dark ? 0.11 : 0.06)))
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .stroke(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.07), lineWidth: 1)
            )
            .shadow(color: .black.opacity(shadow ? (colorScheme == .dark ? 0.20 : 0.055) : 0), radius: 14, x: 0, y: 6)
    }
}

extension View {
    func cardStyle(
        radius: CGFloat = 18,
        padding: CGFloat = 16,
        tint: Color? = nil,
        shadow: Bool = true
    ) -> some View {
        modifier(CardModifier(radius: radius, padding: padding, tint: tint, shadow: shadow))
    }
}

// MARK: - 按钮样式

struct PrimaryButtonStyle: ButtonStyle {
    var tint: Color = .accentColor

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 15)
            .padding(.vertical, 8)
            .background(
                Capsule(style: .continuous)
                    .fill(tint.opacity(configuration.isPressed ? 0.78 : 1))
            )
            .scaleEffect(configuration.isPressed ? 0.975 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    var tint: Color = .accentColor

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 13)
            .padding(.vertical, 7)
            .background(
                Capsule(style: .continuous)
                    .fill(tint.opacity(configuration.isPressed ? 0.18 : 0.10))
            )
            .overlay(
                Capsule(style: .continuous)
                    .stroke(tint.opacity(0.28), lineWidth: 1)
            )
            .scaleEffect(configuration.isPressed ? 0.975 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct IconButtonStyle: ButtonStyle {
    var tint: Color = .primary
    var active: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(active ? Color.white : tint)
            .frame(width: 34, height: 34)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(active ? tint.opacity(configuration.isPressed ? 0.8 : 1) : tint.opacity(configuration.isPressed ? 0.14 : 0.08))
            )
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct SoftButtonStyle: ButtonStyle {
    var tint: Color = .accentColor
    var filled: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(filled ? Color.white : tint)
            .padding(.horizontal, 13)
            .padding(.vertical, 7)
            .background(
                Capsule(style: .continuous)
                    .fill(filled ? tint.opacity(configuration.isPressed ? 0.78 : 1) : tint.opacity(configuration.isPressed ? 0.18 : 0.10))
            )
            .overlay(
                Capsule(style: .continuous)
                    .stroke(filled ? Color.clear : tint.opacity(0.20), lineWidth: 1)
            )
            .scaleEffect(configuration.isPressed ? 0.975 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

// MARK: - 小组件

struct StatusBadge: View {
    let text: String
    let color: Color
    var icon: String?

    var body: some View {
        HStack(spacing: 4) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 9, weight: .bold))
            }
            Text(text)
                .font(.system(size: 10, weight: .bold))
        }
        .foregroundStyle(color)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Capsule(style: .continuous).fill(color.opacity(0.14)))
        .overlay(Capsule(style: .continuous).stroke(color.opacity(0.30), lineWidth: 0.8))
    }
}

struct MiniTag: View {
    let title: String
    let color: Color

    var body: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
        }
    }
}

struct SectionHeading: View {
    let title: String
    let subtitle: String?
    let icon: String?
    let tint: Color

    init(title: String, subtitle: String? = nil, icon: String? = nil, tint: Color = .accentColor) {
        self.title = title
        self.subtitle = subtitle
        self.icon = icon
        self.tint = tint
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 28, height: 28)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(tint.opacity(0.12)))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
    }
}

struct SoftDivider: View {
    var body: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.07))
            .frame(height: 1)
    }
}

struct EmptyStateView: View {
    let icon: String
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 24, weight: .medium))
                .foregroundStyle(.secondary.opacity(0.7))
            Text(title)
                .font(.system(size: 13, weight: .semibold))
            Text(message)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 22)
    }
}
