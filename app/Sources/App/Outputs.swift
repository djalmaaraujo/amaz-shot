import AppKit
import UniformTypeIdentifiers

@MainActor
final class Outputs {
    static let shared = Outputs()
    var openUploadSettings: (() -> Void)?

    private var settings: AppSettings { SettingsStore.shared.settings }

    func copy(_ capture: CapturedImage) {
        ImageOutput.copy(capture)
        HUD.show("Copied to clipboard", symbol: "doc.on.doc.fill")
    }

    func save(_ capture: CapturedImage) {
        do {
            let url = try ImageOutput.save(capture, settings: settings)
            HUD.show("Saved \(url.lastPathComponent)", symbol: "square.and.arrow.down.fill")
        } catch {
            HUD.show("Couldn't save: \(error.localizedDescription)", symbol: "exclamationmark.triangle.fill", duration: 3)
        }
    }

    func saveAs(_ capture: CapturedImage, from window: NSWindow?) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = ImageOutput.filename(settings) + ".png"
        panel.directoryURL = URL(fileURLWithPath: settings.expandedSaveFolder, isDirectory: true)
        let handler: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                try ImageOutput.write(capture, to: url)
                HUD.show("Saved \(url.lastPathComponent)", symbol: "square.and.arrow.down.fill")
            } catch {
                HUD.show("Couldn't save: \(error.localizedDescription)", symbol: "exclamationmark.triangle.fill", duration: 3)
            }
        }
        if let window { panel.beginSheetModal(for: window, completionHandler: handler) } else { handler(panel.runModal()) }
    }

    func pin(_ capture: CapturedImage) {
        PinWindow.show(capture)
    }

    func edit(_ capture: CapturedImage) {
        EditorWindowController.show(capture)
    }

    func upload(_ capture: CapturedImage) {
        let uploader: ImageUploader
        do {
            uploader = try Uploader.current()
        } catch {
            notConfigured()
            return
        }
        guard let data = ImageOutput.pngData(capture.image, scale: capture.scale) else { return }
        Task { @MainActor in
            guard let gate = await CloudGate.check(uploads: 1) else { return }
            HUD.show("Uploading…", symbol: "icloud.and.arrow.up", duration: 30)
            do {
                let result = try await uploader.upload(data, contentType: "image/png")
                ImageOutput.copyText(result.url.absoluteString)
                SettingsStore.shared.addRecentUpload(result.url)
                uploaded(count: 1, replaced: result.replacedOldest, gate: gate)
            } catch {
                uploadFailed(error)
            }
        }
    }

    func notConfigured() {
        if SettingsStore.shared.settings.uploadDestination == .cloud, CloudConnection.shared.signedOutElsewhere {
            CloudGate.showSignedOut()
            return
        }
        HUD.show(Uploader.notConfiguredMessage, symbol: "icloud.slash", duration: 3)
        openUploadSettings?()
    }

    func uploaded(count: Int, replaced: Bool, gate: CloudGate.Pass) {
        let copied = count == 1 ? "Uploaded — link copied" : "Uploaded \(count) — links copied"
        if replaced {
            HUD.show("\(copied). Replaced your oldest link", symbol: "arrow.triangle.2.circlepath.icloud.fill", duration: 3)
        } else if gate.nearLimitNotice, let account = SettingsStore.shared.cloudAccount {
            SettingsStore.shared.cloudNearLimitNoticeShown = true
            HUD.show("\(copied). \(CloudLimits.usage(account)) used — past \(account.linkLimit), uploads replace the oldest", symbol: "exclamationmark.icloud.fill", duration: 4.5)
        } else {
            HUD.show(copied, symbol: "link.circle.fill", duration: 2.2)
        }
    }

    func uploadFailed(_ error: Error) {
        switch error {
        case CloudError.unauthorized:
            CloudGate.showSignedOut()
        case CloudError.noPass:
            HUD.show("Amazshot Cloud pass not active", symbol: "exclamationmark.triangle.fill", duration: 2.5)
            CloudGate.showNoPass()
        case CloudError.noUsername:
            HUD.show("Pick your link address first", symbol: "exclamationmark.triangle.fill", duration: 2.5)
            openUploadSettings?()
        default:
            HUD.show("Upload failed: \(error.localizedDescription)", symbol: "exclamationmark.triangle.fill", duration: 4)
        }
    }
}

@MainActor
enum CloudGate {
    struct Pass {
        var nearLimitNotice = false
    }

    static func showSignedOut() {
        HUD.show(CloudSession.uploadSignedOut, symbol: "icloud.slash", duration: 4)
        SettingsWindowController.shared.show(tab: .cloud)
    }

    static func check(uploads: Int) async -> Pass? {
        let store = SettingsStore.shared
        guard store.settings.uploadDestination == .cloud else { return Pass() }
        let account: CloudAccount?
        do {
            account = try await CloudConnection.shared.account(maxAge: 30)
        } catch CloudError.unauthorized {
            showSignedOut()
            return nil
        } catch {
            return Pass()
        }
        guard let account else { return Pass() }
        switch CloudLimits.decide(account, uploads: uploads, askBeforeReplacing: store.settings.cloudAskBeforeReplacing,
                                  nearLimitNoticeShown: store.cloudNearLimitNoticeShown) {
        case let .upload(notice):
            return Pass(nearLimitNotice: notice)
        case .noUsername:
            HUD.show("Pick your link address first", symbol: "exclamationmark.triangle.fill", duration: 2.5)
            Outputs.shared.openUploadSettings?()
            return nil
        case .noPass:
            showNoPass()
            return nil
        case let .confirmReplace(count):
            return confirmReplace(count: count, account: account) ? Pass() : nil
        }
    }

    static func showNoPass() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Your Amazshot Cloud pass is not active"
        alert.informativeText = "Subscribe to upload to Amazshot Cloud: \(SettingsStore.shared.cloudOffer.summary). Cancel any time."
        alert.addButton(withTitle: "Subscribe")
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn {
            CloudConnection.shared.subscribe()
        }
    }

    private static func confirmReplace(count: Int, account: CloudAccount) -> Bool {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = count == 1 ? "This upload will replace your oldest link" : "These uploads will replace your \(count) oldest links"
        alert.informativeText = "You have \(CloudLimits.usage(account)). The oldest \(count == 1 ? "link stops" : "links stop") working and \(count == 1 ? "its image is" : "their images are") deleted. It can take up to an hour to disappear everywhere."
        alert.addButton(withTitle: "Upload")
        alert.addButton(withTitle: "Cancel")
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = "Don't ask again"
        let confirmed = alert.runModal() == .alertFirstButtonReturn
        if confirmed, alert.suppressionButton?.state == .on {
            SettingsStore.shared.settings.cloudAskBeforeReplacing = false
        }
        return confirmed
    }
}
