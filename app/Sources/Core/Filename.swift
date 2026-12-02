import Foundation

enum Filename {
    static let defaultTemplate = "Amazshot {yyyy}-{MM}-{dd} at {HH}.{mm}.{ss}"

    static func render(_ template: String, date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        func pad(_ v: Int?, _ width: Int = 2) -> String {
            let s = String(v ?? 0)
            return String(repeating: "0", count: max(0, width - s.count)) + s
        }
        let tokens: [String: String] = [
            "{yyyy}": pad(c.year, 4), "{MM}": pad(c.month), "{dd}": pad(c.day),
            "{HH}": pad(c.hour), "{mm}": pad(c.minute), "{ss}": pad(c.second),
        ]
        var out = template
        for (token, value) in tokens { out = out.replacingOccurrences(of: token, with: value) }
        out = sanitize(out)
        return out.isEmpty ? sanitize(render(defaultTemplate, date: date, calendar: calendar)) : out
    }

    static func sanitize(_ name: String) -> String {
        let forbidden = CharacterSet(charactersIn: "/:\\\0")
        return name.unicodeScalars
            .map { forbidden.contains($0) ? "-" : String($0) }
            .joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func uniqueURL(in folder: URL, base: String, ext: String, exists: (URL) -> Bool) -> URL {
        var candidate = folder.appendingPathComponent("\(base).\(ext)")
        var n = 2
        while exists(candidate) {
            candidate = folder.appendingPathComponent("\(base) (\(n)).\(ext)")
            n += 1
        }
        return candidate
    }

    static func uploadKey(prefix: String, date: Date, random: String, calendar: Calendar = .current) -> String {
        let stamp = render("{yyyy}{MM}{dd}-{HH}{mm}{ss}", date: date, calendar: calendar)
        var p = prefix.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        if !p.isEmpty { p += "/" }
        return "\(p)\(stamp)-\(random).png"
    }

    static func randomID(length: Int = 8) -> String {
        let alphabet = Array("abcdefghijkmnpqrstuvwxyz23456789")
        return String((0..<length).map { _ in alphabet.randomElement()! })
    }
}
