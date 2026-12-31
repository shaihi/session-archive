// Draws the app icon: swift scripts/make-icon.swift OUTPUT.iconset
import AppKit
let folder = CommandLine.arguments[1]
try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
func draw(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let t = NSAffineTransform(); t.scale(by: CGFloat(px) / 1024); t.concat()
    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
    NSGradient(starting: NSColor(red: 0.36, green: 0.33, blue: 0.93, alpha: 1), ending: NSColor(red: 0.20, green: 0.75, blue: 0.95, alpha: 1))!.draw(in: tile, angle: 60)
    // cloud
    NSColor.white.setFill()
    for r in [NSRect(x: 230, y: 350, width: 250, height: 250), NSRect(x: 340, y: 390, width: 340, height: 340), NSRect(x: 560, y: 350, width: 240, height: 240)] { NSBezierPath(ovalIn: r).fill() }
    NSBezierPath(roundedRect: NSRect(x: 300, y: 350, width: 440, height: 160), xRadius: 80, yRadius: 80).fill()
    // arrow
    NSColor(red: 0.34, green: 0.38, blue: 0.93, alpha: 1).setStroke()
    let a = NSBezierPath(); a.lineWidth = 52; a.lineCapStyle = .round; a.lineJoinStyle = .round
    a.move(to: NSPoint(x: 512, y: 410)); a.line(to: NSPoint(x: 512, y: 620))
    a.move(to: NSPoint(x: 425, y: 535)); a.line(to: NSPoint(x: 512, y: 622)); a.line(to: NSPoint(x: 599, y: 535)); a.stroke()
    return rep.representation(using: .png, properties: [:])!
}
for s in [16, 32, 128, 256, 512] {
    try draw(s).write(to: URL(filePath: "\(folder)/icon_\(s)x\(s).png"))
    try draw(s * 2).write(to: URL(filePath: "\(folder)/icon_\(s)x\(s)@2x.png"))
}
