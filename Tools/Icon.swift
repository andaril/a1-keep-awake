// Генератор иконки запускается только при сборке приложения.
import AppKit

for n in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let w = n * scale
        let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: w, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let context = NSGraphicsContext(bitmapImageRep: bitmap)!
        NSGraphicsContext.current = context
        context.cgContext.scaleBy(x: CGFloat(w) / 1024, y: CGFloat(w) / 1024)
        let base = NSBezierPath(
            roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 192, yRadius: 192)
        NSGradient(
            starting: NSColor(srgbRed: 0.91, green: 0.28, blue: 0.10, alpha: 1),
            ending: NSColor(srgbRed: 1, green: 0.75, blue: 0.21, alpha: 1))!.draw(in: base, angle: 80)
        NSColor.white.set()
        let handle = NSBezierPath(ovalIn: NSRect(x: 568, y: 400, width: 174, height: 164))
        handle.lineWidth = 48
        handle.stroke()
        let cup = NSBezierPath(
            roundedRect: NSRect(x: 287, y: 318, width: 380, height: 280), xRadius: 108, yRadius: 108)
        cup.fill()
        NSBezierPath(roundedRect: NSRect(x: 287, y: 465, width: 380, height: 136), xRadius: 24, yRadius: 24)
            .fill()
        NSBezierPath(roundedRect: NSRect(x: 250, y: 262, width: 520, height: 36), xRadius: 18, yRadius: 18)
            .fill()
        for x: CGFloat in [386, 477, 568] {
            let steam = NSBezierPath()
            steam.move(to: NSPoint(x: x, y: 664))
            steam.curve(
                to: NSPoint(x: x, y: 778), controlPoint1: NSPoint(x: x + 42, y: 706),
                controlPoint2: NSPoint(x: x - 42, y: 736))
            steam.lineWidth = 33
            steam.lineCapStyle = .round
            steam.stroke()
        }
        NSGraphicsContext.current = nil
        let name = ".build/Awake.iconset/icon_\(n)x\(n)\(scale == 2 ? "@2x":"").png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: name))
    }
}
