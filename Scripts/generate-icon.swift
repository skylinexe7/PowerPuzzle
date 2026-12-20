import AppKit
import CoreGraphics

let outputPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon-1024.png"
let size = 1024
guard let bitmap = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: size,
    pixelsHigh: size,
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
), let context = NSGraphicsContext(bitmapImageRep: bitmap) else {
    fputs("无法创建绘图上下文\n", stderr)
    exit(1)
}

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = context
context.imageInterpolation = .high

let canvas = NSRect(x: 0, y: 0, width: size, height: size)
NSColor.clear.setFill()
canvas.fill()

// 主体圆角方形与柔和阴影
let bodyRect = NSRect(x: 100, y: 100, width: 824, height: 824)
let body = NSBezierPath(roundedRect: bodyRect, xRadius: 188, yRadius: 188)

NSGraphicsContext.saveGraphicsState()
let outerShadow = NSShadow()
outerShadow.shadowBlurRadius = 56
outerShadow.shadowOffset = NSSize(width: 0, height: -24)
outerShadow.shadowColor = NSColor.black.withAlphaComponent(0.32)
outerShadow.set()
NSColor(srgbRed: 0.13, green: 0.29, blue: 0.76, alpha: 1).setFill()
body.fill()
NSGraphicsContext.restoreGraphicsState()

// 渐变底色
NSGraphicsContext.saveGraphicsState()
body.addClip()
let background = NSGradient(colors: [
    NSColor(srgbRed: 0.10, green: 0.48, blue: 0.96, alpha: 1),
    NSColor(srgbRed: 0.33, green: 0.25, blue: 0.85, alpha: 1),
    NSColor(srgbRed: 0.51, green: 0.20, blue: 0.78, alpha: 1)
])!
background.draw(in: body, angle: -58)

// 角落光晕
let topGlow = NSGradient(colors: [
    NSColor.white.withAlphaComponent(0.24),
    NSColor.white.withAlphaComponent(0.0)
])!
topGlow.draw(
    fromCenter: NSPoint(x: 300, y: 850),
    radius: 0,
    toCenter: NSPoint(x: 300, y: 850),
    radius: 470,
    options: []
)

let bottomGlow = NSGradient(colors: [
    NSColor(srgbRed: 0.22, green: 0.94, blue: 0.72, alpha: 0.28),
    NSColor(srgbRed: 0.22, green: 0.94, blue: 0.72, alpha: 0.0)
])!
bottomGlow.draw(
    fromCenter: NSPoint(x: 790, y: 200),
    radius: 0,
    toCenter: NSPoint(x: 790, y: 200),
    radius: 430,
    options: []
)

// 装饰圆环
NSGraphicsContext.saveGraphicsState()
NSColor.white.withAlphaComponent(0.075).setStroke()
for (index, radius) in [260.0, 345.0, 435.0].enumerated() {
    let ring = NSBezierPath(ovalIn: NSRect(x: 512 - radius, y: 512 - radius, width: radius * 2, height: radius * 2))
    ring.lineWidth = index == 1 ? 2.5 : 1.2
    ring.stroke()
}
NSGraphicsContext.restoreGraphicsState()
NSGraphicsContext.restoreGraphicsState()

// 内描边
NSColor.white.withAlphaComponent(0.16).setStroke()
body.lineWidth = 4
body.stroke()

// 白色拼图符号
let symbolConfig = NSImage.SymbolConfiguration(pointSize: 480, weight: .semibold)
    .applying(NSImage.SymbolConfiguration(paletteColors: [.white]))
if let symbol = NSImage(systemSymbolName: "puzzlepiece.extension.fill", accessibilityDescription: "拼图")?
    .withSymbolConfiguration(symbolConfig) {
    let target = NSRect(x: 175, y: 310, width: 600, height: 550)
    let imageSize = symbol.size
    let scale = min(target.width / imageSize.width, target.height / imageSize.height)
    let drawSize = NSSize(width: imageSize.width * scale, height: imageSize.height * scale)
    let drawRect = NSRect(
        x: target.midX - drawSize.width / 2,
        y: target.midY - drawSize.height / 2,
        width: drawSize.width,
        height: drawSize.height
    )

    NSGraphicsContext.saveGraphicsState()
    let symbolShadow = NSShadow()
    symbolShadow.shadowBlurRadius = 30
    symbolShadow.shadowOffset = NSSize(width: 0, height: -15)
    symbolShadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
    symbolShadow.set()
    symbol.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: nil)
    NSGraphicsContext.restoreGraphicsState()
}

// 右下角电源徽章
let badgeRect = NSRect(x: 650, y: 190, width: 250, height: 250)
let badge = NSBezierPath(ovalIn: badgeRect)
NSGraphicsContext.saveGraphicsState()
let badgeShadow = NSShadow()
badgeShadow.shadowBlurRadius = 34
badgeShadow.shadowOffset = NSSize(width: 0, height: -16)
badgeShadow.shadowColor = NSColor.black.withAlphaComponent(0.34)
badgeShadow.set()
NSColor.white.setFill()
badge.fill()
NSGraphicsContext.restoreGraphicsState()

NSGraphicsContext.saveGraphicsState()
badge.addClip()
let badgeGradient = NSGradient(colors: [
    NSColor(srgbRed: 0.19, green: 0.86, blue: 0.61, alpha: 1),
    NSColor(srgbRed: 0.05, green: 0.58, blue: 0.40, alpha: 1)
])!
badgeGradient.draw(in: NSRect(x: 660, y: 200, width: 230, height: 230), angle: -50)
NSGraphicsContext.restoreGraphicsState()

NSColor.white.withAlphaComponent(0.28).setStroke()
badge.lineWidth = 3
badge.stroke()

let boltConfig = NSImage.SymbolConfiguration(pointSize: 145, weight: .heavy)
    .applying(NSImage.SymbolConfiguration(paletteColors: [.white]))
if let bolt = NSImage(systemSymbolName: "bolt.fill", accessibilityDescription: "电源")?
    .withSymbolConfiguration(boltConfig) {
    let imageSize = bolt.size
    let scale = min(150 / imageSize.width, 150 / imageSize.height)
    let drawSize = NSSize(width: imageSize.width * scale, height: imageSize.height * scale)
    let rect = NSRect(
        x: badgeRect.midX - drawSize.width / 2,
        y: badgeRect.midY - drawSize.height / 2,
        width: drawSize.width,
        height: drawSize.height
    )
    NSGraphicsContext.saveGraphicsState()
    let boltShadow = NSShadow()
    boltShadow.shadowBlurRadius = 10
    boltShadow.shadowOffset = NSSize(width: 0, height: -4)
    boltShadow.shadowColor = NSColor.black.withAlphaComponent(0.16)
    boltShadow.set()
    bolt.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: nil)
    NSGraphicsContext.restoreGraphicsState()
}

NSGraphicsContext.restoreGraphicsState()

guard let png = bitmap.representation(using: .png, properties: [:]) else {
    fputs("无法编码 PNG\n", stderr)
    exit(1)
}
do {
    try png.write(to: URL(fileURLWithPath: outputPath))
} catch {
    fputs("写入图标失败：\(error.localizedDescription)\n", stderr)
    exit(1)
}
