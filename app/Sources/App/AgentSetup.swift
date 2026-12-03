import AppKit

@MainActor
enum AgentSetup {
    static var executable: String {
        (Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0])).resolvingSymlinksInPath().path
    }

    static var installedCommandPath: String? {
        CommandLineTool.searchPaths.first { path in
            guard FileManager.default.fileExists(atPath: path) else { return false }
            let target = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
            return CommandLineTool.isOurs(linkTarget: target, executable: executable)
        }
    }

    static func installCommandLineTool() {
        if let path = installedCommandPath {
            HUD.show("amazshot is already installed at \(path)", symbol: "terminal", duration: 2.5)
            return
        }
        let shell = CommandLineTool.installScript(executable: executable)
        let escaped = shell.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        var error: NSDictionary?
        NSAppleScript(source: "do shell script \"\(escaped)\" with administrator privileges")?.executeAndReturnError(&error)
        if let error {
            if (error[NSAppleScript.errorNumber] as? Int) == -128 { return }
            let message = error[NSAppleScript.errorMessage] as? String ?? "unknown error"
            HUD.show("Couldn't install amazshot: \(message)", symbol: "exclamationmark.triangle.fill", duration: 4)
            return
        }
        HUD.show("Installed amazshot in /usr/local/bin", symbol: "terminal.fill", duration: 2.5)
    }

    static func installSkill() {
        let results = SkillInstaller.install(.everyAgent, home: NSHomeDirectory(), cwd: "/")
        let alert = NSAlert()
        let failed = results.filter { $0.error != nil }
        alert.messageText = failed.isEmpty ? "Your AI agents can now use Amazshot" : "Some agents didn't get the skill"
        alert.informativeText = results.map { result in
            "\(result.error == nil ? "✓" : "✗") \(result.target.agent)\n   \(result.error ?? result.file)"
        }.joined(separator: "\n")
            + (installedCommandPath == nil ? "\n\nThe skill calls the amazshot command. Install it too: Command Line & AI Agents → Install Command Line Tool." : "")
        alert.alertStyle = failed.isEmpty ? .informational : .warning
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    static func copyAgentCommand() {
        let command = CommandLineTool.agentCommand(onPath: installedCommandPath != nil, executable: executable)
        ImageOutput.copyText(command)
        HUD.show("Copied — paste it into your agent or terminal", symbol: "doc.on.clipboard", duration: 2.2)
    }
}
