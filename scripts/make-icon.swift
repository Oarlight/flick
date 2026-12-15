// Renders Resources/AppIcon.icns. Run: swift scripts/make-icon.swift
import AppKit

let root = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : FileManager.default.currentDirectoryPath)
let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("Flick-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: iconset) }

func render(_ px: Int) -> Data {
    let s = CGFloat(px)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext

    // macOS icon grid: 824/1024 body, centered, continuous corner radius ≈ 22.5%.
    let inset = s * 100 / 1024
    let body = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let radius = body.width * 0.225
    let bodyPath = NSBezierPath(roundedRect: body, xRadius: radius, yRadius: radius)

    // Soft drop shadow
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.012), blur: s * 0.03, color: NSColor.black.withAlphaComponent(0.35).cgColor)
    NSColor.black.setFill(); bodyPath.fill()
    ctx.restoreGState()

    // The mark uses a 100-point grid with its origin at the top left.
    let bg = NSGradient(colors: [
        NSColor(srgbRed: 0.255, green: 0.29, blue: 0.314, alpha: 1),
        NSColor(srgbRed: 0.102, green: 0.133, blue: 0.161, alpha: 1),
        NSColor(srgbRed: 0.031, green: 0.047, blue: 0.071, alpha: 1)
    ])!
    bg.draw(in: bodyPath, angle: -59)
    bodyPath.lineWidth = s * 0.0016
    NSColor.white.withAlphaComponent(0.24).setStroke()
    bodyPath.stroke()

    ctx.saveGState()
    ctx.translateBy(x: inset, y: body.maxY)
    ctx.scaleBy(x: body.width / 100, y: -body.height / 100)
    let mark = CGMutablePath()
    mark.move(to: CGPoint(x: 61, y: 15))
    mark.addQuadCurve(to: CGPoint(x: 63, y: 19), control: CGPoint(x: 65, y: 14))
    mark.addLine(to: CGPoint(x: 52, y: 43))
    mark.addLine(to: CGPoint(x: 73, y: 43))
    mark.addQuadCurve(to: CGPoint(x: 75, y: 47), control: CGPoint(x: 78, y: 43))
    mark.addLine(to: CGPoint(x: 39, y: 84))
    mark.addQuadCurve(to: CGPoint(x: 37, y: 81), control: CGPoint(x: 35, y: 87))
    mark.addLine(to: CGPoint(x: 46, y: 57))
    mark.addLine(to: CGPoint(x: 26, y: 57))
    mark.addQuadCurve(to: CGPoint(x: 25, y: 53), control: CGPoint(x: 22, y: 57))
    mark.closeSubpath()
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.016), blur: s * 0.016,
                  color: NSColor.black.withAlphaComponent(0.4).cgColor)
    ctx.addPath(mark)
    ctx.fillPath()
    ctx.restoreGState()
    ctx.addPath(mark)
    ctx.clip()
    func wash(_ colors: [Int], from: CGPoint, to: CGPoint) {
        let gradient = NSGradient(colors: colors.map {
            NSColor(srgbRed: CGFloat($0 >> 16) / 255, green: CGFloat(($0 >> 8) & 255) / 255,
                    blue: CGFloat($0 & 255) / 255, alpha: 1)
        })!
        gradient.draw(from: from, to: to, options: [.drawsBeforeStartingLocation, .drawsAfterEndingLocation])
    }
    wash([0xe0fff2, 0x56ffcd, 0x03bfa6], from: .init(x: 38, y: 14), to: .init(x: 58, y: 60))
    ctx.move(to: CGPoint(x: 26, y: 57))
    ctx.addLine(to: CGPoint(x: 52, y: 43))
    ctx.addLine(to: CGPoint(x: 82, y: 43))
    ctx.addLine(to: CGPoint(x: 82, y: 90))
    ctx.addLine(to: CGPoint(x: 26, y: 90))
    ctx.closePath()
    ctx.clip()
    wash([0x008e85, 0x20ddc2, 0xaaffdc], from: .init(x: 40, y: 42), to: .init(x: 62, y: 86))
    ctx.move(to: CGPoint(x: 26, y: 57))
    ctx.addLine(to: CGPoint(x: 52, y: 43))
    ctx.addLine(to: CGPoint(x: 73, y: 43))
    ctx.addLine(to: CGPoint(x: 46, y: 57))
    ctx.closePath()
    ctx.setFillColor(NSColor(srgbRed: 0.02, green: 0.43, blue: 0.43, alpha: 0.73).cgColor)
    ctx.fillPath()
    ctx.restoreGState()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    try render(size).write(to: iconset.appendingPathComponent("icon_\(size)x\(size).png"))
    try render(size * 2).write(to: iconset.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
let out = root.appendingPathComponent("Resources/AppIcon.icns")
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", iconset.path, "-o", out.path]
try p.run(); p.waitUntilExit()
try render(1024).write(to: FileManager.default.temporaryDirectory.appendingPathComponent("Flick-icon-preview.png"))
print("Wrote \(out.path)")
