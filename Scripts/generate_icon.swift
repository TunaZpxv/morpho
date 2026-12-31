import AppKit
import Foundation

let iconsetPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "build/AppIcon.iconset"
let iconsetURL = URL(fileURLWithPath: iconsetPath)
try? FileManager.default.removeItem(at: iconsetURL)
try FileManager.default.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

let specs: [(name: String, px: Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for spec in specs {
    let s = CGFloat(spec.px)
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: spec.px,
        pixelsHigh: spec.px,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { continue }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    let inset = s * 0.08
    let rect = NSRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let corner = rect.width * 0.225
    let path = NSBezierPath(roundedRect: rect, xRadius: corner, yRadius: corner)

    let gradient = NSGradient(colors: [
        NSColor(srgbRed: 0.14, green: 0.50, blue: 0.98, alpha: 1.0),
        NSColor(srgbRed: 0.36, green: 0.30, blue: 0.94, alpha: 1.0),
        NSColor(srgbRed: 0.62, green: 0.22, blue: 0.92, alpha: 1.0)
    ])
    gradient?.draw(in: path, angle: -45)

    // Subtle top highlight border
    NSColor.white.withAlphaComponent(0.24).setStroke()
    path.lineWidth = max(1, s * 0.015)
    path.stroke()

    let symbolConfig = NSImage.SymbolConfiguration(pointSize: s * 0.44, weight: .bold)
        .applying(NSImage.SymbolConfiguration(paletteColors: [.white]))

    if let symbol = NSImage(
        systemSymbolName: "arrow.triangle.2.circlepath",
        accessibilityDescription: nil
    )?.withSymbolConfiguration(symbolConfig) {
        let symSize = symbol.size
        let drawRect = NSRect(
            x: (s - symSize.width) / 2,
            y: (s - symSize.height) / 2,
            width: symSize.width,
            height: symSize.height
        )
        symbol.draw(in: drawRect)
    }

    NSGraphicsContext.restoreGraphicsState()

    if let pngData = rep.representation(using: .png, properties: [:]) {
        try pngData.write(to: iconsetURL.appendingPathComponent(spec.name))
    }
}
