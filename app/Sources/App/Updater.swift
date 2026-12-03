import AppKit
import Combine
import Security

struct UpdateError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

@MainActor
final class Updater: ObservableObject {
    static let shared = Updater()

    enum Phase: Equatable { case idle, checking, downloading, installing }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var available: AvailableUpdate?
    @Published private(set) var message: String?
    private var timer: Timer?
    private static let lastCheckKey = "lastUpdateCheck"

    var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    var canInstall: Bool { Self.ownRequirement() != nil && Self.canReplaceBundle }

    func start() {
        if SettingsStore.shared.settings.checkForUpdates { check(manual: false) }
        timer = Timer.scheduledTimer(withTimeInterval: 60 * 60, repeats: true) { _ in
            MainActor.assumeIsolated { Updater.shared.checkIfDue() }
        }
    }

    private func checkIfDue() {
        guard SettingsStore.shared.settings.checkForUpdates,
              Updates.isDue(lastCheck: UserDefaults.standard.object(forKey: Self.lastCheckKey) as? Date, now: Date()) else { return }
        check(manual: false)
    }

    func check(manual: Bool) {
        guard phase == .idle else { return }
        phase = .checking
        message = nil
        Task {
            do {
                let release = try await fetchLatest()
                UserDefaults.standard.set(Date(), forKey: Self.lastCheckKey)
                available = Updates.available(in: release, current: currentVersion)
                phase = .idle
                if let available {
                    if manual {
                        offer(available)
                    } else if SettingsStore.shared.settings.installUpdatesAutomatically, canInstall {
                        install(manual: false)
                    }
                } else if manual {
                    message = "Amazshot \(currentVersion) is the latest version."
                    HUD.show(message!, symbol: "checkmark.circle.fill", duration: 2.5)
                }
            } catch {
                phase = .idle
                guard manual else { return }
                message = "Couldn't check for updates. Try again later."
                HUD.show(message!, symbol: "exclamationmark.triangle.fill", duration: 3)
            }
        }
    }

    private func fetchLatest() async throws -> GitHubRelease {
        var request = URLRequest(url: Updates.apiURL(override: UserDefaults.standard.string(forKey: Updates.overrideKey)), timeoutInterval: 30)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Amazshot/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateError("Unexpected response") }
        return try Updates.parse(data)
    }

    private func offer(_ update: AvailableUpdate) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Amazshot \(update.version) is available"
        alert.informativeText = "You have \(currentVersion)."
            + (canInstall ? " Amazshot will download it, check its signature and relaunch." : " Download it from the release page.")
        alert.addButton(withTitle: canInstall ? "Install and Relaunch" : "Open Release Page")
        alert.addButton(withTitle: "Later")
        if alert.runModal() == .alertFirstButtonReturn { install(manual: true) }
    }

    func install(manual: Bool = true) {
        guard let update = available, phase == .idle else { return }
        guard let requirement = Self.ownRequirement(), Self.canReplaceBundle else {
            NSWorkspace.shared.open(update.page)
            return
        }
        phase = .downloading
        message = nil
        if manual { HUD.show("Downloading Amazshot \(update.version)…", symbol: "arrow.down.circle.fill", duration: 2) }
        Task {
            do {
                let app = try await Self.download(update)
                try Self.verify(app, requirement: requirement, version: update.version)
                phase = .installing
                try swap(to: app)
            } catch {
                phase = .idle
                message = "Update failed: \(error.localizedDescription)"
                NSLog("Amazshot update failed: %@", error.localizedDescription)
                if manual { HUD.show(message!, symbol: "exclamationmark.triangle.fill", duration: 4) }
            }
        }
    }

    private static var canReplaceBundle: Bool {
        let bundle = Bundle.main.bundleURL
        let fm = FileManager.default
        return fm.isWritableFile(atPath: bundle.deletingLastPathComponent().path) && fm.isWritableFile(atPath: bundle.path)
    }

    static func ownRequirement() -> SecRequirement? {
        var me: SecCode?
        var staticMe: SecStaticCode?
        guard SecCodeCopySelf([], &me) == errSecSuccess, let me,
              SecCodeCopyStaticCode(me, [], &staticMe) == errSecSuccess, let staticMe else { return nil }
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(staticMe, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let info = info as? [String: Any] else { return nil }
        let flags = (info[kSecCodeInfoFlags as String] as? NSNumber)?.uint32Value ?? 0
        guard flags & SecCodeSignatureFlags.adhoc.rawValue == 0 else { return nil }
        var requirement: SecRequirement?
        guard SecCodeCopyDesignatedRequirement(staticMe, [], &requirement) == errSecSuccess else { return nil }
        return requirement
    }

    private static func download(_ update: AvailableUpdate) async throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("amazshot-update-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var request = URLRequest(url: update.download, timeoutInterval: 120)
        request.setValue("application/octet-stream", forHTTPHeaderField: "Accept")
        let (file, response) = try await URLSession.shared.download(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateError("The download failed.") }
        let zip = dir.appendingPathComponent(Updates.assetName)
        try FileManager.default.moveItem(at: file, to: zip)
        let unpacked = dir.appendingPathComponent("unpacked")
        try await Task.detached {
            let ditto = Process()
            ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            ditto.arguments = ["-x", "-k", zip.path, unpacked.path]
            try ditto.run()
            ditto.waitUntilExit()
            guard ditto.terminationStatus == 0 else { throw UpdateError("Couldn't unzip the update.") }
        }.value
        try? FileManager.default.removeItem(at: zip)
        let app = unpacked.appendingPathComponent("Amazshot.app")
        guard FileManager.default.fileExists(atPath: app.path) else { throw UpdateError("The update has no Amazshot.app.") }
        return app
    }

    static func verify(_ app: URL, requirement: SecRequirement, version: SemVer) throws {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code else {
            throw UpdateError("The update is not signed.")
        }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode)
        guard SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess else {
            throw UpdateError("The update's signature doesn't match this app.")
        }
        let plist = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
        guard let id = plist?["CFBundleIdentifier"] as? String, id == Bundle.main.bundleIdentifier else {
            throw UpdateError("The update is a different app.")
        }
        guard let short = plist?["CFBundleShortVersionString"] as? String, SemVer(short) == version else {
            throw UpdateError("The update's version doesn't match the release.")
        }
    }

    private func swap(to app: URL) throws {
        let old = Bundle.main.bundleURL
        var trashed: NSURL?
        try FileManager.default.trashItem(at: old, resultingItemURL: &trashed)
        let helper = Process()
        helper.executableURL = URL(fileURLWithPath: "/bin/sh")
        helper.arguments = Updates.swapArguments(pid: getpid(), old: old.path, new: app.path, backup: trashed?.path ?? "")
        do {
            try helper.run()
        } catch {
            if let trashed { try? FileManager.default.moveItem(at: trashed as URL, to: old) }
            throw error
        }
        NSApp.terminate(nil)
    }

    static func relaunch() {
        let helper = Process()
        helper.executableURL = URL(fileURLWithPath: "/bin/sh")
        helper.arguments = Updates.relaunchArguments(pid: getpid(), app: Bundle.main.bundlePath)
        guard (try? helper.run()) != nil else { return }
        NSApp.terminate(nil)
    }
}
