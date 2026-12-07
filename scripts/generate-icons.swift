import AppKit
import Foundation

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let blue = NSColor(srgbRed: 18/255, green: 100/255, blue: 237/255, alpha: 1)
let orange = NSColor(srgbRed: 251/255, green: 128/255, blue: 80/255, alpha: 1)

func makeIcon(_ name: String, size: Int, background: Bool) {
    guard let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
        isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0
    ), let context = NSGraphicsContext(bitmapImageRep: bitmap) else { fatalError("Bitmap setup failed") }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    let scale = CGFloat(size) / 1024
    context.cgContext.scaleBy(x: scale, y: scale)
    context.cgContext.clear(CGRect(x: 0, y: 0, width: 1024, height: 1024))
    if background {
        blue.setFill()
        NSBezierPath(rect: CGRect(x: 0, y: 0, width: 1024, height: 1024)).fill()
    }

    let path = NSBezierPath()
    path.lineWidth = 91
    path.lineCapStyle = .round
    path.lineJoinStyle = .round
    path.move(to: CGPoint(x: 294, y: 250))
    path.line(to: CGPoint(x: 294, y: 485))
    path.curve(to: CGPoint(x: 512, y: 650), controlPoint1: CGPoint(x: 294, y: 616), controlPoint2: CGPoint(x: 410, y: 650))
    path.line(to: CGPoint(x: 710, y: 650))
    NSColor.white.setStroke()
    path.stroke()

    let arrow = NSBezierPath()
    arrow.move(to: CGPoint(x: 663, y: 770))
    arrow.line(to: CGPoint(x: 808, y: 650))
    arrow.line(to: CGPoint(x: 663, y: 530))
    arrow.line(to: CGPoint(x: 663, y: 770))
    arrow.close()
    NSColor.white.setFill()
    arrow.fill()

    orange.setFill()
    NSBezierPath(ovalIn: CGRect(x: 241, y: 203, width: 106, height: 106)).fill()
    NSGraphicsContext.restoreGraphicsState()
    guard let png = bitmap.representation(using: .png, properties: [:]) else { fatalError("PNG encode failed") }
    try! png.write(to: root.appendingPathComponent(name))
}


makeIcon("native/Roadwise/Assets.xcassets/AppIcon.appiconset/icon.png", size: 1024, background: true)
