import AppKit

/// 菜单栏专用的单色线条版品牌图标。
/// 与 App 图标「拼图闪电」对应：拼图轮廓 + 内嵌闪电。
enum MenuBarIcon {
    private static let cachedBrandLine: NSImage = {
        let image = NSImage(size: NSSize(width: 20, height: 20))
        for name in ["MenuBarIcon", "MenuBarIcon@2x", "MenuBarIcon@3x"] {
            guard let url = Bundle.main.url(forResource: name, withExtension: "png"),
                  let data = try? Data(contentsOf: url),
                  let rep = NSBitmapImageRep(data: data) else { continue }
            rep.size = NSSize(width: 20, height: 20)
            image.addRepresentation(rep)
        }
        if image.representations.isEmpty,
           let fallback = NSImage(systemSymbolName: "puzzlepiece.extension", accessibilityDescription: "PowerPuzzle") {
            fallback.isTemplate = true
            return fallback
        }
        image.isTemplate = true
        return image
    }()

    static func brandLine() -> NSImage {
        cachedBrandLine
    }
}
