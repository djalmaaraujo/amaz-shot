import AppKit
import UniformTypeIdentifiers

@MainActor
struct AgentService {
    let capture: CaptureController

    func handle(_ request: AgentRequest) {
        guard AgentKey.matches(request.key, AgentKeyStore.load()) else {
            NSLog("Amazshot: ignored an agent link without a valid key")
            return
        }
        Task { @MainActor in
            let reply: AgentReply
            do {
                reply = try await perform(request)
            } catch {
                reply = AgentReply(token: request.token, error: error.localizedDescription)
            }
            Self.send(reply)
        }
    }

    static func send(_ reply: AgentReply) {
        DistributedNotificationCenter.default().postNotificationName(
            NSNotification.Name(AgentRequest.replyNotification), object: nil, userInfo: reply.userInfo, deliverImmediately: true
        )
    }

    private func perform(_ request: AgentRequest) async throws -> AgentReply {
        switch request.action {
        case .windows:
            return AgentReply(token: request.token, json: try Self.json(Self.windowList()))
        case .displays:
            return AgentReply(token: request.token, json: try Self.json(Self.displayList()))
        case .captureScreen, .captureWindow, .captureRect, .captureArea:
            try requirePermission()
            let image = try await captureImage(request)
            return try deliver(image, request)
        case .edit, .pin:
            let url = try inputURL(request)
            guard let image = ImageOutput.load(url) else { throw AgentError("Couldn't read an image from \(url.path).") }
            if request.action == .edit { Outputs.shared.edit(image) } else { Outputs.shared.pin(image) }
            NSApp.activate(ignoringOtherApps: true)
            return AgentReply(token: request.token, path: url.path)
        case .upload:
            let url = try inputURL(request)
            let data = try Data(contentsOf: url)
            let type = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
            let result: UploadResult
            do {
                result = try await Uploader.current().upload(data, contentType: type)
            } catch CloudError.unauthorized {
                throw AgentError("\(CloudSession.uploadSignedOut). \(CloudSession.signedOutNotice)")
            } catch CloudError.noPass {
                throw AgentError("Your Amazshot Cloud pass is not active. Subscribe at \(CloudAPI.billingURL.absoluteString)")
            }
            let link = result.url
            SettingsStore.shared.addRecentUpload(link)
            if request.copy { ImageOutput.copyText(link.absoluteString) }
            let notice = result.replacedURL.map {
                AgentReply.replacedNotice(url: $0, linkLimit: result.linkLimit ?? SettingsStore.shared.cloudAccount?.linkLimit ?? CloudAccount.defaultLinkLimit)
            }
            return AgentReply(token: request.token, link: link.absoluteString, notice: notice)
        }
    }

    private func requirePermission() throws {
        guard ScreenCapture.hasPermission else {
            PermissionSetup.shared.show()
            throw AgentError("Amazshot needs Screen Recording access. Turn it on in System Settings → Privacy & Security → Screen & System Audio Recording.")
        }
    }

    private func captureImage(_ request: AgentRequest) async throws -> CapturedImage {
        switch request.action {
        case .captureScreen:
            let screen = request.displayID.map { id in NSScreen.screens.first { $0.displayID == id } } ?? NSScreen.screens.first
            guard let screen else { throw AgentError("No display with id \(request.displayID ?? 0). Run 'amazshot displays'.") }
            guard let frozen = try await ScreenCapture.freeze(screens: [screen]).first else { throw CaptureError.noDisplay }
            return CapturedImage(image: frozen.image, scale: frozen.scale)
        case .captureWindow:
            return try await ScreenCapture.captureWindow(id: try windowID(request), shadow: request.shadow)
        case .captureRect:
            return try await captureRect(request.rect ?? .zero)
        default:
            return try await withCheckedThrowingContinuation { continuation in
                capture.selectArea { image in
                    if let image { continuation.resume(returning: image) } else { continuation.resume(throwing: AgentError("Cancelled")) }
                }
            }
        }
    }

    private func windowID(_ request: AgentRequest) throws -> CGWindowID {
        if let id = request.windowID { return id }
        let windows = Self.windowList()
        guard let app = request.app?.lowercased() else {
            guard let front = windows.first, let id = front["id"] as? Int else { throw CaptureError.noWindow }
            return CGWindowID(id)
        }
        let match = windows.first { ($0["app"] as? String)?.lowercased() == app }
            ?? windows.first { ($0["app"] as? String)?.lowercased().contains(app) == true }
        guard let match, let id = match["id"] as? Int else {
            throw AgentError("No on-screen window for '\(request.app ?? "")'. Run 'amazshot windows'.")
        }
        return CGWindowID(id)
    }

    private func captureRect(_ rect: CGRect) async throws -> CapturedImage {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        let cocoa = Geometry.cocoaRect(fromQuartz: rect, primaryScreenHeight: primaryHeight)
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(CGPoint(x: cocoa.midX, y: cocoa.midY)) }) else {
            throw AgentError("That rectangle isn't on any display.")
        }
        let local = cocoa.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY)
            .intersection(CGRect(origin: .zero, size: screen.frame.size))
        guard let frozen = try await ScreenCapture.freeze(screens: [screen]).first, !local.isEmpty else { throw CaptureError.noDisplay }
        let pixels = Geometry.pixelRect(forViewRect: local, viewHeight: screen.frame.height, scale: frozen.scale)
        guard let image = frozen.image.cropping(to: pixels) else { throw AgentError("That rectangle is empty.") }
        return CapturedImage(image: image, scale: frozen.scale)
    }

    private func deliver(_ image: CapturedImage, _ request: AgentRequest) throws -> AgentReply {
        let url = URL(fileURLWithPath: request.output ?? Self.temporaryPath())
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try ImageOutput.write(image, to: url)
        ImageOutput.rememberLast(image)
        if request.copy { ImageOutput.copy(image) }
        return AgentReply(token: request.token, path: url.path)
    }

    private func inputURL(_ request: AgentRequest) throws -> URL {
        guard let path = request.input, FileManager.default.fileExists(atPath: path) else {
            throw AgentError("File not found: \(request.input ?? "")")
        }
        return URL(fileURLWithPath: path)
    }

    static func temporaryPath() -> String {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Amazshot", isDirectory: true)
        let name = Filename.uploadKey(prefix: "", date: Date(), random: Filename.randomID())
        return folder.appendingPathComponent("amazshot-" + name.trimmingCharacters(in: CharacterSet(charactersIn: "/"))).path
    }

    static func windowList() -> [[String: Any]] {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return [] }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        return list.compactMap { info in
            guard (info[kCGWindowLayer as String] as? Int) == 0,
                  (info[kCGWindowOwnerPID as String] as? Int32) != ownPID,
                  ((info[kCGWindowAlpha as String] as? Double) ?? 1) > 0.01,
                  let number = info[kCGWindowNumber as String] as? Int,
                  let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
                  bounds.width > 40, bounds.height > 40
            else { return nil }
            return [
                "id": number,
                "app": info[kCGWindowOwnerName as String] as? String ?? "",
                "title": info[kCGWindowName as String] as? String ?? "",
                "pid": info[kCGWindowOwnerPID as String] as? Int ?? 0,
                "frame": ["x": bounds.minX, "y": bounds.minY, "width": bounds.width, "height": bounds.height],
            ]
        }
    }

    static func displayList() -> [[String: Any]] {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        return NSScreen.screens.enumerated().map { index, screen in
            let quartz = CGRect(x: screen.frame.minX, y: primaryHeight - screen.frame.maxY, width: screen.frame.width, height: screen.frame.height)
            return [
                "id": Int(screen.displayID ?? 0),
                "name": screen.localizedName,
                "main": index == 0,
                "scale": screen.backingScaleFactor,
                "frame": ["x": quartz.minX, "y": quartz.minY, "width": quartz.width, "height": quartz.height],
            ]
        }
    }

    static func json(_ value: Any) throws -> String {
        let data = try JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        return String(decoding: data, as: UTF8.self)
    }
}

struct AgentError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

enum AgentKeyStore {
    static var url: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Amazshot/agent.key")
    }

    static func load() -> String {
        if let existing = try? String(contentsOf: url, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
           AgentKey.isValid(existing) {
            return existing
        }
        let key = (0..<48).map { _ in "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789".randomElement()! }
        let text = String(key)
        let folder = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: url.path, contents: Data(text.utf8), attributes: [.posixPermissions: 0o600])
        return (try? String(contentsOf: url, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)) ?? text
    }
}
