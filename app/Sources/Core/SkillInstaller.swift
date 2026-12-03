import Foundation

struct SkillInstallResult {
    let target: SkillTarget
    let file: String
    let error: String?
}

enum SkillInstaller {
    static func install(_ scope: SkillScope, home: String, cwd: String) -> [SkillInstallResult] {
        let fm = FileManager.default
        let targets = SkillTargets.resolve(scope, home: home, cwd: cwd) { fm.fileExists(atPath: $0) }
        return targets.map { target in
            let folder = URL(fileURLWithPath: target.path).appendingPathComponent(AgentSkill.name, isDirectory: true)
            let file = folder.appendingPathComponent("SKILL.md")
            do {
                try fm.createDirectory(at: folder, withIntermediateDirectories: true)
                try (AgentSkill.markdown + "\n").write(to: file, atomically: true, encoding: .utf8)
                return SkillInstallResult(target: target, file: file.path, error: nil)
            } catch {
                return SkillInstallResult(target: target, file: file.path, error: error.localizedDescription)
            }
        }
    }
}

enum CommandLineTool {
    static let linkPath = "/usr/local/bin/amazshot"
    static let searchPaths = ["/usr/local/bin/amazshot", "/opt/homebrew/bin/amazshot"]

    static func isOurs(linkTarget: String?, executable: String) -> Bool {
        guard let linkTarget else { return false }
        return (linkTarget as NSString).standardizingPath == (executable as NSString).standardizingPath
    }

    static func shellQuoted(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    static func installScript(executable: String) -> String {
        "mkdir -p /usr/local/bin && ln -sf \(shellQuoted(executable)) \(linkPath)"
    }

    static func agentCommand(onPath: Bool, executable: String) -> String {
        (onPath ? "amazshot" : shellQuoted(executable)) + " skill install"
    }
}
