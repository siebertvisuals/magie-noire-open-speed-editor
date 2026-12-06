// Dessine l'icône de l'app : swift scripts/make-icon.swift <dossier .iconset>
import AppKit

func render(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px) / 1024
    let ctx = NSGraphicsContext.current!.cgContext
    ctx.scaleBy(x: s, y: s)

    // Tuile : carré arrondi, dégradé sombre.
    let tile = NSBezierPath(roundedRect: NSRect(x: 40, y: 40, width: 944, height: 944), xRadius: 210, yRadius: 210)
    ctx.saveGState()
    tile.addClip()
    NSGradient(colors: [NSColor(white: 0.20, alpha: 1), NSColor(white: 0.07, alpha: 1)])!
        .draw(in: NSRect(x: 0, y: 0, width: 1024, height: 1024), angle: -90)
    ctx.restoreGState()
    NSColor(white: 1, alpha: 0.10).setStroke()
    tile.lineWidth = 4
    tile.stroke()

    // Grille de touches (3 × 2) en haut.
    let k: CGFloat = 150, gap: CGFloat = 26
    let gx: CGFloat = 263
    let rows: [CGFloat] = [720, 544]
    for (r, y) in rows.enumerated() {
        for c in 0..<3 {
            let rect = NSRect(x: gx + CGFloat(c) * (k + gap), y: y, width: k, height: k)
            (r == 0 && c == 2 ? NSColor(red: 1.0, green: 0.84, blue: 0.04, alpha: 1) : NSColor(white: r == 0 ? 0.38 : 0.28, alpha: 1)).setFill()
            NSBezierPath(roundedRect: rect, xRadius: 30, yRadius: 30).fill()
        }
    }

    // Molette : disque noir, anneau vert, repère.
    let center = NSPoint(x: 512, y: 290)
    let R: CGFloat = 215
    let ring = NSBezierPath(ovalIn: NSRect(x: center.x - R, y: center.y - R, width: 2 * R, height: 2 * R))
    NSColor(white: 0.04, alpha: 1).setFill(); ring.fill()
    NSColor(red: 0.19, green: 0.82, blue: 0.35, alpha: 1).setStroke()
    ring.lineWidth = 18; ring.stroke()
    let inner = NSBezierPath(ovalIn: NSRect(x: center.x - 130, y: center.y - 130, width: 260, height: 260))
    NSColor(white: 0.12, alpha: 1).setFill(); inner.fill()
    // Repère de la molette (petit trait vers le haut-droite).
    let mark = NSBezierPath()
    mark.move(to: NSPoint(x: center.x + 60, y: center.y + 130))
    mark.line(to: NSPoint(x: center.x + 90, y: center.y + 185))
    NSColor.white.setStroke(); mark.lineWidth = 22; mark.lineCapStyle = .round; mark.stroke()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let dir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.iconset"
try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
for (name, px) in [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128), ("128x128@2x", 256),
                   ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)] {
    try render(px).write(to: URL(fileURLWithPath: "\(dir)/icon_\(name).png"))
}
