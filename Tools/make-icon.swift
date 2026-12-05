// Zeichnet das App-Icon von Mark und legt ein .iconset an.
// Aufruf: swift Tools/make-icon.swift <Ziel.iconset>   (danach: iconutil -c icns)
import AppKit

let palette = (
    top: NSColor(srgbRed: 0.235, green: 0.212, blue: 0.192, alpha: 1),      // #3C3631
    bottom: NSColor(srgbRed: 0.145, green: 0.133, blue: 0.122, alpha: 1),   // #25221F
    paper: NSColor(srgbRed: 0.957, green: 0.937, blue: 0.898, alpha: 1),    // #F4EFE5
    accent: NSColor(srgbRed: 0.851, green: 0.467, blue: 0.341, alpha: 1),   // #D97757
    rim: NSColor(srgbRed: 1, green: 0.95, blue: 0.88, alpha: 0.10)
)

func drawIcon(in ctx: CGContext, size: CGFloat) {
    let s = size / 1024
    ctx.scaleBy(x: s, y: s)

    // Grundform nach Apples Raster: 824 × 824 auf 1024, kontinuierliche Rundung.
    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = NSBezierPath(roundedRect: body, xRadius: 186, yRadius: 186).cgPath

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28,
                  color: NSColor.black.withAlphaComponent(0.35).cgColor)
    ctx.addPath(shape)
    ctx.setFillColor(palette.bottom.cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(shape)
    ctx.clip()
    let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                              colors: [palette.top.cgColor, palette.bottom.cgColor] as CFArray,
                              locations: [0, 1])!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
    ctx.restoreGState()

    // Feiner heller Rand oben für Tiefe.
    ctx.saveGState()
    ctx.addPath(NSBezierPath(roundedRect: body.insetBy(dx: 2, dy: 2), xRadius: 184, yRadius: 184).cgPath)
    ctx.setStrokeColor(palette.rim.cgColor)
    ctx.setLineWidth(4)
    ctx.strokePath()
    ctx.restoreGState()

    // „M" als Linienzug in Papierweiß.
    ctx.saveGState()
    ctx.setStrokeColor(palette.paper.cgColor)
    ctx.setLineWidth(78)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.move(to: CGPoint(x: 238, y: 330))
    ctx.addLine(to: CGPoint(x: 238, y: 690))
    ctx.addLine(to: CGPoint(x: 393, y: 505))
    ctx.addLine(to: CGPoint(x: 548, y: 690))
    ctx.addLine(to: CGPoint(x: 548, y: 330))
    ctx.strokePath()
    ctx.restoreGState()

    // Pfeil nach unten in der Akzentfarbe.
    ctx.saveGState()
    ctx.setFillColor(palette.accent.cgColor)
    let shaft = NSBezierPath(roundedRect: CGRect(x: 693, y: 450, width: 78, height: 279), xRadius: 39, yRadius: 39)
    ctx.addPath(shaft.cgPath)
    ctx.fillPath()
    let head = CGMutablePath()
    head.move(to: CGPoint(x: 642, y: 480))
    head.addLine(to: CGPoint(x: 822, y: 480))
    head.addLine(to: CGPoint(x: 732, y: 330))
    head.closeSubpath()
    ctx.addPath(head)
    ctx.setLineJoin(.round)
    ctx.setLineWidth(24)
    ctx.setStrokeColor(palette.accent.cgColor)
    ctx.drawPath(using: .fillStroke)
    ctx.restoreGState()
}

func png(size: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let gc = NSGraphicsContext(bitmapImageRep: rep)!
    drawIcon(in: gc.cgContext, size: CGFloat(size))
    gc.flushGraphics()
    return rep.representation(using: .png, properties: [:])!
}

let out = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "AppIcon.iconset")
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try png(size: base).write(to: out.appendingPathComponent("icon_\(base)x\(base).png"))
    try png(size: base * 2).write(to: out.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
print("Icon-Set geschrieben: \(out.path)")
