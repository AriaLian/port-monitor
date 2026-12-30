// Draws the app icon and writes Resources/AppIcon.icns and docs/icon.png.
// Run from the repo root: swift tools/make-icon.swift
import AppKit

func draw(size: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(size) / 1024
    NSGraphicsContext.current!.cgContext.scaleBy(x: s, y: s)

    func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
        NSColor(red: r / 255, green: g / 255, blue: b / 255, alpha: a)
    }
    func withShadow(_ color: NSColor, blur: CGFloat, y: CGFloat, _ body: () -> Void) {
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = color
        shadow.shadowBlurRadius = blur
        shadow.shadowOffset = NSSize(width: 0, height: y)
        shadow.set()
        body()
        NSGraphicsContext.restoreGraphicsState()
    }

    // macOS icon grid: an 824-point rounded square centred on the 1024 canvas, light like current system icons.
    let tile = NSRect(x: 100, y: 100, width: 824, height: 824)
    let tilePath = NSBezierPath(roundedRect: tile, xRadius: 185, yRadius: 185)
    withShadow(.black.withAlphaComponent(0.22), blur: 22, y: -8) { NSColor.white.setFill(); tilePath.fill() }
    NSGradient(starting: rgb(255, 255, 255), ending: rgb(232, 236, 244))!.draw(in: tilePath, angle: -90)

    // The stack is a centred square, 244...780 on both axes: Numbers' bar chart stands on y 244.
    let stack = NSRect(x: 244, y: 244, width: 536, height: 536)
    let unitHeight: CGFloat = 153.5, gap: CGFloat = 37.75
    // One diagonal gradient runs through the whole stack, so the three units read as slices of one block.
    let palette = [rgb(90, 200, 250), rgb(52, 120, 246), rgb(124, 92, 246)]
    let spectrum = NSGradient(colors: palette, atLocations: [0, 0.5, 1], colorSpace: .deviceRGB)!
    let lights: [(NSColor, NSColor)] = [
        (rgb(150, 245, 160), rgb(40, 190, 80)),
        (rgb(150, 245, 160), rgb(40, 190, 80)),
        (rgb(255, 214, 140), rgb(250, 140, 30)),
    ]

    for (i, light) in lights.enumerated() {
        let unit = NSRect(x: stack.minX, y: stack.minY + CGFloat(2 - i) * (unitHeight + gap), width: stack.width, height: unitHeight)
        let unitPath = NSBezierPath(roundedRect: unit, xRadius: 48, yRadius: 48)

        withShadow(palette[i].withAlphaComponent(0.3), blur: 22, y: -5) { palette[i].setFill(); unitPath.fill() }
        NSGraphicsContext.saveGraphicsState()
        unitPath.addClip()
        NSColor.white.setFill()
        stack.fill()
        NSGraphicsContext.current!.cgContext.setAlpha(0.94)
        spectrum.draw(in: stack, angle: -45)
        NSGraphicsContext.restoreGraphicsState()

        // A fine highlight along the top edge and its two corners, ending where the sides begin.
        let inner = unit.insetBy(dx: 2.5, dy: 2.5), r: CGFloat = 46
        let rim = NSBezierPath()
        rim.appendArc(withCenter: NSPoint(x: inner.minX + r, y: inner.maxY - r), radius: r, startAngle: 180, endAngle: 90, clockwise: true)
        rim.appendArc(withCenter: NSPoint(x: inner.maxX - r, y: inner.maxY - r), radius: r, startAngle: 90, endAngle: 0, clockwise: true)
        rim.lineWidth = 4
        rim.lineCapStyle = .round
        NSColor.white.withAlphaComponent(0.5).setStroke()
        rim.stroke()

        // A glowing status light: lit from the upper left, haloed in its own colour.
        let dot = NSRect(x: unit.minX + 46, y: unit.midY - 38, width: 76, height: 76)
        withShadow(light.1.withAlphaComponent(0.95), blur: 26, y: 0) { light.1.setFill(); NSBezierPath(ovalIn: dot).fill() }
        NSGradient(starting: light.0, ending: light.1)!
            .draw(in: NSBezierPath(ovalIn: dot), relativeCenterPosition: NSPoint(x: -0.3, y: 0.35))

        // A vent grille in white glass like App Store's strokes and Podcasts' figure:
        // solid at the top, letting the colour through below, with a bright rim.
        for j in 0..<4 {
            let bar = NSBezierPath(roundedRect: NSRect(x: unit.maxX - 190 + CGFloat(j) * 36, y: unit.midY - 30, width: 18, height: 60),
                                   xRadius: 9, yRadius: 9)
            NSGradient(starting: NSColor.white.withAlphaComponent(0.88), ending: NSColor.white.withAlphaComponent(0.42))!
                .draw(in: bar, angle: -90)
            NSColor.white.withAlphaComponent(0.9).setStroke()
            bar.lineWidth = 2.5
            bar.stroke()
        }
    }

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let iconset = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        try draw(size: points * scale).representation(using: .png, properties: [:])!
            .write(to: iconset.appendingPathComponent(name))
    }
}
let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", "Resources/AppIcon.icns"]
try iconutil.run()
iconutil.waitUntilExit()
try draw(size: 512).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "docs/icon.png"))
print(iconutil.terminationStatus == 0 ? "wrote Resources/AppIcon.icns and docs/icon.png" : "iconutil failed")
