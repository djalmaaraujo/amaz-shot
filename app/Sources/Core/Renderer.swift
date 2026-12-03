import CoreGraphics
import CoreImage
import CoreText
import Foundation

enum TextLayout {
    static func font(size: CGFloat) -> CTFont {
        let base = CTFontCreateUIFontForLanguage(.system, size, nil) ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
        return CTFontCreateCopyWithSymbolicTraits(base, size, nil, .boldTrait, .boldTrait) ?? base
    }

    static func lines(_ text: String) -> [String] {
        text.components(separatedBy: .newlines)
    }

    static func lineHeight(fontSize: CGFloat) -> CGFloat {
        let f = font(size: fontSize)
        return ceil(CTFontGetAscent(f) + CTFontGetDescent(f) + CTFontGetLeading(f))
    }

    static func size(of text: String, fontSize: CGFloat) -> CGSize {
        let f = font(size: fontSize)
        let widths = lines(text).map { line -> CGFloat in
            let attributed = NSAttributedString(string: line.isEmpty ? " " : line, attributes: [kCTFontAttributeName as NSAttributedString.Key: f])
            return CGFloat(CTLineGetTypographicBounds(CTLineCreateWithAttributedString(attributed), nil, nil, nil))
        }
        let pad = padding(fontSize: fontSize)
        return CGSize(
            width: ceil((widths.max() ?? 0) + pad * 2),
            height: ceil(lineHeight(fontSize: fontSize) * CGFloat(max(1, widths.count)) + pad * 2)
        )
    }

    static func padding(fontSize: CGFloat) -> CGFloat { max(2, fontSize * 0.15) }
}

enum Renderer {
    static let pixelBlockPoints: CGFloat = 10

    static func pixelated(_ image: CGImage, scale: CGFloat) -> CGImage? {
        let input = CIImage(cgImage: image)
        let blockSize = Double(max(6, pixelBlockPoints * scale))
        guard let filter = CIFilter(name: "CIPixellate") else { return nil }
        filter.setValue(input.clampedToExtent(), forKey: kCIInputImageKey)
        filter.setValue(blockSize, forKey: kCIInputScaleKey)
        filter.setValue(CIVector(x: 0, y: 0), forKey: kCIInputCenterKey)
        guard let output = filter.outputImage?.cropped(to: input.extent) else { return nil }
        return CIContext(options: [.useSoftwareRenderer: false]).createCGImage(output, from: input.extent)
    }

    static func drawImage(_ image: CGImage, in rect: CGRect, ctx: CGContext) {
        ctx.saveGState()
        ctx.translateBy(x: 0, y: rect.maxY + rect.minY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(image, in: rect)
        ctx.restoreGState()
    }

    static func drawAnnotations(
        _ annotations: [Annotation],
        canvas: CGRect,
        pixelated: CGImage?,
        hiddenID: UUID? = nil,
        ctx: CGContext
    ) {
        let visible = annotations.filter { $0.id != hiddenID }
        if let pixelated {
            for a in visible where a.kind == .blur {
                ctx.saveGState()
                ctx.clip(to: a.rect)
                drawImage(pixelated, in: canvas, ctx: ctx)
                ctx.restoreGState()
            }
        }
        let spots = visible.filter { $0.kind == .spotlight }
        if !spots.isEmpty { drawSpotlight(spots.map(\.rect), canvas: canvas, ctx: ctx) }
        for a in visible where a.kind != .blur && a.kind != .spotlight {
            draw(a, ctx: ctx)
        }
    }

    static func drawSpotlight(_ rects: [CGRect], canvas: CGRect, ctx: CGContext) {
        let path = CGMutablePath()
        path.addRect(canvas)
        for r in rects {
            let radius = min(10, r.width / 2, r.height / 2)
            path.addRoundedRect(in: r, cornerWidth: radius, cornerHeight: radius)
        }
        ctx.saveGState()
        ctx.addPath(path)
        ctx.setFillColor(CGColor(gray: 0, alpha: 0.55))
        ctx.fillPath(using: .evenOdd)
        ctx.restoreGState()
    }

    private static func applyShadow(_ ctx: CGContext) {
        ctx.setShadow(offset: CGSize(width: 0, height: 1), blur: 4, color: CGColor(gray: 0, alpha: 0.35))
    }

    private static func drawShape(_ path: CGPath, _ a: Annotation, ctx: CGContext) {
        let color = a.color.cgColor
        switch a.fill {
        case .outline:
            break
        case .tint:
            ctx.addPath(path)
            ctx.setFillColor(a.color.cgColor.copy(alpha: 0.28) ?? color)
            ctx.fillPath()
        case .solid:
            ctx.saveGState()
            applyShadow(ctx)
            ctx.addPath(path)
            ctx.setFillColor(color)
            ctx.fillPath()
            ctx.restoreGState()
        case .hatch:
            ctx.saveGState()
            ctx.addPath(path)
            ctx.clip()
            let box = path.boundingBox
            let gap = max(6, a.lineWidth * 2.5)
            ctx.setStrokeColor(color)
            ctx.setLineWidth(max(1.5, a.lineWidth * 0.6))
            var x = box.minX - box.height
            while x < box.maxX {
                ctx.move(to: CGPoint(x: x, y: box.maxY))
                ctx.addLine(to: CGPoint(x: x + box.height, y: box.minY))
                x += gap
            }
            ctx.strokePath()
            ctx.restoreGState()
        }
        if a.fill != .solid { applyShadow(ctx) }
        ctx.addPath(path)
        ctx.setStrokeColor(color)
        ctx.setLineWidth(a.lineWidth)
        ctx.strokePath()
    }

    static func draw(_ a: Annotation, ctx: CGContext) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        let color = a.color.cgColor
        switch a.kind {
        case .arrow:
            guard a.points.count == 2 else { return }
            applyShadow(ctx)
            ctx.addPath(arrowPath(from: a.points[0], to: a.points[1], width: a.lineWidth))
            ctx.setFillColor(color)
            ctx.fillPath()
        case .rectangle:
            let r = a.rect
            let radius = min(4, r.width / 2, r.height / 2)
            drawShape(CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil), a, ctx: ctx)
        case .oval:
            drawShape(CGPath(ellipseIn: a.rect, transform: nil), a, ctx: ctx)
        case .pencil:
            guard a.points.count > 1 else { return }
            applyShadow(ctx)
            ctx.addPath(smoothPath(a.points))
            ctx.setStrokeColor(color)
            ctx.setLineWidth(a.lineWidth)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            ctx.strokePath()
        case .highlighter:
            ctx.setBlendMode(.multiply)
            ctx.setFillColor(a.color.withAlpha(0.45).cgColor)
            ctx.fill(a.rect)
        case .counter:
            drawCounter(a, ctx: ctx)
        case .text:
            drawText(a, ctx: ctx)
        case .blur, .spotlight:
            break
        }
    }

    static func arrowPath(from start: CGPoint, to end: CGPoint, width: CGFloat) -> CGPath {
        let dx = end.x - start.x, dy = end.y - start.y
        let length = hypot(dx, dy)
        let path = CGMutablePath()
        guard length > 0.5 else { return path }
        let headLength = min(max(14, width * 4.2), length * 0.6)
        let headHalf = headLength * 0.5
        let tailHalf = max(0.75, width * 0.2)
        let neckHalf = max(1.5, width * 0.6)
        let ux = dx / length, uy = dy / length
        let nx = -uy, ny = ux
        let neck = CGPoint(x: end.x - ux * headLength * 0.82, y: end.y - uy * headLength * 0.82)
        let base = CGPoint(x: end.x - ux * headLength, y: end.y - uy * headLength)
        func off(_ p: CGPoint, _ d: CGFloat) -> CGPoint { CGPoint(x: p.x + nx * d, y: p.y + ny * d) }
        path.move(to: off(start, tailHalf))
        path.addLine(to: off(neck, neckHalf))
        path.addLine(to: off(base, headHalf))
        path.addLine(to: end)
        path.addLine(to: off(base, -headHalf))
        path.addLine(to: off(neck, -neckHalf))
        path.addLine(to: off(start, -tailHalf))
        path.addArc(center: start, radius: tailHalf, startAngle: atan2(-ny, -nx), endAngle: atan2(ny, nx), clockwise: false)
        path.closeSubpath()
        return path
    }

    static func smoothPath(_ points: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        guard let first = points.first else { return path }
        path.move(to: first)
        if points.count < 3 {
            points.dropFirst().forEach { path.addLine(to: $0) }
            return path
        }
        for i in 1..<(points.count - 1) {
            let mid = CGPoint(x: (points[i].x + points[i + 1].x) / 2, y: (points[i].y + points[i + 1].y) / 2)
            path.addQuadCurve(to: mid, control: points[i])
        }
        path.addLine(to: points[points.count - 1])
        return path
    }

    static func drawCounter(_ a: Annotation, ctx: CGContext) {
        let c = a.points.first ?? .zero
        let r = a.counterRadius
        let circle = CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)
        ctx.saveGState()
        applyShadow(ctx)
        ctx.setFillColor(a.color.cgColor)
        ctx.fillEllipse(in: circle)
        ctx.restoreGState()
        ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.95))
        ctx.setLineWidth(max(1.5, r * 0.12))
        ctx.strokeEllipse(in: circle.insetBy(dx: r * 0.06, dy: r * 0.06))
        let label = String(a.number)
        let fontSize = r * (label.count > 1 ? 0.95 : 1.15)
        let textColor = a.color.isLight ? CGColor(gray: 0, alpha: 1) : CGColor(gray: 1, alpha: 1)
        let line = makeLine(label, fontSize: fontSize, color: textColor)
        var ascent: CGFloat = 0, descent: CGFloat = 0
        let width = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, nil))
        let capHeight = CTFontGetCapHeight(TextLayout.font(size: fontSize))
        ctx.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        ctx.textPosition = CGPoint(x: c.x - width / 2, y: c.y + capHeight / 2)
        CTLineDraw(line, ctx)
    }

    static func drawText(_ a: Annotation, ctx: CGContext) {
        guard let origin = a.points.first else { return }
        let pad = TextLayout.padding(fontSize: a.fontSize)
        let lineHeight = TextLayout.lineHeight(fontSize: a.fontSize)
        let font = TextLayout.font(size: a.fontSize)
        let ascent = CTFontGetAscent(font)
        let outline = a.color.isLight ? CGColor(gray: 0, alpha: 0.85) : CGColor(gray: 1, alpha: 0.95)
        ctx.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        for (i, text) in TextLayout.lines(a.text).enumerated() where !text.isEmpty {
            let baseline = CGPoint(x: origin.x + pad, y: origin.y + pad + ascent + CGFloat(i) * lineHeight)
            ctx.textPosition = baseline
            CTLineDraw(makeLine(text, fontSize: a.fontSize, color: outline, strokeWidth: 22), ctx)
            ctx.textPosition = baseline
            CTLineDraw(makeLine(text, fontSize: a.fontSize, color: a.color.cgColor), ctx)
        }
    }

    private static func makeLine(_ s: String, fontSize: CGFloat, color: CGColor, strokeWidth: CGFloat? = nil) -> CTLine {
        var attributes: [NSAttributedString.Key: Any] = [
            kCTFontAttributeName as NSAttributedString.Key: TextLayout.font(size: fontSize),
            kCTForegroundColorAttributeName as NSAttributedString.Key: color,
        ]
        if let strokeWidth {
            attributes[kCTStrokeWidthAttributeName as NSAttributedString.Key] = strokeWidth
            attributes[kCTStrokeColorAttributeName as NSAttributedString.Key] = color
        }
        return CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: attributes))
    }

    static func addingShadow(to image: CGImage, scale: CGFloat) -> CGImage? {
        let pad = Int((40 * scale).rounded())
        guard let ctx = CGContext(
            data: nil, width: image.width + pad * 2, height: image.height + pad * 2, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.setShadow(offset: CGSize(width: 0, height: -12 * scale), blur: 36 * scale, color: CGColor(gray: 0, alpha: 0.5))
        ctx.draw(image, in: CGRect(x: pad, y: pad, width: image.width, height: image.height))
        return ctx.makeImage()
    }

    static func export(image: CGImage, scale: CGFloat, annotations: [Annotation]) -> CGImage? {
        let width = image.width, height = image.height
        let space = image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: space.model == .rgb ? space : CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: scale, y: -scale)
        let canvas = CGRect(x: 0, y: 0, width: CGFloat(width) / scale, height: CGFloat(height) / scale)
        drawImage(image, in: canvas, ctx: ctx)
        let needsPixelated = annotations.contains { $0.kind == .blur }
        drawAnnotations(annotations, canvas: canvas, pixelated: needsPixelated ? pixelated(image, scale: scale) : nil, ctx: ctx)
        return ctx.makeImage()
    }
}
