import SwiftUI
import AppKit

// MARK: - Builder 署名

struct BuilderAvatarView: View {
    var size: CGFloat = 56

    var body: some View {
        Group {
            if let url = Bundle.main.url(forResource: "BuilderAvatar", withExtension: "png"),
               let image = NSImage(contentsOf: url) {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "person.crop.circle.fill")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().stroke(Color.primary.opacity(0.10), lineWidth: 1))
        .shadow(color: .black.opacity(0.12), radius: size >= 40 ? 5 : 2, x: 0, y: size >= 40 ? 2 : 1)
        .accessibilityLabel("Builder: Skyline")
        .accessibilityAddTraits(.isImage)
    }
}

struct BuilderLogoView: View {
    let asset: String

    var body: some View {
        if let url = Bundle.main.url(forResource: asset, withExtension: "svg"),
           let image = NSImage(contentsOf: url) {
            Image(nsImage: image)
                .resizable()
                .renderingMode(.template)
                .scaledToFit()
        } else {
            Image(systemName: asset == "XLogo" ? "xmark" : "chevron.left.forwardslash.chevron.right")
                .resizable()
                .scaledToFit()
                .padding(2)
        }
    }
}

struct BuilderLinkView: View {
    let asset: String
    let label: String
    let url: String
    var iconSize: CGFloat = 16
    var fontSize: CGFloat = 11.5

    var body: some View {
        Link(destination: URL(string: url)!) {
            HStack(spacing: 6) {
                BuilderLogoView(asset: asset)
                    .frame(width: iconSize, height: iconSize)
                Text(label)
                    .font(.system(size: fontSize, weight: .semibold))
            }
            .foregroundStyle(.blue)
        }
        .buttonStyle(.plain)
        .help(label)
    }
}

/// 主窗口底部常驻的 Builder 署名。
struct BuilderBarView: View {
    var body: some View {
        HStack(spacing: 10) {
            BuilderAvatarView(size: 24)
            Text("Builder: Skyline")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.primary.opacity(0.88))
            Spacer(minLength: 12)
            BuilderLinkView(asset: "XLogo", label: "X @fdhynyy93448", url: "https://x.com/fdhynyy93448")
            BuilderLinkView(asset: "GitHubLogo", label: "GitHub @skylinexe7", url: "https://github.com/skylinexe7")
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 7)
        .background(Color.primary.opacity(0.025))
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Color.primary.opacity(0.06))
                .frame(height: 1)
        }
        .accessibilityElement(children: .contain)
    }
}

/// 设置页“关于作者”卡片。
struct BuilderCardView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeading(
                title: "关于作者",
                subtitle: "PowerPuzzle 由 Skyline 制作。",
                icon: "person.crop.circle.fill",
                tint: AppTheme.info
            )

            HStack(spacing: 14) {
                BuilderAvatarView(size: 56)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Builder: Skyline")
                        .font(.system(size: 15, weight: .semibold))
                    Text("PowerPuzzle")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }

            SoftDivider()

            VStack(alignment: .leading, spacing: 9) {
                BuilderLinkView(
                    asset: "XLogo",
                    label: "X @fdhynyy93448",
                    url: "https://x.com/fdhynyy93448",
                    iconSize: 18,
                    fontSize: 12.5
                )
                BuilderLinkView(
                    asset: "GitHubLogo",
                    label: "GitHub @skylinexe7",
                    url: "https://github.com/skylinexe7",
                    iconSize: 18,
                    fontSize: 12.5
                )
            }
        }
        .cardStyle(radius: 17, padding: 16)
    }
}
