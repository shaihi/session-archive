// Draws the app icon, a cloud that is also a speech bubble, with older ones stacked behind it:
//   swift scripts/make-icon.swift OUTPUT.iconset
import AppKit

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

func gradient(_ colors: [CGColor]) -> CGGradient {
    CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: colors as CFArray, locations: nil)!
}

func circle(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat) -> CGPath {
    CGPath(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2), transform: nil)
}

/// One outline: three puffs on a flat base, with the tail of a speech bubble at the lower left.
let bubble: CGPath = {
    let tail = CGMutablePath()
    tail.move(to: CGPoint(x: 330, y: 400))
    tail.addQuadCurve(to: CGPoint(x: 268, y: 222), control: CGPoint(x: 335, y: 285))
    tail.addQuadCurve(to: CGPoint(x: 500, y: 345), control: CGPoint(x: 420, y: 232))
    tail.closeSubpath()
    let base = CGPath(rect: CGRect(x: 342, y: 320, width: 342, height: 220), transform: nil)
    return [circle(342, 448, 128), circle(514, 540, 176), circle(684, 454, 134), tail].reduce(base) { $0.union($1) }
}()

func draw(_ context: CGContext) {
    let tile = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 186, cornerHeight: 186, transform: nil)
    context.addPath(tile)
    context.clip()
    context.drawLinearGradient(gradient([color(0x2A1B8F), color(0x5B4BEE), color(0x37C5F2)]),
                               start: CGPoint(x: 200, y: 100), end: CGPoint(x: 824, y: 924), options: [])
    context.drawRadialGradient(gradient([color(0xFFFFFF, 0.28), color(0xFFFFFF, 0)]),
                               startCenter: CGPoint(x: 700, y: 900), startRadius: 0, endCenter: CGPoint(x: 700, y: 900), endRadius: 560, options: [])

    // The archive: the same bubble, smaller and fainter the further back it is.
    for (scale, rise, alpha) in [(0.70, 236.0, 0.22), (0.85, 122.0, 0.42)] as [(CGFloat, CGFloat, CGFloat)] {
        var place = CGAffineTransform(translationX: 512 * (1 - scale), y: 430 * (1 - scale) + rise).scaledBy(x: scale, y: scale)
        context.addPath(bubble.copy(using: &place)!)
        context.setFillColor(color(0xFFFFFF, alpha))
        context.fillPath()
    }

    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -18), blur: 50, color: color(0x140A5C, 0.5))
    context.addPath(bubble)
    context.setFillColor(color(0xFFFFFF))
    context.fillPath()
    context.restoreGState()
    context.saveGState()
    context.addPath(bubble)
    context.clip()
    context.drawLinearGradient(gradient([color(0xD5E2FF), color(0xFFFFFF)]), start: CGPoint(x: 512, y: 230), end: CGPoint(x: 512, y: 560), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    context.restoreGState()

    for (x, hex) in [(372, 0x5B4BEE), (512, 0x4A86F2), (652, 0x2FBBEF)] as [(CGFloat, UInt32)] {
        context.addPath(circle(x, 458, 44))
        context.setFillColor(color(hex))
        context.fillPath()
    }
}

func png(_ pixels: Int) -> Data {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
                                  hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let context = NSGraphicsContext(bitmapImageRep: bitmap)!.cgContext
    context.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
    draw(context)
    return bitmap.representation(using: .png, properties: [:])!
}

let folder = CommandLine.arguments[1]
try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    try png(size).write(to: URL(filePath: "\(folder)/icon_\(size)x\(size).png"))
    try png(size * 2).write(to: URL(filePath: "\(folder)/icon_\(size)x\(size)@2x.png"))
}
