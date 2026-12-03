import AppKit
import SwiftUI

@MainActor
final class ThumbnailManager {
    static let shared = ThumbnailManager()
    private var panels: [ThumbnailPanel] = []

    var newest: CapturedImage? { panels.last?.capture }

    func show(_ capture: CapturedImage) {
        let panel = ThumbnailPanel(capture: capture, seconds: SettingsStore.shared.settings.thumbnailSeconds) { [weak self] panel in
            self?.panels.removeAll { $0 === panel }
            self?.layout(animated: true)
        }
        panels.append(panel)
        layout(animated: false)
        panel.present()
        layout(animated: true)
    }

    private func layout(animated: Bool) {
        guard let screen = NSScreen.withMouse else { return }
        let visible = screen.visibleFrame
        var y = visible.minY + 18
        for panel in panels.reversed() {
            let frame = CGRect(x: visible.maxX - panel.frame.width - 18, y: y, width: panel.frame.width, height: panel.frame.height)
            if animated && panel.isVisible { panel.animator().setFrame(frame, display: true) } else { panel.setFrame(frame, display: true) }
            y += panel.frame.height + 10
        }
    }
}

@MainActor
final class ThumbnailModel: ObservableObject {
    @Published var hovering = false
    @Published var progress: Double = 1
}

@MainActor
final class ThumbnailPanel: NSPanel {
    let capture: CapturedImage
    private let seconds: Double
    private let onClose: (ThumbnailPanel) -> Void
    private let model = ThumbnailModel()
    private var timer: Timer?
    private var remaining: Double
    private var closed = false

    init(capture: CapturedImage, seconds: Double, onClose: @escaping (ThumbnailPanel) -> Void) {
        self.capture = capture
        self.seconds = seconds
        self.remaining = seconds
        self.onClose = onClose
        let size = Self.size(for: capture.pointSize)
        super.init(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .floating
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovableByWindowBackground = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isReleasedWhenClosed = false
        let view = ThumbnailView(
            image: ImageOutput.nsImage(capture),
            model: model,
            dragURL: { [weak self] in self.flatMap { ImageOutput.temporaryFile($0.capture, name: ImageOutput.filename(SettingsStore.shared.settings)) } },
            action: { [weak self] action in self?.perform(action) }
        )
        let host = NSHostingView(rootView: view)
        host.frame = CGRect(origin: .zero, size: size)
        host.autoresizingMask = [.width, .height]
        let tracker = HoverTrackingView(frame: host.frame) { [weak model] inside in model?.hovering = inside }
        tracker.addSubview(host)
        contentView = tracker
    }

    static func size(for image: CGSize) -> CGSize {
        let width: CGFloat = 260
        let ratio = image.height / max(image.width, 1)
        return CGSize(width: width + 16, height: min(max(width * ratio, 70), 260) + 16)
    }

    func present() {
        TransientWindows.numbers.insert(windowNumber)
        alphaValue = 0
        orderFrontRegardless()
        TransientWindows.numbers.insert(windowNumber)
        NSAnimationContext.runAnimationGroup { $0.duration = 0.2; animator().alphaValue = 1 }
        startTimer()
    }

    private func startTimer() {
        timer?.invalidate()
        let tick = 0.05
        timer = Timer.scheduledTimer(withTimeInterval: tick, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.model.hovering { return }
                self.remaining -= tick
                self.model.progress = max(0, self.remaining / max(self.seconds, 0.1))
                if self.remaining <= 0 { self.dismiss() }
            }
        }
    }

    enum Action { case edit, copy, save, upload, pin, close }

    private func perform(_ action: Action) {
        let outputs = Outputs.shared
        switch action {
        case .edit: outputs.edit(capture); dismiss()
        case .copy: outputs.copy(capture); dismiss()
        case .save: outputs.save(capture); dismiss()
        case .upload: outputs.upload(capture); dismiss()
        case .pin: outputs.pin(capture); dismiss()
        case .close: dismiss()
        }
    }

    func dismiss() {
        guard !closed else { return }
        closed = true
        timer?.invalidate()
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.2; animator().alphaValue = 0 }, completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.orderOut(nil)
                TransientWindows.numbers.remove(self.windowNumber)
                self.onClose(self)
            }
        })
    }
}

final class HoverTrackingView: NSView {
    private let onChange: (Bool) -> Void

    init(frame: NSRect, onChange: @escaping (Bool) -> Void) {
        self.onChange = onChange
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { onChange(true) }
    override func mouseExited(with event: NSEvent) { onChange(false) }
}

private struct ThumbnailView: View {
    let image: NSImage
    @ObservedObject var model: ThumbnailModel
    let dragURL: () -> URL?
    let action: (ThumbnailPanel.Action) -> Void

    var body: some View {
        ZStack {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                .onTapGesture { action(.edit) }
                .onDrag {
                    guard let url = dragURL() else { return NSItemProvider() }
                    return NSItemProvider(contentsOf: url) ?? NSItemProvider()
                }

            if model.hovering {
                Color.black.opacity(0.35).allowsHitTesting(false)
                VStack {
                    HStack {
                        circleButton("xmark", help: "Close") { action(.close) }
                        Spacer()
                        circleButton("pin", help: "Pin to screen") { action(.pin) }
                    }
                    Spacer()
                    HStack(spacing: 8) {
                        pillButton("doc.on.doc", "Copy") { action(.copy) }
                        pillButton("square.and.arrow.down", "Save") { action(.save) }
                        pillButton("icloud.and.arrow.up", "Upload") { action(.upload) }
                    }
                }
                .padding(8)
            }

            VStack {
                Spacer()
                GeometryReader { geo in
                    Capsule()
                        .fill(Theme.accent)
                        .frame(width: geo.size.width * model.progress, height: 3)
                }
                .frame(height: 3)
                .opacity(model.hovering ? 0 : 0.9)
            }
            .allowsHitTesting(false)
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.accent.opacity(0.7), lineWidth: 1))
        .shadow(color: .black.opacity(0.4), radius: 8, y: 3)
        .padding(8)
        .animation(.easeOut(duration: 0.15), value: model.hovering)
    }

    private func circleButton(_ symbol: String, help: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(Theme.text)
                .frame(width: 24, height: 24)
                .background(Circle().fill(Theme.navy.opacity(0.85)))
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private func pillButton(_ symbol: String, _ title: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 10, weight: .bold))
                Text(title).font(.system(size: 11, weight: .semibold))
            }
            .foregroundColor(Theme.text)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(Capsule().fill(Theme.navy.opacity(0.88)))
        }
        .buttonStyle(.plain)
    }
}
