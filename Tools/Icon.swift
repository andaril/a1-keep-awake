// Tools/generate-icon.sh передаёт временную папку для всех размеров иконки.
import AppKit

private func ink(_ rgb: Int, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(
        srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
        blue: CGFloat(rgb & 255) / 255, alpha: alpha)
}

private func oval(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> NSBezierPath {
    NSBezierPath(ovalIn: NSRect(x: x, y: y, width: w, height: h))
}

private func glaze(_ path: NSBezierPath, _ colors: [Int], angle: CGFloat = 90) {
    NSGradient(colors: colors.map { ink($0) })!.draw(in: path, angle: angle)
}

private func stroke(_ path: NSBezierPath, _ color: NSColor, _ width: CGFloat) {
    color.setStroke()
    path.lineWidth = width
    path.lineCapStyle = .round
    path.stroke()
}

private func drawCup(_ graphics: CGContext, scale: CGFloat) {
    func shadow(_ path: NSBezierPath, color: NSColor, y: CGFloat, blur: CGFloat) {
        graphics.saveGState()
        graphics.setShadow(
            offset: CGSize(width: 0, height: y * scale), blur: blur * scale, color: color.cgColor)
        color.setFill()
        path.fill()
        graphics.restoreGState()
    }
    let base = NSBezierPath(
        roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 192, yRadius: 192)
    shadow(base, color: ink(0x251c65, 0.3), y: -14, blur: 28)
    glaze(base, [0x7162D8, 0xABA3FD, 0x83CCFF, 0xCAF6FF], angle: 58)
    stroke(base, ink(0xffffff, 0.4), 5)

    // Блюдце и внутренняя тень под чашкой.
    let saucer = oval(183, 218, 631, 380)
    shadow(saucer, color: ink(0x372C8A, 0.7), y: -28, blur: 55)
    glaze(saucer, [0x9996E6, 0xD6DBFF, 0xF5F6FF])
    let face = oval(182, 238, 632, 378)
    glaze(face, [0xE2E9FF, 0xB0B1F8, 0xADCFFF, 0xFFFFFF], angle: 45)
    stroke(face, ink(0xFFFFFF, 0.8), 6)
    let well = oval(250, 281, 490, 290)
    glaze(well, [0xF1F1FF, 0x9395DA, 0x8597DC])
    shadow(oval(309, 313, 342, 192), color: ink(0x352C92, 0.76), y: -18, blur: 32)

    // Ручка. Просвет вырезаем чётно-нечётной заливкой.
    let handle = oval(600, 384, 252, 238)
    handle.append(oval(652, 444, 141, 118))
    handle.windingRule = .evenOdd
    shadow(handle, color: ink(0x504BAE, 0.65), y: -12, blur: 22)
    glaze(handle, [0x8889DF, 0xCBD3FF, 0xFFFFFF, 0xE6F7FF], angle: 106)
    stroke(oval(652, 444, 141, 118), ink(0x8886C9, 0.57), 9)
    let reflection = NSBezierPath()
    reflection.move(to: NSPoint(x: 723, y: 602))
    reflection.curve(
        to: NSPoint(x: 811, y: 562), controlPoint1: NSPoint(x: 750, y: 606),
        controlPoint2: NSPoint(x: 792, y: 591))
    stroke(reflection, ink(0xFFFFFF, 0.69), 10)

    // Корпус с мягкой полосой отражённого света по левому краю.
    let body = NSBezierPath()
    body.move(to: NSPoint(x: 219, y: 600))
    body.curve(
        to: NSPoint(x: 470, y: 307), controlPoint1: NSPoint(x: 219, y: 433),
        controlPoint2: NSPoint(x: 313, y: 307))
    body.curve(
        to: NSPoint(x: 721, y: 600), controlPoint1: NSPoint(x: 627, y: 307),
        controlPoint2: NSPoint(x: 721, y: 433))
    body.close()
    glaze(body, [0xC4DAFB, 0xFAFAFF, 0xF5F4FF, 0xD3D7FF, 0xA8A9F6, 0x8996E4, 0xCBDDFF], angle: -15)
    graphics.saveGState()
    body.addClip()
    shadow(oval(213, 400, 514, 389), color: ink(0x747DD3, 0.6), y: -14, blur: 23)
    graphics.restoreGState()

    let rim = oval(219, 410, 502, 382)
    glaze(rim, [0xE6E9FF, 0xFFFFFF, 0xF6FCFF])
    let inside = oval(241, 428, 458, 346)
    glaze(inside, [0xFFFFFF, 0x8B8DD0, 0xBBCBFF], angle: 106)
    let coffee = oval(243, 429, 454, 321)
    glaze(coffee, [0xF1B273, 0xD37D47, 0x9D4931, 0x672932], angle: 77)
    stroke(oval(251, 435, 438, 306), ink(0xFCD2A3, 0.5), 4)

    // Рисунок латте-арт. Изгибы пенки сходятся в тонкий хвостик.
    let foam = NSBezierPath()
    foam.move(to: NSPoint(x: 471, y: 465))
    foam.curve(
        to: NSPoint(x: 317, y: 629), controlPoint1: NSPoint(x: 434, y: 513),
        controlPoint2: NSPoint(x: 317, y: 521))
    foam.curve(
        to: NSPoint(x: 470, y: 671), controlPoint1: NSPoint(x: 317, y: 703),
        controlPoint2: NSPoint(x: 418, y: 723))
    foam.curve(
        to: NSPoint(x: 623, y: 629), controlPoint1: NSPoint(x: 525, y: 723),
        controlPoint2: NSPoint(x: 623, y: 703))
    foam.curve(
        to: NSPoint(x: 471, y: 465), controlPoint1: NSPoint(x: 623, y: 528),
        controlPoint2: NSPoint(x: 491, y: 512))
    foam.close()
    glaze(foam, [0xFFDEB6, 0xFFF9E6, 0xFFFDF9])
    for side: CGFloat in [-1, 1] {
        func p(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: 470 + side * x, y: y) }
        let swirl = NSBezierPath()
        swirl.move(to: p(38, 471))
        swirl.curve(to: p(177, 637), controlPoint1: p(124, 509), controlPoint2: p(191, 548))
        swirl.curve(to: p(38, 471), controlPoint1: p(213, 566), controlPoint2: p(151, 503))
        swirl.close()
        ink(0xFFF2D7, 0.85).setFill()
        swirl.fill()
    }
}

guard CommandLine.arguments.count == 2 else {
    print("Для обновления иконки запустите zsh Tools/generate-icon.sh")
    exit(1)
}
let iconset = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
for n in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let w = n * scale
        let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: w, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let context = NSGraphicsContext(bitmapImageRep: bitmap)!
        NSGraphicsContext.current = context
        context.cgContext.scaleBy(x: CGFloat(w) / 1024, y: CGFloat(w) / 1024)
        drawCup(context.cgContext, scale: CGFloat(w) / 1024)
        NSGraphicsContext.current = nil
        let name = "icon_\(n)x\(n)\(scale == 2 ? "@2x":"").png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: iconset.appending(path: name))
    }
}
