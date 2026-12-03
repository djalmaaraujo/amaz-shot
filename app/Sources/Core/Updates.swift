import Foundation

struct SemVer: Comparable, CustomStringConvertible {
    let major: Int
    let minor: Int
    let patch: Int

    init(major: Int, minor: Int, patch: Int) {
        self.major = major
        self.minor = minor
        self.patch = patch
    }

    init?(_ text: String) {
        var core = text.trimmingCharacters(in: .whitespaces)
        if core.first == "v" || core.first == "V" { core.removeFirst() }
        if let cut = core.firstIndex(where: { $0 == "-" || $0 == "+" }) { core = String(core[..<cut]) }
        let parts = core.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...3).contains(parts.count) else { return nil }
        var numbers: [Int] = []
        for part in parts {
            guard !part.isEmpty, part.allSatisfy(\.isASCII), part.allSatisfy(\.isNumber), let n = Int(part) else { return nil }
            numbers.append(n)
        }
        while numbers.count < 3 { numbers.append(0) }
        self.init(major: numbers[0], minor: numbers[1], patch: numbers[2])
    }

    static func < (a: SemVer, b: SemVer) -> Bool {
        (a.major, a.minor, a.patch) < (b.major, b.minor, b.patch)
    }

    var description: String { "\(major).\(minor).\(patch)" }
}

struct GitHubRelease: Decodable, Equatable {
    struct Asset: Decodable, Equatable {
        let name: String
        let browserDownloadURL: String

        private enum CodingKeys: String, CodingKey {
            case name
            case browserDownloadURL = "browser_download_url"
        }
    }

    let tagName: String
    let htmlURL: String
    let draft: Bool
    let prerelease: Bool
    let assets: [Asset]

    private enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case htmlURL = "html_url"
        case draft, prerelease, assets
    }

    init(tagName: String, htmlURL: String, draft: Bool = false, prerelease: Bool = false, assets: [Asset]) {
        self.tagName = tagName
        self.htmlURL = htmlURL
        self.draft = draft
        self.prerelease = prerelease
        self.assets = assets
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        tagName = try c.decode(String.self, forKey: .tagName)
        htmlURL = try c.decodeIfPresent(String.self, forKey: .htmlURL) ?? Updates.releasesPage
        draft = try c.decodeIfPresent(Bool.self, forKey: .draft) ?? false
        prerelease = try c.decodeIfPresent(Bool.self, forKey: .prerelease) ?? false
        assets = (try? c.decodeIfPresent([Asset].self, forKey: .assets)) ?? []
    }

    var version: SemVer? { SemVer(tagName) }

    func assetURL(named name: String) -> URL? {
        assets.first { $0.name == name }.flatMap { URL(string: $0.browserDownloadURL) }
    }

    var page: URL { URL(string: htmlURL) ?? URL(string: Updates.releasesPage)! }
}

struct AvailableUpdate: Equatable {
    let version: SemVer
    let download: URL
    let page: URL
}

enum Updates {
    static let defaultAPI = "https://api.github.com/repos/djalmaaraujo/amaz-shot/releases/latest"
    static let releasesPage = "https://github.com/djalmaaraujo/amaz-shot/releases/latest"
    static let overrideKey = "updatesAPI"
    static let assetName = "Amazshot.app.zip"
    static let checkInterval: TimeInterval = 24 * 60 * 60

    static func apiURL(override: String?) -> URL {
        let raw = override?.trimmed ?? ""
        return URL(string: raw.isEmpty ? defaultAPI : raw) ?? URL(string: defaultAPI)!
    }

    static func parse(_ data: Data) throws -> GitHubRelease {
        try JSONDecoder().decode(GitHubRelease.self, from: data)
    }

    static func available(in release: GitHubRelease, current: String) -> AvailableUpdate? {
        guard !release.draft, !release.prerelease,
              let latest = release.version, let mine = SemVer(current), latest > mine,
              let download = release.assetURL(named: assetName) else { return nil }
        return AvailableUpdate(version: latest, download: download, page: release.page)
    }

    static func isDue(lastCheck: Date?, now: Date) -> Bool {
        guard let lastCheck else { return true }
        return now.timeIntervalSince(lastCheck) >= checkInterval || now < lastCheck
    }

    static let swapScript = """
    pid="$1"; old="$2"; new="$3"; backup="$4"
    while kill -0 "$pid" 2>/dev/null; do sleep 0.2; done
    if mv "$old" "$backup"; then
        if mv "$new" "$old"; then rm -rf "$backup"; else mv "$backup" "$old"; fi
    fi
    open "$old"
    """

    static func swapArguments(pid: Int32, old: String, new: String, backup: String) -> [String] {
        ["-c", swapScript, "amazshot-update", String(pid), old, new, backup]
    }

    static let relaunchScript = """
    pid="$1"; app="$2"
    while kill -0 "$pid" 2>/dev/null; do sleep 0.2; done
    open "$app"
    """

    static func relaunchArguments(pid: Int32, app: String) -> [String] {
        ["-c", relaunchScript, "amazshot-relaunch", String(pid), app]
    }
}
