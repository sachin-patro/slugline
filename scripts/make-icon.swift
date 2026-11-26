// Renders Slugline's app icon into the asset catalog. Run: swift scripts/make-icon.swift
import AppKit
import CoreText

let root = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : FileManager.default.currentDirectoryPath)
let fontURL = root.appendingPathComponent("Slugline/Resources/Fonts/CourierPrime-Bold.ttf")
CTFontManagerRegisterFontsForURL(fontURL as CFURL, .process, nil)
let out = root.appendingPathComponent("Slugline/Resources/Assets.xcassets/AppIcon.appiconset")

func render(_ px: Int) -> Data {
    let s = CGFloat(px)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext

    // macOS icon grid: 824/1024 body with soft shadow.
    let inset = s * 100 / 1024
    let body = CGRect(x: inset, y: inset * 1.15, width: s - inset * 2, height: s - inset * 2)
    let radius = body.width * 0.225
    let path = CGPath(roundedRect: body, cornerWidth: radius, cornerHeight: radius, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.012), blur: s * 0.03, color: NSColor.black.withAlphaComponent(0.28).cgColor)
    ctx.addPath(path)
    ctx.setFillColor(NSColor(srgbRed: 0.985, green: 0.975, blue: 0.955, alpha: 1).cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    // Paper gradient.
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()
    let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
        NSColor(srgbRed: 1.0, green: 0.995, blue: 0.98, alpha: 1).cgColor,
        NSColor(srgbRed: 0.94, green: 0.925, blue: 0.895, alpha: 1).cgColor,
    ] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: body.maxY), end: CGPoint(x: 0, y: body.minY), options: [])

    // Faint ruled lines, like a page.
    ctx.setStrokeColor(NSColor(srgbRed: 0.55, green: 0.5, blue: 0.45, alpha: 0.10).cgColor)
    ctx.setLineWidth(max(1, s * 0.004))
    var y = body.minY + body.height * 0.22
    while y < body.maxY - body.height * 0.12 {
        if abs(y - (body.midY + body.height * 0.02)) > body.height * 0.09 {
            ctx.move(to: CGPoint(x: body.minX + body.width * 0.16, y: y))
            ctx.addLine(to: CGPoint(x: body.maxX - body.width * 0.16, y: y))
        }
        y += body.height * 0.085
    }
    ctx.strokePath()

    // "INT." in Courier Prime Bold.
    let fontSize = body.width * 0.27
    let font = CTFontCreateWithName("CourierPrime-Bold" as CFString, fontSize, nil)
    let attrs: [NSAttributedString.Key: Any] = [
        NSAttributedString.Key(kCTFontAttributeName as String): font,
        NSAttributedString.Key(kCTForegroundColorAttributeName as String): NSColor(srgbRed: 0.13, green: 0.12, blue: 0.12, alpha: 1).cgColor,
    ]
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: "INT.", attributes: attrs))
    let width = CTLineGetTypographicBounds(line, nil, nil, nil)
    let textX = body.minX + body.width * 0.15
    let baseline = body.midY - fontSize * 0.30
    ctx.textPosition = CGPoint(x: textX, y: baseline)
    CTLineDraw(line, ctx)

    // The caret, in Slugline coral.
    let caret = CGRect(x: textX + CGFloat(width) + body.width * 0.035, y: baseline - fontSize * 0.16,
                       width: body.width * 0.045, height: fontSize * 0.98)
    ctx.setFillColor(NSColor(srgbRed: 0.776, green: 0.322, blue: 0.224, alpha: 1).cgColor)
    ctx.fill(caret)
    ctx.restoreGState()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

var images: [[String: String]] = []
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = base * scale
        let name = "icon_\(base)x\(base)\(scale == 2 ? "@2x" : "").png"
        try! render(px).write(to: out.appendingPathComponent(name))
        images.append(["idiom": "mac", "size": "\(base)x\(base)", "scale": "\(scale)x", "filename": name])
    }
}
let contents: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
try! JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
    .write(to: out.appendingPathComponent("Contents.json"))
print("Wrote icons to \(out.path)")
