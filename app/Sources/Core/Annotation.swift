import CoreGraphics
import Foundation

enum Tool: String, CaseIterable {
    case select, arrow, text, rectangle, oval, pencil, highlighter, blur, counter, spotlight, crop, picker

    var shortcut: Character {
        switch self {
        case .select: return "v"
        case .arrow: return "a"
        case .text: return "t"
        case .rectangle: return "r"
        case .oval: return "o"
        case .pencil: return "p"
        case .highlighter: return "h"
        case .blur: return "b"
        case .counter: return "n"
        case .spotlight: return "s"
        case .crop: return "c"
        case .picker: return "i"
        }
    }

    var title: String {
        switch self {
        case .select: return "Select"
        case .arrow: return "Arrow"
        case .text: return "Text"
        case .rectangle: return "Rectangle"
        case .oval: return "Oval"
        case .pencil: return "Pencil"
        case .highlighter: return "Highlighter"
        case .blur: return "Pixelate"
        case .counter: return "Step counter"
        case .spotlight: return "Spotlight"
        case .crop: return "Crop"
        case .picker: return "Color picker"
        }
    }

    var annotationKind: AnnotationKind? {
        switch self {
        case .arrow: return .arrow
        case .text: return .text
        case .rectangle: return .rectangle
        case .oval: return .oval
        case .pencil: return .pencil
        case .highlighter: return .highlighter
        case .blur: return .blur
        case .counter: return .counter
        case .spotlight: return .spotlight
        case .select, .crop, .picker: return nil
        }
    }

    static func forShortcut(_ c: Character) -> Tool? {
        allCases.first { $0.shortcut == Character(c.lowercased()) }
    }
}

enum ShapeFill: String, CaseIterable {
    case outline, tint, hatch, solid

    var next: ShapeFill {
        let all = ShapeFill.allCases
        return all[(all.firstIndex(of: self)! + 1) % all.count]
    }

    var title: String {
        switch self {
        case .outline: return "Outline"
        case .tint: return "Tinted"
        case .hatch: return "Hatched"
        case .solid: return "Solid"
        }
    }
}

enum AnnotationKind: String, Codable {
    case arrow, text, rectangle, oval, pencil, highlighter, blur, counter, spotlight

    var isRectShaped: Bool {
        switch self {
        case .rectangle, .oval, .highlighter, .blur, .spotlight: return true
        default: return false
        }
    }

    var supportsFill: Bool { self == .rectangle || self == .oval }

    var isDragCreated: Bool { isRectShaped || self == .arrow || self == .pencil }
}

struct Annotation: Identifiable, Equatable {
    var id = UUID()
    var kind: AnnotationKind
    var points: [CGPoint]
    var color: RGBA
    var lineWidth: CGFloat
    var text: String = ""
    var number: Int = 0
    var fontSize: CGFloat = 24
    var fill: ShapeFill = .outline

    var rect: CGRect {
        guard let first = points.first else { return .null }
        return Geometry.rect(from: first, to: points.last ?? first)
    }

    var counterRadius: CGFloat { 11 + lineWidth * 1.5 }

    var bounds: CGRect {
        switch kind {
        case .text:
            let size = TextLayout.size(of: text.isEmpty ? " " : text, fontSize: fontSize)
            return CGRect(origin: points.first ?? .zero, size: size)
        case .counter:
            let c = points.first ?? .zero
            let r = counterRadius
            return CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)
        case .pencil, .arrow:
            guard let first = points.first else { return .null }
            let r = points.reduce(CGRect(origin: first, size: .zero)) { $0.union(CGRect(origin: $1, size: .zero)) }
            let pad = kind == .arrow ? max(14, lineWidth * 4) : lineWidth
            return r.insetBy(dx: -pad, dy: -pad)
        default:
            return rect
        }
    }

    func hitTest(_ p: CGPoint, tolerance: CGFloat = 6) -> Bool {
        let slop = max(tolerance, lineWidth / 2 + 3)
        switch kind {
        case .arrow:
            guard points.count == 2 else { return false }
            return Geometry.distance(from: p, toSegment: points[0], points[1]) <= slop
        case .pencil:
            if points.count == 1 { return hypot(p.x - points[0].x, p.y - points[0].y) <= slop }
            return zip(points, points.dropFirst()).contains {
                Geometry.distance(from: p, toSegment: $0, $1) <= slop
            }
        case .counter:
            let c = points.first ?? .zero
            return hypot(p.x - c.x, p.y - c.y) <= counterRadius + 2
        default:
            return bounds.insetBy(dx: -slop, dy: -slop).contains(p)
        }
    }

    var handles: [CGPoint] {
        if kind == .arrow, points.count == 2 { return points }
        guard kind.isRectShaped else { return [] }
        let r = rect
        return [
            CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY),
            CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY),
        ]
    }

    mutating func moveHandle(_ index: Int, to p: CGPoint) {
        if kind == .arrow, points.count == 2, (0...1).contains(index) {
            points[index] = p
            return
        }
        let corners = handles
        guard kind.isRectShaped, corners.indices.contains(index) else { return }
        points = [corners[(index + 2) % 4], p]
    }

    mutating func translate(dx: CGFloat, dy: CGFloat) {
        points = points.map { CGPoint(x: $0.x + dx, y: $0.y + dy) }
    }

    func translated(dx: CGFloat, dy: CGFloat) -> Annotation {
        var copy = self
        copy.translate(dx: dx, dy: dy)
        return copy
    }

    var isDegenerate: Bool {
        switch kind {
        case .text: return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .counter: return false
        case .pencil: return points.count < 2
        case .arrow:
            guard points.count == 2 else { return true }
            return hypot(points[1].x - points[0].x, points[1].y - points[0].y) < 4
        default:
            let r = rect
            return r.width < 3 || r.height < 3
        }
    }
}

enum AnnotationList {
    static func topmost(at p: CGPoint, in annotations: [Annotation]) -> Annotation? {
        annotations.reversed().first { $0.hitTest(p) }
    }

    static func nextCounterNumber(in annotations: [Annotation]) -> Int {
        (annotations.filter { $0.kind == .counter }.map(\.number).max() ?? 0) + 1
    }

    static func cropped(_ annotations: [Annotation], to rect: CGRect) -> [Annotation] {
        annotations.map { $0.translated(dx: -rect.minX, dy: -rect.minY) }
    }
}
