import CoreGraphics
import Foundation

struct RGBA: Codable, Equatable, Hashable {
    var r: Double
    var g: Double
    var b: Double
    var a: Double = 1

    init(r: Double, g: Double, b: Double, a: Double = 1) {
        self.r = r
        self.g = g
        self.b = b
        self.a = a
    }

    init?(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let value = UInt32(s, radix: 16) else { return nil }
        self.init(
            r: Double((value >> 16) & 0xFF) / 255,
            g: Double((value >> 8) & 0xFF) / 255,
            b: Double(value & 0xFF) / 255
        )
    }

    init(bytes r: UInt8, _ g: UInt8, _ b: UInt8) {
        self.init(r: Double(r) / 255, g: Double(g) / 255, b: Double(b) / 255)
    }

    var hex: String {
        func byte(_ v: Double) -> Int { Int((max(0, min(1, v)) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(r), byte(g), byte(b))
    }

    var luminance: Double { 0.2126 * r + 0.7152 * g + 0.0722 * b }

    var isLight: Bool { luminance > 0.6 }

    var cgColor: CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: a) }

    func withAlpha(_ alpha: Double) -> RGBA { RGBA(r: r, g: g, b: b, a: alpha) }

    static let palette: [RGBA] = [
        RGBA(hex: "#FF3B30")!, RGBA(hex: "#FF9500")!, RGBA(hex: "#FFCC00")!,
        RGBA(hex: "#34C759")!, RGBA(hex: "#22D3EE")!, RGBA(hex: "#6366F1")!,
        RGBA(hex: "#EC4899")!, RGBA(hex: "#FFFFFF")!, RGBA(hex: "#0F172A")!,
    ]

    static let red = palette[0]
}
