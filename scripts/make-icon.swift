// Genera AppIcon.iconset: quadrato arrotondato blu con il layout Snap
// (riquadro alto a sinistra, due riquadri sovrapposti a destra), come
// l'icona della barra dei menu.
import Cocoa
let out = CommandLine.arguments[1]
let set = out + "/AppIcon.iconset"
try? FileManager.default.createDirectory(atPath: set, withIntermediateDirectories: true)
func png(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px), inset = s * 0.1, r = NSRect(x: inset, y: inset, width: s - 2*inset, height: s - 2*inset)
    let path = NSBezierPath(roundedRect: r, xRadius: r.width * 0.225, yRadius: r.width * 0.225)
    NSGradient(starting: NSColor(red: 0.30, green: 0.66, blue: 1, alpha: 1),
               ending: NSColor(red: 0.0, green: 0.37, blue: 0.86, alpha: 1))!.draw(in: path, angle: -90)
    // Griglia Snap: stessa geometria dell'icona 18×16 della barra dei menu.
    let g = r.width * 0.62, u = g / 16, ox = r.midX - 8 * u, oy = r.midY - 6.75 * u
    let tiles = [NSRect(x: 0, y: 0, width: 7.25, height: 13.5),
                 NSRect(x: 8.75, y: 7.25, width: 7.25, height: 6.25),
                 NSRect(x: 8.75, y: 0, width: 7.25, height: 6.25)]
    NSColor.white.setFill()
    for t in tiles {
        let rect = NSRect(x: ox + t.minX * u, y: oy + t.minY * u, width: t.width * u, height: t.height * u)
        NSBezierPath(roundedRect: rect, xRadius: 1.6 * u, yRadius: 1.6 * u).fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}
for base in [16, 32, 128, 256, 512] {
    try! png(base).write(to: URL(fileURLWithPath: "\(set)/icon_\(base)x\(base).png"))
    try! png(base * 2).write(to: URL(fileURLWithPath: "\(set)/icon_\(base)x\(base)@2x.png"))
}
