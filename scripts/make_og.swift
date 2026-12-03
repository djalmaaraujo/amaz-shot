import AppKit

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let docs = root.appendingPathComponent("docs/assets")
let outDir = docs.appendingPathComponent("og")
let width = 1200, height = 630

let cyan = NSColor(srgbRed: 0x22 / 255, green: 0xd3 / 255, blue: 0xee / 255, alpha: 1)
let indigo = NSColor(srgbRed: 0x63 / 255, green: 0x66 / 255, blue: 0xf1 / 255, alpha: 1)
let navy = NSColor(srgbRed: 0x0f / 255, green: 0x17 / 255, blue: 0x2a / 255, alpha: 1)
let deep = NSColor(srgbRed: 0x1e / 255, green: 0x1b / 255, blue: 0x4b / 255, alpha: 1)
let text = NSColor(srgbRed: 0xe2 / 255, green: 0xe8 / 255, blue: 0xf0 / 255, alpha: 1)
let dim = NSColor(srgbRed: 0x94 / 255, green: 0xa3 / 255, blue: 0xb8 / 255, alpha: 1)
let line = NSColor(srgbRed: 0x94 / 255, green: 0xa3 / 255, blue: 0xb8 / 255, alpha: 0.10)

struct Card {
    let file: String
    let eyebrow: String
    let title: String
    let footer: String
    let address: String?
}

let cards = [
    Card(file: "home.png", eyebrow: "FREE · OPEN SOURCE · MACOS 14+",
         title: "Screenshots, annotated and shared from your menu bar.",
         footer: "Capture · annotate · copy, pin or share a link", address: nil),
    Card(file: "home-pt.png", eyebrow: "GRÁTIS · OPEN SOURCE · MACOS 14+",
         title: "Screenshots anotados e compartilhados direto da barra de menus.",
         footer: "Capture · anote · copie, fixe ou compartilhe um link", address: nil),
    Card(file: "cloud.png", eyebrow: "AMAZSHOT CLOUD",
         title: "Press ⌘U.\nShare a link.",
         footer: "Links from US$0.005 · credits never expire", address: "you.amazshot.cloud"),
    Card(file: "cloud-pt.png", eyebrow: "AMAZSHOT CLOUD",
         title: "Aperte ⌘U.\nCompartilhe um link.",
         footer: "Links a partir de US$0,005 · créditos não expiram", address: "voce.amazshot.cloud"),
]

func load(_ url: URL) -> CGImage {
    guard let image = NSImage(contentsOf: url)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
        fatalError("cannot read \(url.path)")
    }
    return image
}

let icon = load(docs.appendingPathComponent("icon.png"))
let sample = load(docs.appendingPathComponent("sample.png"))

func draw(_ string: String, at point: CGPoint, width: CGFloat, font: NSFont, color: NSColor, lineHeight: CGFloat? = nil) -> CGFloat {
    let style = NSMutableParagraphStyle()
    if let lineHeight { style.minimumLineHeight = lineHeight; style.maximumLineHeight = lineHeight }
    let attributed = NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: style, .kern: font.pointSize * -0.02])
    let bounds = attributed.boundingRect(with: CGSize(width: width, height: 1000), options: [.usesLineFragmentOrigin])
    attributed.draw(with: CGRect(x: point.x, y: point.y, width: width, height: ceil(bounds.height)), options: [.usesLineFragmentOrigin])
    return ceil(bounds.height)
}

func render(_ card: Card) -> Data {
    let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
    let W = CGFloat(width), H = CGFloat(height)

    for row in 0..<height {
        ctx.setFillColor(navy.blended(withFraction: 1 - CGFloat(row) / H, of: deep)!.cgColor)
        ctx.fill(CGRect(x: 0, y: CGFloat(row), width: W, height: 1))
    }

    ctx.setStrokeColor(line.cgColor)
    ctx.setLineWidth(1)
    for x in stride(from: CGFloat(0), through: W, by: 30) { ctx.move(to: CGPoint(x: x + 0.5, y: 0)); ctx.addLine(to: CGPoint(x: x + 0.5, y: H)) }
    for y in stride(from: CGFloat(0), through: H, by: 30) { ctx.move(to: CGPoint(x: 0, y: y + 0.5)); ctx.addLine(to: CGPoint(x: W, y: y + 0.5)) }
    ctx.strokePath()

    let accent = CGGradient(colorsSpace: nil, colors: [cyan.cgColor, indigo.cgColor] as CFArray, locations: [0, 1])!
    ctx.saveGState()
    ctx.clip(to: CGRect(x: 0, y: 0, width: W, height: 6))
    ctx.drawLinearGradient(accent, start: .zero, end: CGPoint(x: W, y: 0), options: [])
    ctx.restoreGState()

    let left: CGFloat = 64
    ctx.draw(icon, in: CGRect(x: left, y: H - 64 - 72, width: 72, height: 72))
    _ = draw("Amazshot", at: CGPoint(x: left + 90, y: H - 64 - 52), width: 400, font: .systemFont(ofSize: 34, weight: .bold), color: text)

    let column: CGFloat = 520
    _ = draw(card.eyebrow, at: CGPoint(x: left, y: H - 206), width: column, font: .monospacedSystemFont(ofSize: 17, weight: .medium), color: cyan)
    let titleFont = NSFont.systemFont(ofSize: card.title.count > 40 ? 52 : 64, weight: .semibold)
    let titleLine = titleFont.pointSize * 1.08
    let probe = NSAttributedString(string: card.title, attributes: [.font: titleFont])
    let titleHeight = ceil(probe.boundingRect(with: CGSize(width: column, height: 1000), options: [.usesLineFragmentOrigin]).height / (titleFont.pointSize * 1.2)) * titleLine
    _ = draw(card.title, at: CGPoint(x: left, y: H - 230 - titleHeight), width: column, font: titleFont, color: text, lineHeight: titleLine)
    _ = draw(card.footer, at: CGPoint(x: left, y: 58), width: W - left * 2, font: .monospacedSystemFont(ofSize: 17, weight: .regular), color: dim)

    let frameWidth: CGFloat = 540
    let bar: CGFloat = card.address == nil ? 0 : 40
    let shotHeight = frameWidth * CGFloat(sample.height) / CGFloat(sample.width)
    let frame = CGRect(x: W - frameWidth - 56, y: (H - shotHeight - bar) / 2 - 10, width: frameWidth, height: shotHeight + bar)
    let rounded = CGPath(roundedRect: frame, cornerWidth: 14, cornerHeight: 14, transform: nil)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -30), blur: 60, color: NSColor.black.withAlphaComponent(0.65).cgColor)
    ctx.addPath(rounded)
    ctx.setFillColor(navy.cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(rounded)
    ctx.clip()
    ctx.interpolationQuality = .high
    ctx.draw(sample, in: CGRect(x: frame.minX, y: frame.minY, width: frameWidth, height: shotHeight))
    if let address = card.address {
        let top = CGRect(x: frame.minX, y: frame.maxY - bar, width: frameWidth, height: bar)
        ctx.setFillColor(NSColor(srgbRed: 0x24 / 255, green: 0x24 / 255, blue: 0x2c / 255, alpha: 1).cgColor)
        ctx.fill(top)
        for (i, hex) in [0xff5f57, 0xfebc2e, 0x28c840].enumerated() {
            let color = NSColor(srgbRed: CGFloat(hex >> 16 & 0xff) / 255, green: CGFloat(hex >> 8 & 0xff) / 255, blue: CGFloat(hex & 0xff) / 255, alpha: 1)
            ctx.setFillColor(color.cgColor)
            ctx.fillEllipse(in: CGRect(x: top.minX + 16 + CGFloat(i) * 18, y: top.midY - 6, width: 12, height: 12))
        }
        let field = CGRect(x: top.minX + 80, y: top.minY + 8, width: frameWidth - 100, height: bar - 16)
        ctx.addPath(CGPath(roundedRect: field, cornerWidth: 6, cornerHeight: 6, transform: nil))
        ctx.setFillColor(navy.cgColor)
        ctx.fillPath()
        _ = draw(address + "/k3x9", at: CGPoint(x: field.minX + 12, y: field.minY + 4), width: field.width - 24, font: .monospacedSystemFont(ofSize: 14, weight: .regular), color: dim)
    }
    ctx.restoreGState()

    ctx.addPath(rounded)
    ctx.setStrokeColor(NSColor(srgbRed: 0x94 / 255, green: 0xa3 / 255, blue: 0xb8 / 255, alpha: 0.35).cgColor)
    ctx.setLineWidth(1.5)
    ctx.strokePath()

    NSGraphicsContext.current = nil
    let data = NSMutableData()
    let destination = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, ctx.makeImage()!, nil)
    CGImageDestinationFinalize(destination)
    return data as Data
}

try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
for card in cards {
    let url = outDir.appendingPathComponent(card.file)
    try render(card).write(to: url)
    print(url.path)
}
