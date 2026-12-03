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
            HUD.show(Uploader.notConfiguredMessage, symbol: "icloud.slash", duration: 2.5)
            openUploadSettings?()
            return
        }
        guard let data = ImageOutput.pngData(capture.image, scale: capture.scale) else { return }
        HUD.show("Uploading…", symbol: "icloud.and.arrow.up", duration: 30)
        Task { @MainActor in
            do {
                let url = try await uploader.upload(data, contentType: "image/png")
                ImageOutput.copyText(url.absoluteString)
                SettingsStore.shared.addRecentUpload(url)
                HUD.show("Uploaded — link copied", symbol: "link.circle.fill", duration: 2.2)
            } catch {
                uploadFailed(error)
            }
        }
    }

    func uploadFailed(_ error: Error) {
        guard case CloudError.outOfCredit = error else {
            HUD.show("Upload failed: \(error.localizedDescription)", symbol: "exclamationmark.triangle.fill", duration: 4)
            return
        }
        HUD.show("Out of credit", symbol: "exclamationmark.triangle.fill", duration: 2.5)
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Out of credit"
        alert.informativeText = "Your Amazshot Cloud account has no credit left for this upload. Add credit in the dashboard, then try again."
        alert.addButton(withTitle: "Open Dashboard")
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn {
            NSWorkspace.shared.open(SettingsStore.shared.cloudDashboard)
        }
    }
}
