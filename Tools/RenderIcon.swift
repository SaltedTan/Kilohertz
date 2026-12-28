// Run from the project root with swift Tools/RenderIcon.swift.
import AppKit

func color(_ hex: Int, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16) / 255,
            green: CGFloat((hex >> 8) & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

func drawIcon() {
    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824),
                            xRadius: 188, yRadius: 188)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowOffset = NSSize(width: 0, height: -14)
    shadow.shadowBlurRadius = 24
    shadow.shadowColor = color(0x040d20, 0.38)
    shadow.set()
    color(0x111a2b).setFill()
    tile.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(colors: [color(0x080f1c), color(0x102439), color(0x203e53)])!.draw(in: tile, angle: 75)
    NSGraphicsContext.saveGraphicsState()
    tile.addClip()
    NSGradient(starting: color(0x008d91, 0.29), ending: color(0x00141c, 0))!
        .draw(in: tile, relativeCenterPosition: .init(x: 0.25, y: -0.35))
    color(0x99eaff, 0.18).setStroke()
    tile.lineWidth = 10
    tile.stroke()
    NSGraphicsContext.restoreGraphicsState()

    // The K shares its center line with the two level meters.
    let mark = NSBezierPath()
    func bar(_ x: CGFloat, _ height: CGFloat, _ width: CGFloat) {
        mark.appendRoundedRect(NSRect(x: x - width/2, y: 512 - height/2, width: width, height: height),
                               xRadius: width/2, yRadius: width/2)
    }
    bar(210, 96, 42)
    bar(278, 234, 50)
    bar(382, 508, 90)
    bar(748, 234, 50)
    bar(816, 96, 42)
    let diagonal = NSBezierPath()
    diagonal.move(to: .init(x: 628, y: 720))
    diagonal.line(to: .init(x: 426, y: 512))
    diagonal.line(to: .init(x: 628, y: 304))
    diagonal.lineWidth = 92
    diagonal.lineCapStyle = .round
    diagonal.lineJoinStyle = .round

    NSGraphicsContext.saveGraphicsState()
    shadow.shadowOffset = NSSize(width: 0, height: -8)
    shadow.shadowBlurRadius = 14
    shadow.shadowColor = color(0x001524, 0.45)
    shadow.set()
    color(0x0c7878).set()
    diagonal.stroke()
    mark.fill()
    NSGraphicsContext.restoreGraphicsState()
    let gradient = NSGradient(colors: [color(0x31d7c4), color(0x86ffdf), color(0xe4ffed)])!
    let context = NSGraphicsContext.current!.cgContext
    context.saveGState()
    context.addPath(diagonal.cgPath)
    context.setLineCap(.round)
    context.setLineJoin(.round)
    context.setLineWidth(92)
    context.replacePathWithStrokedPath()
    context.clip()
    let bounds = NSRect(x: 160, y: 258, width: 700, height: 508)
    gradient.draw(in: bounds, angle: 90)
    context.restoreGState()
    mark.addClip()
    gradient.draw(in: bounds, angle: 90)
}

let directory = URL(fileURLWithPath: "Kilohertz/Assets.xcassets/AppIcon.appiconset")
for size in [16, 32, 64, 128, 256, 512, 1024] {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let context = NSGraphicsContext(bitmapImageRep: bitmap)!
    NSGraphicsContext.current = context
    let scale = CGFloat(size) / 1024
    context.cgContext.scaleBy(x: scale, y: scale)
    drawIcon()
    NSGraphicsContext.restoreGraphicsState()
    let url = directory.appendingPathComponent("icon_512x512@2x-\(size).png")
    try bitmap.representation(using: .png, properties: [:])!.write(to: url)
}
