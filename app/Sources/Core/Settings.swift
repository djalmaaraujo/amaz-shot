import Foundation

enum CaptureAction: String, Codable, CaseIterable {
    case area, fullscreen, window, delayedArea, repeatArea, openClipboard, uploadLast

    var title: String {
        switch self {
        case .area: return "Capture Area"
        case .fullscreen: return "Capture Fullscreen"
        case .window: return "Capture Window"
        case .delayedArea: return "Delayed Area Capture"
        case .repeatArea: return "Repeat Last Area"
        case .openClipboard: return "Open from Clipboard"
        case .uploadLast: return "Upload Last Capture"
        }
    }

    var hotKeyID: UInt32 { UInt32(Self.allCases.firstIndex(of: self)! + 1) }

    static func forHotKeyID(_ id: UInt32) -> CaptureAction? {
        let index = Int(id) - 1
        return allCases.indices.contains(index) ? allCases[index] : nil
    }
}

enum AfterCapture: String, Codable, CaseIterable {
    case thumbnail, editor

    var title: String {
        switch self {
        case .thumbnail: return "Show a thumbnail"
        case .editor: return "Open the editor"
        }
    }
}

struct AppSettings: Codable, Equatable {
    var afterCapture: AfterCapture = .thumbnail
    var thumbnailSeconds: Double = 6
    var copyToClipboard = true
    var closeEditorOnCopy = true
    var autoSave = false
    var saveFolder = "~/Pictures/Amazshot"
    var filenameTemplate = Filename.defaultTemplate
    var showCrosshair = true
    var showMagnifier = true
    var windowShadow = true
    var playSound = true
    var delaySeconds: Int = 3
    var shortcuts: [CaptureAction: KeyCombo] = AppSettings.defaultShortcuts
    var s3 = S3Config()
    var uploadDestination: UploadDestination = .s3
    var cloudLinkKind: CloudLinkKind = .page
    var cloudAskBeforeReplacing = true
    var checkForUpdates = true
    var installUpdatesAutomatically = false

    static let defaultShortcuts: [CaptureAction: KeyCombo] = [
        .fullscreen: KeyCombo(keyCode: 0x12, modifiers: KeyCombo.command | KeyCombo.shift),
        .area: KeyCombo(keyCode: 0x13, modifiers: KeyCombo.command | KeyCombo.shift),
        .window: KeyCombo(keyCode: 0x16, modifiers: KeyCombo.command | KeyCombo.shift),
        .uploadLast: KeyCombo(keyCode: 0x20, modifiers: KeyCombo.command | KeyCombo.shift),
    ]
    static let shortcutsVersion = 2
    static let shortcutsAddedInVersion: [CaptureAction: Int] = [.uploadLast: 2]

    static func migrateShortcuts(_ shortcuts: [CaptureAction: KeyCombo], from version: Int) -> [CaptureAction: KeyCombo] {
        var result = shortcuts
        for (action, added) in shortcutsAddedInVersion where added > version && result[action] == nil {
            guard let combo = defaultShortcuts[action], !result.values.contains(combo) else { continue }
            result[action] = combo
        }
        return result
    }

    init() {}

    private enum CodingKeys: String, CodingKey {
        case afterCapture, thumbnailSeconds, copyToClipboard, closeEditorOnCopy, autoSave, saveFolder, filenameTemplate
        case showCrosshair, showMagnifier, windowShadow, playSound, delaySeconds, shortcuts, shortcutsVersion, s3
        case uploadDestination, cloudLinkKind, cloudAskBeforeReplacing
        case checkForUpdates, installUpdatesAutomatically
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppSettings()
        afterCapture = (try? c.decodeIfPresent(AfterCapture.self, forKey: .afterCapture)) ?? d.afterCapture
        thumbnailSeconds = try c.decodeIfPresent(Double.self, forKey: .thumbnailSeconds) ?? d.thumbnailSeconds
        copyToClipboard = try c.decodeIfPresent(Bool.self, forKey: .copyToClipboard) ?? d.copyToClipboard
        closeEditorOnCopy = try c.decodeIfPresent(Bool.self, forKey: .closeEditorOnCopy) ?? d.closeEditorOnCopy
        autoSave = try c.decodeIfPresent(Bool.self, forKey: .autoSave) ?? d.autoSave
        saveFolder = try c.decodeIfPresent(String.self, forKey: .saveFolder) ?? d.saveFolder
        filenameTemplate = try c.decodeIfPresent(String.self, forKey: .filenameTemplate) ?? d.filenameTemplate
        showCrosshair = try c.decodeIfPresent(Bool.self, forKey: .showCrosshair) ?? d.showCrosshair
        showMagnifier = try c.decodeIfPresent(Bool.self, forKey: .showMagnifier) ?? d.showMagnifier
        windowShadow = try c.decodeIfPresent(Bool.self, forKey: .windowShadow) ?? d.windowShadow
        playSound = try c.decodeIfPresent(Bool.self, forKey: .playSound) ?? d.playSound
        delaySeconds = try c.decodeIfPresent(Int.self, forKey: .delaySeconds) ?? d.delaySeconds
        let raw = (try? c.decodeIfPresent([String: KeyCombo].self, forKey: .shortcuts)) ?? nil
        let version = (try? c.decodeIfPresent(Int.self, forKey: .shortcutsVersion)) ?? 1
        shortcuts = raw.map { dict in
            Self.migrateShortcuts(Dictionary(uniqueKeysWithValues: dict.compactMap { k, v in CaptureAction(rawValue: k).map { ($0, v) } }), from: version)
        } ?? d.shortcuts
        s3 = (try? c.decodeIfPresent(S3Config.self, forKey: .s3)) ?? d.s3
        uploadDestination = (try? c.decodeIfPresent(UploadDestination.self, forKey: .uploadDestination)) ?? d.uploadDestination
        cloudLinkKind = (try? c.decodeIfPresent(CloudLinkKind.self, forKey: .cloudLinkKind)) ?? d.cloudLinkKind
        cloudAskBeforeReplacing = (try? c.decodeIfPresent(Bool.self, forKey: .cloudAskBeforeReplacing)) ?? d.cloudAskBeforeReplacing
        checkForUpdates = (try? c.decodeIfPresent(Bool.self, forKey: .checkForUpdates)) ?? d.checkForUpdates
        installUpdatesAutomatically = (try? c.decodeIfPresent(Bool.self, forKey: .installUpdatesAutomatically)) ?? d.installUpdatesAutomatically
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(afterCapture, forKey: .afterCapture)
        try c.encode(thumbnailSeconds, forKey: .thumbnailSeconds)
        try c.encode(copyToClipboard, forKey: .copyToClipboard)
        try c.encode(closeEditorOnCopy, forKey: .closeEditorOnCopy)
        try c.encode(autoSave, forKey: .autoSave)
        try c.encode(saveFolder, forKey: .saveFolder)
        try c.encode(filenameTemplate, forKey: .filenameTemplate)
        try c.encode(showCrosshair, forKey: .showCrosshair)
        try c.encode(showMagnifier, forKey: .showMagnifier)
        try c.encode(windowShadow, forKey: .windowShadow)
        try c.encode(playSound, forKey: .playSound)
        try c.encode(delaySeconds, forKey: .delaySeconds)
        try c.encode(Dictionary(uniqueKeysWithValues: shortcuts.map { ($0.key.rawValue, $0.value) }), forKey: .shortcuts)
        try c.encode(Self.shortcutsVersion, forKey: .shortcutsVersion)
        try c.encode(s3, forKey: .s3)
        try c.encode(uploadDestination, forKey: .uploadDestination)
        try c.encode(cloudLinkKind, forKey: .cloudLinkKind)
        try c.encode(cloudAskBeforeReplacing, forKey: .cloudAskBeforeReplacing)
        try c.encode(checkForUpdates, forKey: .checkForUpdates)
        try c.encode(installUpdatesAutomatically, forKey: .installUpdatesAutomatically)
    }

    var expandedSaveFolder: String { (saveFolder as NSString).expandingTildeInPath }

    func conflictingAction(for combo: KeyCombo, excluding action: CaptureAction) -> CaptureAction? {
        shortcuts.first { $0.key != action && $0.value == combo }?.key
    }
}

enum URLCommand: Equatable {
    case capture(CaptureAction)
    case delayed(seconds: Int)
    case openClipboard
    case settings
    case setup
    case checkForUpdates
    case cloudActivate(id: String, token: String)
    case agent(AgentRequest)

    static func parse(_ url: URL) -> URLCommand? {
        guard url.scheme?.lowercased() == "amazshot" else { return nil }
        if url.host?.lowercased() == "agent" { return AgentRequest(url: url).map(URLCommand.agent) }
        let parts = ([url.host ?? ""] + url.pathComponents.filter { $0 != "/" }).map { $0.lowercased() }
        switch parts.first {
        case "capture", "grab":
            switch parts.dropFirst().first {
            case "area": return .capture(.area)
            case "fullscreen": return .capture(.fullscreen)
            case "window": return .capture(.window)
            case "repeat": return .capture(.repeatArea)
            case "delayed":
                if parts.count > 2, let s = Int(parts[2]), (1...60).contains(s) { return .delayed(seconds: s) }
                return .capture(.delayedArea)
            default: return nil
            }
        case "open":
            return parts.dropFirst().first == "clipboard" ? .openClipboard : nil
        case "settings":
            return .settings
        case "setup":
            return .setup
        case "cloud":
            guard parts.dropFirst().first == "activate" else { return nil }
            let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            func value(_ name: String) -> String? { query.first { $0.name == name }?.value?.trimmed }
            guard let id = value("id"), !id.isEmpty, let token = value("t"), !token.isEmpty else { return nil }
            return .cloudActivate(id: id, token: token)
        case "update", "updates":
            return parts.count == 1 || parts[1] == "check" ? .checkForUpdates : nil
        default:
            return nil
        }
    }
}
