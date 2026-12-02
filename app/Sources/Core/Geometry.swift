import CoreGraphics

enum Geometry {
    static func rect(from a: CGPoint, to b: CGPoint, square: Bool = false) -> CGRect {
        var dx = b.x - a.x
        var dy = b.y - a.y
        if square {
            let side = max(abs(dx), abs(dy))
            dx = dx < 0 ? -side : side
            dy = dy < 0 ? -side : side
        }
        return CGRect(x: min(a.x, a.x + dx), y: min(a.y, a.y + dy), width: abs(dx), height: abs(dy))
    }

    static func snapAngle(from a: CGPoint, to b: CGPoint) -> CGPoint {
        let dx = b.x - a.x, dy = b.y - a.y
        let length = hypot(dx, dy)
        guard length > 0 else { return b }
        let step = CGFloat.pi / 4
        let angle = (atan2(dy, dx) / step).rounded() * step
        return CGPoint(x: a.x + cos(angle) * length, y: a.y + sin(angle) * length)
    }

    static func pixelRect(forViewRect r: CGRect, viewHeight: CGFloat, scale: CGFloat) -> CGRect {
        CGRect(
            x: (r.minX * scale).rounded(),
            y: ((viewHeight - r.maxY) * scale).rounded(),
            width: (r.width * scale).rounded(),
            height: (r.height * scale).rounded()
        )
    }

    static func pixelRect(forImagePointRect r: CGRect, scale: CGFloat, imagePixelSize: CGSize) -> CGRect {
        let scaled = CGRect(
            x: (r.minX * scale).rounded(),
            y: (r.minY * scale).rounded(),
            width: (r.width * scale).rounded(),
            height: (r.height * scale).rounded()
        )
        return scaled.intersection(CGRect(origin: .zero, size: imagePixelSize))
    }

    static func cocoaRect(fromQuartz r: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        CGRect(x: r.minX, y: primaryScreenHeight - r.maxY, width: r.width, height: r.height)
    }

    static func fitZoom(content: CGSize, viewport: CGSize, padding: CGFloat = 24) -> CGFloat {
        guard content.width > 0, content.height > 0 else { return 1 }
        let w = max(viewport.width - padding * 2, 1)
        let h = max(viewport.height - padding * 2, 1)
        return min(1, w / content.width, h / content.height)
    }

    static func distance(from p: CGPoint, toSegment a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x, dy = b.y - a.y
        let lengthSquared = dx * dx + dy * dy
        guard lengthSquared > 0 else { return hypot(p.x - a.x, p.y - a.y) }
        let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / lengthSquared))
        return hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy))
    }
}
