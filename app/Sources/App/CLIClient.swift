import Foundation

enum CLIClient {
    static func run(_ arguments: [String]) -> Never {
        switch CLI.parse(arguments) {
        case let .failure(error):
            fail(error.message)
        case .success(.help):
            print(CLI.help)
            exit(0)
        case .success(.version):
            print(appBundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown")
            exit(0)
        case .success(.printSkill):
            print(AgentSkill.markdown)
            exit(0)
        case let .success(.installSkill(scope)):
            installSkill(scope)
        case let .success(.request(request)):
            send(resolved(request))
        }
    }

    private static var appBundle: Bundle {
        let executable = executableURL.resolvingSymlinksInPath()
        let app = executable.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return Bundle(url: app) ?? .main
    }

    private static var executableURL: URL {
        var size: UInt32 = 0
        _NSGetExecutablePath(nil, &size)
        var buffer = [CChar](repeating: 0, count: Int(size) + 1)
        guard _NSGetExecutablePath(&buffer, &size) == 0 else { return Bundle.main.executableURL ?? URL(fileURLWithPath: "/") }
        return URL(fileURLWithPath: String(cString: buffer))
    }

    private static func installSkill(_ scope: SkillScope) -> Never {
        var scope = scope
        if case let .directory(path) = scope { scope = .directory(absolute(path)) }
        let home = ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory()
        let results = SkillInstaller.install(scope, home: home, cwd: FileManager.default.currentDirectoryPath)
        for result in results {
            if let error = result.error {
                FileHandle.standardError.write(Data("\(result.target.agent): couldn't write \(result.file): \(error)\n".utf8))
            } else {
                print("\(result.target.agent): \(result.file)")
            }
        }
        exit(results.contains { $0.error != nil } ? 1 : 0)
    }

    private static func resolved(_ request: AgentRequest) -> AgentRequest {
        var request = request
        request.token = UUID().uuidString
        request.key = AgentKeyStore.load()
        request.output = request.output.map(absolute)
        request.input = request.input.map(absolute)
        if let input = request.input, !FileManager.default.fileExists(atPath: input) {
            fail("File not found: \(input)")
        }
        return request
    }

    private static func send(_ request: AgentRequest) -> Never {
        let center = DistributedNotificationCenter.default()
        let observer = center.addObserver(forName: NSNotification.Name(AgentRequest.replyNotification), object: nil, queue: .main) { note in
            guard let reply = AgentReply(userInfo: note.userInfo), reply.token == request.token else { return }
            if reply.error != nil { fail(reply.output) }
            print(reply.output)
            if let notice = reply.notice { FileHandle.standardError.write(Data((notice + "\n").utf8)) }
            exit(0)
        }
        withExtendedLifetime(observer) {
            let open = Process()
            open.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            open.arguments = ["-g", "-a", appBundle.bundlePath, request.url.absoluteString]
            do {
                try open.run()
                open.waitUntilExit()
            } catch {
                fail("Couldn't reach Amazshot: \(error.localizedDescription)")
            }
            guard open.terminationStatus == 0 else { fail("Couldn't open Amazshot. Is it installed in /Applications?") }
            let timeout: TimeInterval = request.isInteractive ? 300 : 30
            DispatchQueue.main.asyncAfter(deadline: .now() + timeout) {
                fail("Amazshot didn't answer within \(Int(timeout)) seconds.")
            }
            CFRunLoopRun()
        }
        exit(1)
    }

    private static func absolute(_ path: String) -> String {
        let expanded = (path as NSString).expandingTildeInPath
        if expanded.hasPrefix("/") { return expanded }
        return URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(expanded).standardizedFileURL.path
    }

    private static func fail(_ message: String) -> Never {
        FileHandle.standardError.write(Data((message + "\n").utf8))
        exit(1)
    }
}
