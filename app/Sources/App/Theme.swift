import AppKit
import SwiftUI

enum Theme {
    static let navy = Color(red: 0x0F / 255, green: 0x17 / 255, blue: 0x2A / 255)
    static let deepIndigo = Color(red: 0x1E / 255, green: 0x1B / 255, blue: 0x4B / 255)
    static let cyan = Color(red: 0x22 / 255, green: 0xD3 / 255, blue: 0xEE / 255)
    static let indigo = Color(red: 0x63 / 255, green: 0x66 / 255, blue: 0xF1 / 255)
    static let sky = Color(red: 0x38 / 255, green: 0xBD / 255, blue: 0xF8 / 255)
    static let text = Color(red: 0xE2 / 255, green: 0xE8 / 255, blue: 0xF0 / 255)
    static let textDim = Color(red: 0x94 / 255, green: 0xA3 / 255, blue: 0xB8 / 255)

    static let accent = LinearGradient(colors: [cyan, indigo], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let background = LinearGradient(colors: [navy, deepIndigo], startPoint: .topLeading, endPoint: .bottomTrailing)

    static let nsCyan = NSColor(srgbRed: 0x22 / 255, green: 0xD3 / 255, blue: 0xEE / 255, alpha: 1)
    static let nsNavy = NSColor(srgbRed: 0x0F / 255, green: 0x17 / 255, blue: 0x2A / 255, alpha: 1)
}

extension RGBA {
    var color: Color { Color(.sRGB, red: r, green: g, blue: b, opacity: a) }
}

extension RGBA {
    init?(_ color: NSColor) {
        guard let srgb = color.usingColorSpace(.sRGB) else { return nil }
        self.init(r: Double(srgb.redComponent), g: Double(srgb.greenComponent), b: Double(srgb.blueComponent))
    }
}
