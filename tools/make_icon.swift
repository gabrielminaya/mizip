// Generates AppIcon.iconset. Usage:
//   swift tools/make_icon.swift && iconutil -c icns AppIcon.iconset && rm -rf AppIcon.iconset
import AppKit

func render(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px), inset = px <= 32 ? 0.02 : 0.1, r = NSRect(x: s * inset, y: s * inset, width: s * (1 - 2 * inset), height: s * (1 - 2 * inset))
    NSGradient(starting: NSColor(srgbRed: 0.98, green: 0.62, blue: 0.22, alpha: 1),
               ending: NSColor(srgbRed: 0.86, green: 0.36, blue: 0.10, alpha: 1))!
        .draw(in: NSBezierPath(roundedRect: r, xRadius: s * 0.18, yRadius: s * 0.18), angle: -90)
    let cfg = NSImage.SymbolConfiguration(pointSize: s * 0.5, weight: .bold).applying(.init(paletteColors: [.white]))
    if let sym = NSImage(systemSymbolName: "archivebox.fill", accessibilityDescription: nil)?.withSymbolConfiguration(cfg) {
        let sz = sym.size
        sym.draw(in: NSRect(x: (s - sz.width) / 2, y: (s - sz.height) / 2, width: sz.width, height: sz.height))
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let set = "AppIcon.iconset"
try? FileManager.default.createDirectory(atPath: set, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    for mult in [1, 2] {
        let name = mult == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        try! render(base * mult).write(to: URL(fileURLWithPath: "\(set)/\(name)"))
    }
}
