import AppKit

@MainActor
final class CaptureController {
    private var session: SelectionSession?
    private var busy = false
    private var lastArea: (displayID: CGDirectDisplayID, rect: CGRect)?
    private var agentCompletion: ((CapturedImage?) -> Void)?
    private var agentSelectionID = 0
    private var shutter: NSSound? = {
        let path = "/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds/system/Grab.aif"
        return NSSound(contentsOfFile: path, byReference: true)
    }()

    private var settings: AppSettings { SettingsStore.shared.settings }

    func perform(_ action: CaptureAction) {
        switch action {
        case .area: startSelection(.area)
        case .window: startSelection(.window)
        case .fullscreen: captureFullscreen()
        case .delayedArea: delayed(seconds: settings.delaySeconds)
        case .repeatArea: repeatArea()
        case .openClipboard: openClipboard()
        case .uploadLast: uploadLast()
        }
    }

    func delayed(seconds: Int) {
        guard ScreenCapture.ensurePermission() else { return }
        countdown(seconds)
    }

    private func countdown(_ n: Int) {
        guard n > 0 else {
            startSelection(.area)
            return
        }
        HUD.show("Capturing in \(n)…", symbol: "timer", duration: 0.9)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.countdown(n - 1) }
    }

    func selectArea(completion: @escaping (CapturedImage?) -> Void) {
        guard agentCompletion == nil else { return completion(nil) }
        agentCompletion = completion
        guard startSelection(.area) else { return finishAgent(nil) }
        agentSelectionID += 1
        let id = agentSelectionID
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.agentSelectionTimeout) { [weak self] in
            guard let self, self.agentCompletion != nil, self.agentSelectionID == id else { return }
            self.session?.finish(nil)
        }
    }

    static let agentSelectionTimeout: TimeInterval = 290

    private func finishAgent(_ capture: CapturedImage?) {
        let completion = agentCompletion
        agentCompletion = nil
        completion?(capture)
    }

    @discardableResult
    func startSelection(_ mode: SelectionMode) -> Bool {
        guard session == nil, !busy, ScreenCapture.ensurePermission() else { return false }
        busy = true
        Task { @MainActor in
            defer { busy = false }
            do {
                let frozen = try await ScreenCapture.freeze()
                guard !frozen.isEmpty else { return finishAgent(nil) }
                let session = SelectionSession(frozen: frozen, mode: mode, settings: settings) { [weak self] result in
                    self?.session = nil
                    self?.finishSelection(result)
                }
                self.session = session
                session.show()
            } catch {
                finishAgent(nil)
                ScreenCapture.reportFailure(error)
            }
        }
        return true
    }

    private func finishSelection(_ result: SelectionResult?) {
        guard let result else { return finishAgent(nil) }
        switch result {
        case let .area(frozen, rect):
            let pixels = Geometry.pixelRect(forViewRect: rect, viewHeight: frozen.screen.frame.height, scale: frozen.scale)
            guard let image = frozen.image.cropping(to: pixels) else { return finishAgent(nil) }
            lastArea = (frozen.displayID, rect)
            deliver(CapturedImage(image: image, scale: frozen.scale))
        case let .screen(frozen):
            deliver(CapturedImage(image: frozen.image, scale: frozen.scale))
        case let .window(info):
            Task { @MainActor in
                do {
                    deliver(try await ScreenCapture.captureWindow(id: info.id, shadow: settings.windowShadow))
                } catch {
                    finishAgent(nil)
                    ScreenCapture.reportFailure(error, "Window capture failed")
                }
            }
        }
    }

    func captureFullscreen() {
        guard session == nil, !busy, ScreenCapture.ensurePermission(), let screen = NSScreen.withMouse else { return }
        busy = true
        Task { @MainActor in
            defer { busy = false }
            do {
                guard let frozen = try await ScreenCapture.freeze(screens: [screen]).first else { return }
                deliver(CapturedImage(image: frozen.image, scale: frozen.scale))
            } catch {
                ScreenCapture.reportFailure(error)
            }
        }
    }

    func repeatArea() {
        guard let lastArea else {
            startSelection(.area)
            return
        }
        guard session == nil, !busy, ScreenCapture.ensurePermission(),
              let screen = NSScreen.screens.first(where: { $0.displayID == lastArea.displayID }) else { return }
        busy = true
        Task { @MainActor in
            defer { busy = false }
            do {
                guard let frozen = try await ScreenCapture.freeze(screens: [screen]).first else { return }
                let pixels = Geometry.pixelRect(forViewRect: lastArea.rect, viewHeight: screen.frame.height, scale: frozen.scale)
                guard let image = frozen.image.cropping(to: pixels) else { return }
                deliver(CapturedImage(image: image, scale: frozen.scale))
            } catch {
                ScreenCapture.reportFailure(error)
            }
        }
    }

    func openClipboard() {
        guard let capture = ImageOutput.fromPasteboard() else {
            HUD.show("No image on the clipboard", symbol: "doc.on.clipboard", duration: 2)
            return
        }
        EditorWindowController.show(capture)
    }

    func openFile() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .heic, .tiff, .gif, .bmp, .image]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let capture = ImageOutput.load(url) else {
            HUD.show("Couldn't open that image", symbol: "exclamationmark.triangle.fill", duration: 2)
            return
        }
        EditorWindowController.show(capture)
    }

    func uploadLast() {
        guard let capture = ThumbnailManager.shared.newest ?? ImageOutput.lastCapture ?? ImageOutput.load(ImageOutput.lastCaptureURL) else {
            HUD.show("Nothing captured yet", symbol: "photo", duration: 2)
            return
        }
        Outputs.shared.upload(capture)
    }

    func restoreLast() {
        guard let capture = ImageOutput.load(ImageOutput.lastCaptureURL) else {
            HUD.show("Nothing captured yet", symbol: "photo", duration: 2)
            return
        }
        EditorWindowController.show(capture)
    }

    private func deliver(_ frozen: CapturedImage) {
        let capture = frozen.detached()
        if settings.playSound { shutter?.stop(); shutter?.play() }
        if agentCompletion != nil { return finishAgent(capture) }
        if settings.copyToClipboard { ImageOutput.copy(capture) }
        if settings.autoSave { _ = try? ImageOutput.save(capture, settings: settings) }
        ImageOutput.rememberLast(capture)
        switch settings.afterCapture {
        case .editor: EditorWindowController.show(capture)
        case .thumbnail: ThumbnailManager.shared.show(capture)
        }
    }
}
