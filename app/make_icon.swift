import AppKit

struct Cell: Hashable { let x: Int; let y: Int }

func buildGlyph() -> (cells: Set<Cell>, w: Int, h: Int) {
    var cells = Set<Cell>()
    func box(_ x0: Int, _ y0: Int, _ w: Int, _ h: Int) {
        for x in x0..<(x0 + w) { for y in y0..<(y0 + h) { cells.insert(Cell(x: x, y: y)) } }
    }

    let size = 25, arm = 8, t = 3
    box(0, 0, arm, t); box(0, 0, t, arm)
    box(size - arm, 0, arm, t); box(size - t, 0, t, arm)
    box(0, size - t, arm, t); box(0, size - arm, t, arm)
    box(size - arm, size - t, arm, t); box(size - t, size - arm, t, arm)
    for corner in [Cell(x: 0, y: 0), Cell(x: size - 1, y: 0), Cell(x: 0, y: size - 1), Cell(x: size - 1, y: size - 1)] {
        cells.remove(corner)
    }

    box(11, 8, 3, 9)
    box(8, 11, 9, 3)

    let pad = 2
    var shifted = Set<Cell>()
    for c in cells { shifted.insert(Cell(x: c.x + pad, y: c.y + pad)) }
    return (shifted, size + pad * 2, size + pad * 2)
}

let glyph = buildGlyph()

func drawGlyph(in ctx: CGContext, rect: CGRect, color: NSColor, seam: CGFloat) {
    let cw = rect.width / CGFloat(glyph.w)
    let ch = rect.height / CGFloat(glyph.h)
    ctx.setFillColor(color.cgColor)
    ctx.interpolationQuality = .none
    for c in glyph.cells {
        let x = rect.minX + CGFloat(c.x) * cw
        let y = rect.minY + CGFloat(glyph.h - 1 - c.y) * ch
        ctx.fill(CGRect(x: x, y: y, width: cw + seam, height: ch + seam))
    }
}

func menubarMark(cellPx: Int) -> NSImage {
    let w = glyph.w * cellPx, h = glyph.h * cellPx
    let image = NSImage(size: NSSize(width: w, height: h))
    image.lockFocus()
    drawGlyph(in: NSGraphicsContext.current!.cgContext, rect: CGRect(x: 0, y: 0, width: w, height: h), color: .black, seam: 0)
    image.unlockFocus()
    return image
}

func appIcon(size: CGFloat) -> NSImage {
    let image = NSImage(size: NSSize(width: size, height: size))
    image.lockFocus()
    let ctx = NSGraphicsContext.current!.cgContext
    let inset = size * 0.0977
    let rect = CGRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
    let radius = rect.width * 0.2237
    let bg = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -size * 0.01), blur: size * 0.03, color: NSColor(white: 0, alpha: 0.35).cgColor)
    NSColor.black.setFill()
    bg.fill()
    ctx.restoreGState()

    ctx.saveGState()
    bg.addClip()
    NSGradient(colors: [
        NSColor(srgbRed: 0x63 / 255, green: 0x66 / 255, blue: 0xf1 / 255, alpha: 1),
        NSColor(srgbRed: 0x22 / 255, green: 0xd3 / 255, blue: 0xee / 255, alpha: 1),
    ])?.draw(in: bg, angle: -45)

    let gs = rect.width * 0.56
    let grect = CGRect(x: rect.midX - gs / 2, y: rect.midY - gs / 2, width: gs, height: gs)
    drawGlyph(in: ctx, rect: grect, color: NSColor(srgbRed: 0xe2 / 255, green: 0xe8 / 255, blue: 0xf0 / 255, alpha: 1), seam: size >= 128 ? 0.75 : 0.4)
    ctx.restoreGState()

    image.unlockFocus()
    return image
}

func savePNG(_ image: NSImage, to path: String) {
    let w = Int(image.size.width), h = Int(image.size.height)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    image.draw(in: NSRect(x: 0, y: 0, width: w, height: h))
    NSGraphicsContext.restoreGraphicsState()
    try? rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

let fm = FileManager.default
let outDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "."

savePNG(menubarMark(cellPx: 5), to: "\(outDir)/menubar-mark.png")
savePNG(appIcon(size: 1024), to: "\(outDir)/../assets/icon.png")

let iconsetDir = "\(outDir)/AppIcon.iconset"
try? fm.removeItem(atPath: iconsetDir)
try? fm.createDirectory(atPath: iconsetDir, withIntermediateDirectories: true)
let variants: [(String, CGFloat)] = [
    ("icon_16x16.png", 16), ("icon_16x16@2x.png", 32), ("icon_32x32.png", 32), ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128), ("icon_128x128@2x.png", 256), ("icon_256x256.png", 256), ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512), ("icon_512x512@2x.png", 1024),
]
for (name, px) in variants { savePNG(appIcon(size: px), to: "\(iconsetDir)/\(name)") }

let proc = Process()
proc.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
proc.arguments = ["-c", "icns", iconsetDir, "-o", "\(outDir)/AppIcon.icns"]
try? proc.run()
proc.waitUntilExit()
try? fm.removeItem(atPath: iconsetDir)
print(proc.terminationStatus == 0 ? "wrote AppIcon.icns + menubar-mark.png" : "iconutil failed")
