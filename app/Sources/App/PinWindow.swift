import AppKit

@MainActor
final class PinWindow: NSPanel {
    private static var open: [PinWindow] = []
    let capture: CapturedImage

    static func show(_ capture: CapturedImage) {
        let window = PinWindow(capture: capture)
        open.append(window)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    init(capture: CapturedImage) {
        self.capture = capture
        let screen = NSScreen.withMouse?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        var size = capture.pointSize
        let limit = min(screen.width, screen.height) * 0.6
        if max(size.width, size.height) > limit {
            let f = limit / max(size.width, size.height)
            size = CGSize(width: size.width * f, height: size.height * f)
        }
        let origin = CGPoint(x: screen.midX - size.width / 2, y: screen.midY - size.height / 2)
        super.init(contentRect: CGRect(origin: origin, size: size), styleMask: [.borderless, .resizable], backing: .buffered, defer: false)
        level = .floating
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isMovableByWindowBackground = true
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        contentAspectRatio = size
        contentView = PinView(capture: capture, window: self)
    }

    override var canBecomeKey: Bool { true }

    override func cancelOperation(_ sender: Any?) { closePin() }

    override func performClose(_ sender: Any?) { closePin() }

    @objc func copy(_ sender: Any?) {
        Outputs.shared.copy(capture)
    }

    @objc func uploadImage(_ sender: Any?) {
        Outputs.shared.upload(capture)
    }

    func closePin() {
        orderOut(nil)
        Self.open.removeAll { $0 === self }
    }

    func resize(by factor: CGFloat) {
        var f = frame
        let newWidth = min(max(f.width * factor, 60), 4000)
        let newHeight = newWidth * (capture.pointSize.height / max(capture.pointSize.width, 1))
        f.origin.x += (f.width - newWidth) / 2
        f.origin.y += (f.height - newHeight) / 2
        f.size = CGSize(width: newWidth, height: newHeight)
        setFrame(f, display: true)
    }
}

private final class PinView: NSView {
    let capture: CapturedImage
    weak var pinWindow: PinWindow?
    private var hovering = false

    init(capture: CapturedImage, window: PinWindow) {
        self.capture = capture
        self.pinWindow = window
        super.init(frame: .zero)
        wantsLayer = true
        layer?.contents = capture.image
        layer?.contentsGravity = .resize
        layer?.cornerRadius = 6
        layer?.masksToBounds = true
        layer?.borderWidth = 1
        layer?.borderColor = Theme.nsCyan.withAlphaComponent(0.5).cgColor
        autoresizingMask = [.width, .height]
    }

    required init?(coder: NSCoder) { fatalError() }

    override var mouseDownCanMoveWindow: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKey()
        if event.clickCount == 2 {
            Outputs.shared.edit(capture)
            pinWindow?.closePin()
            return
        }
        window?.performDrag(with: event)
    }

    override func magnify(with event: NSEvent) {
        pinWindow?.resize(by: 1 + event.magnification)
    }

    override func scrollWheel(with event: NSEvent) {
        let delta = event.scrollingDeltaY
        guard delta != 0, let window else { return }
        window.alphaValue = min(1, max(0.2, window.alphaValue + (delta > 0 ? 0.05 : -0.05)))
    }

    override func keyDown(with event: NSEvent) {
        switch event.charactersIgnoringModifiers {
        case "=", "+": pinWindow?.resize(by: 1.1)
        case "-": pinWindow?.resize(by: 1 / 1.1)
        default:
            if event.keyCode == 53 { pinWindow?.closePin() } else { super.keyDown(with: event) }
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        menu.addItem(withTitle: "Copy", action: #selector(copyImage), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Open in Editor", action: #selector(edit), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Reset Opacity", action: #selector(resetOpacity), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Close", action: #selector(closePin), keyEquivalent: "").target = self
        return menu
    }

    @objc private func copyImage() { Outputs.shared.copy(capture) }
    @objc private func edit() { Outputs.shared.edit(capture); pinWindow?.closePin() }
    @objc private func resetOpacity() { window?.alphaValue = 1 }
    @objc private func closePin() { pinWindow?.closePin() }
}
