import CoreGraphics
import Foundation

enum AgentAction: String, Equatable, CaseIterable {
    case captureScreen = "capture-screen"
    case captureWindow = "capture-window"
    case captureRect = "capture-rect"
    case captureArea = "capture-area"
    case windows
    case displays
    case edit
    case pin
    case upload
}

struct AgentRequest: Equatable {
    var action: AgentAction
    var token: String = ""
    var key: String = ""
    var output: String?
    var input: String?
    var app: String?
    var windowID: UInt32?
    var displayID: UInt32?
    var rect: CGRect?
    var shadow = false
    var copy = false

    static let replyNotification = "com.djalma.amazshot.agent.reply"

    var isInteractive: Bool { action == .captureArea }

    var url: URL {
        var components = URLComponents()
        components.scheme = "amazshot"
        components.host = "agent"
        components.path = "/" + action.rawValue
        var items = [URLQueryItem(name: "token", value: token), URLQueryItem(name: "key", value: key)]
        if let output { items.append(URLQueryItem(name: "out", value: output)) }
        if let input { items.append(URLQueryItem(name: "in", value: input)) }
        if let app { items.append(URLQueryItem(name: "app", value: app)) }
        if let windowID { items.append(URLQueryItem(name: "window", value: String(windowID))) }
        if let displayID { items.append(URLQueryItem(name: "display", value: String(displayID))) }
        if let rect { items.append(URLQueryItem(name: "rect", value: AgentRequest.format(rect))) }
        if shadow { items.append(URLQueryItem(name: "shadow", value: "1")) }
        if copy { items.append(URLQueryItem(name: "copy", value: "1")) }
        components.queryItems = items
        return components.url!
    }

    init(action: AgentAction) {
        self.action = action
    }

    init?(url: URL) {
        guard url.scheme?.lowercased() == "amazshot", url.host?.lowercased() == "agent",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let action = AgentAction(rawValue: url.lastPathComponent.lowercased()) else { return nil }
        var values: [String: String] = [:]
        for item in components.queryItems ?? [] { values[item.name] = item.value ?? "" }
        self.action = action
        token = values["token"] ?? ""
        key = values["key"] ?? ""
        output = values["out"]
        input = values["in"]
        app = values["app"]
        windowID = values["window"].flatMap { UInt32($0) }
        displayID = values["display"].flatMap { UInt32($0) }
        rect = values["rect"].flatMap(AgentRequest.parseRect)
        shadow = values["shadow"] == "1"
        copy = values["copy"] == "1"
    }

    static func format(_ rect: CGRect) -> String {
        [rect.origin.x, rect.origin.y, rect.width, rect.height].map { String(format: "%g", Double($0)) }.joined(separator: ",")
    }

    static func parseRect(_ text: String) -> CGRect? {
        let numbers = text.split(separator: ",").map { Double($0.trimmingCharacters(in: .whitespaces)) }
        guard numbers.count == 4, numbers.allSatisfy({ $0 != nil }) else { return nil }
        let n = numbers.map { $0! }
        guard n[2] >= 1, n[3] >= 1 else { return nil }
        return CGRect(x: n[0], y: n[1], width: n[2], height: n[3])
    }
}

enum AgentKey {
    static func isValid(_ key: String) -> Bool {
        key.count >= 32 && key.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
    }

    static func matches(_ given: String, _ expected: String) -> Bool {
        guard isValid(expected) else { return false }
        let a = Array(given.utf8), b = Array(expected.utf8)
        guard a.count == b.count else { return false }
        return zip(a, b).reduce(0) { $0 | ($1.0 ^ $1.1) } == 0
    }
}

struct AgentReply: Equatable {
    var token: String
    var path: String?
    var link: String?
    var json: String?
    var error: String?
    var notice: String?

    static func replacedNotice(url: String, linkLimit: Int) -> String {
        "Note: this upload replaced your oldest link (\(url)) to stay within your \(linkLimit)-link limit. It stops working within an hour."
    }

    var userInfo: [String: String] {
        var info = ["token": token]
        if let path { info["path"] = path }
        if let link { info["url"] = link }
        if let json { info["json"] = json }
        if let error { info["error"] = error }
        if let notice { info["notice"] = notice }
        return info
    }

    init(token: String, path: String? = nil, link: String? = nil, json: String? = nil, error: String? = nil, notice: String? = nil) {
        self.token = token
        self.notice = notice
        self.path = path
        self.link = link
        self.json = json
        self.error = error
    }

    init?(userInfo: [AnyHashable: Any]?) {
        guard let info = userInfo as? [String: String], let token = info["token"] else { return nil }
        self.init(token: token, path: info["path"], link: info["url"], json: info["json"], error: info["error"], notice: info["notice"])
    }

    var output: String {
        if let error { return error }
        return [path, link, json].compactMap { $0 }.joined(separator: "\n")
    }
}

enum SkillScope: Equatable {
    case everyAgent
    case project
    case directory(String)
}

struct SkillTarget: Equatable {
    let agent: String
    let path: String
}

enum SkillTargets {
    private static let optional: [(agent: String, marker: String, skills: String)] = [
        ("OpenCode", ".config/opencode", ".config/opencode/skills"),
        ("Codex", ".codex", ".codex/skills"),
        ("Cursor", ".cursor", ".cursor/skills"),
        ("Gemini CLI", ".gemini", ".gemini/skills"),
        ("GitHub Copilot", ".copilot", ".copilot/skills"),
        ("Windsurf", ".codeium/windsurf", ".codeium/windsurf/skills"),
    ]

    static func resolve(_ scope: SkillScope, home: String, cwd: String, exists: (String) -> Bool) -> [SkillTarget] {
        func join(_ base: String, _ rest: String) -> String { (base as NSString).appendingPathComponent(rest) }
        switch scope {
        case let .directory(path):
            return [SkillTarget(agent: "Custom", path: path)]
        case .project:
            return [
                SkillTarget(agent: "Agent Skills standard", path: join(cwd, ".agents/skills")),
                SkillTarget(agent: "Claude Code", path: join(cwd, ".claude/skills")),
            ]
        case .everyAgent:
            return [
                SkillTarget(agent: "Agent Skills standard", path: join(home, ".agents/skills")),
                SkillTarget(agent: "Claude Code", path: join(home, ".claude/skills")),
            ] + optional.filter { exists(join(home, $0.marker)) }.map { SkillTarget(agent: $0.agent, path: join(home, $0.skills)) }
        }
    }
}

enum CLICommand: Equatable {
    case request(AgentRequest)
    case installSkill(SkillScope)
    case printSkill
    case help
    case version
}

struct CLIError: Error, Equatable {
    let message: String
}

enum CLI {
    static func parse(_ arguments: [String]) -> Result<CLICommand, CLIError> {
        var args = arguments
        guard let first = args.first else { return .success(.help) }
        args.removeFirst()
        switch first {
        case "help", "-h", "--help": return .success(.help)
        case "version", "-v", "--version": return .success(.version)
        case "skill": return parseSkill(args)
        case "capture": return parseCapture(args)
        case "windows": return .success(.request(AgentRequest(action: .windows)))
        case "displays": return .success(.request(AgentRequest(action: .displays)))
        case "edit", "pin", "upload": return parseFileCommand(first, args)
        default: return .failure(CLIError(message: "Unknown command '\(first)'. Run 'amazshot help'."))
        }
    }

    private static func parseSkill(_ args: [String]) -> Result<CLICommand, CLIError> {
        switch args.first {
        case "print": return .success(.printSkill)
        case "install":
            let rest = Array(args.dropFirst())
            if rest.isEmpty { return .success(.installSkill(.everyAgent)) }
            if rest == ["--project"] { return .success(.installSkill(.project)) }
            if rest.count == 2, rest[0] == "--dir" { return .success(.installSkill(.directory(rest[1]))) }
            return .failure(CLIError(message: "Usage: amazshot skill install [--project | --dir DIR]"))
        default: return .failure(CLIError(message: "Usage: amazshot skill install [--project | --dir DIR] | amazshot skill print"))
        }
    }

    private static func parseFileCommand(_ name: String, _ args: [String]) -> Result<CLICommand, CLIError> {
        var copy = false
        var files: [String] = []
        for arg in args {
            if arg == "--copy" { copy = true } else if arg.hasPrefix("-") {
                return .failure(CLIError(message: "Unknown option '\(arg)' for \(name)."))
            } else { files.append(arg) }
        }
        guard files.count == 1 else { return .failure(CLIError(message: "Usage: amazshot \(name) FILE")) }
        var request = AgentRequest(action: AgentAction(rawValue: name)!)
        request.input = files[0]
        request.copy = copy
        return .success(.request(request))
    }

    private static func parseCapture(_ args: [String]) -> Result<CLICommand, CLIError> {
        guard let target = args.first else {
            return .failure(CLIError(message: "Usage: amazshot capture screen|window|rect|area [options]"))
        }
        var request: AgentRequest
        var rest = Array(args.dropFirst())
        switch target {
        case "screen", "fullscreen": request = AgentRequest(action: .captureScreen)
        case "window": request = AgentRequest(action: .captureWindow)
        case "area": request = AgentRequest(action: .captureArea)
        case "rect":
            guard let spec = rest.first, let rect = AgentRequest.parseRect(spec) else {
                return .failure(CLIError(message: "Usage: amazshot capture rect X,Y,WIDTH,HEIGHT (points, top-left of the main display)"))
            }
            request = AgentRequest(action: .captureRect)
            request.rect = rect
            rest.removeFirst()
        default:
            return .failure(CLIError(message: "Unknown capture target '\(target)'. Use screen, window, rect or area."))
        }
        while !rest.isEmpty {
            let option = rest.removeFirst()
            func value() -> String? { rest.isEmpty ? nil : rest.removeFirst() }
            switch option {
            case "-o", "--output":
                guard let v = value() else { return .failure(CLIError(message: "\(option) needs a path.")) }
                request.output = v
            case "--copy": request.copy = true
            case "--shadow" where request.action == .captureWindow: request.shadow = true
            case "--app" where request.action == .captureWindow:
                guard let v = value() else { return .failure(CLIError(message: "--app needs a name.")) }
                request.app = v
            case "--id" where request.action == .captureWindow:
                guard let v = value(), let id = UInt32(v) else { return .failure(CLIError(message: "--id needs a window number.")) }
                request.windowID = id
            case "--display" where request.action == .captureScreen:
                guard let v = value(), let id = UInt32(v) else { return .failure(CLIError(message: "--display needs a display id.")) }
                request.displayID = id
            default:
                return .failure(CLIError(message: "Unknown option '\(option)' for capture \(target)."))
            }
        }
        return .success(.request(request))
    }

    static let help = """
    amazshot — drive Amazshot from the shell (built for AI agents and scripts)

    Captures run inside the Amazshot app, so only the app needs Screen Recording
    access. The app starts in the background if it isn't running.

    USAGE
      amazshot capture screen [--display ID] [-o FILE] [--copy]
      amazshot capture window [--app NAME | --id ID] [--shadow] [-o FILE] [--copy]
      amazshot capture rect X,Y,W,H [-o FILE] [--copy]     points, top-left of main display
      amazshot capture area [-o FILE] [--copy]             a person drags the selection
      amazshot windows                                      on-screen windows as JSON, front first
      amazshot displays                                     displays as JSON
      amazshot edit FILE                                    open an image in the editor
      amazshot pin FILE                                     float an image above all windows
      amazshot upload FILE [--copy]                         upload to Amazshot Cloud or the user's bucket, print the URL
      amazshot skill install                                install the agent skill for every agent found
                                                            (~/.agents/skills, ~/.claude/skills, OpenCode,
                                                            Codex, Cursor, Gemini CLI, Copilot, Windsurf)
      amazshot skill install --project                      into ./.agents/skills and ./.claude/skills
      amazshot skill install --dir DIR                      into DIR/amazshot/SKILL.md
      amazshot skill print                                  print the agent skill
      amazshot version

    Captures print the PNG path. Without -o the file goes to a temporary folder.
    Errors go to stderr with exit code 1.
    """
}
