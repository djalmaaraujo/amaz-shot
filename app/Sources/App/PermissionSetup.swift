import AppKit
import ScreenCaptureKit
import SwiftUI

@MainActor
final class PermissionSetup: NSObject, ObservableObject, NSWindowDelegate {
    static let shared = PermissionSetup()
    static let forceKey = "forcePermissionSetup"
    static let pendingSuccessKey = "pendingSetupSuccess"
    static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!

    enum Step { case intro, waiting, dragging, dropped, restarting, granted }

    @Published private(set) var step: Step = .intro
    private var stepBeforeDrag: Step = .intro
    private var window: NSWindow?
    private var timer: Timer?
    private var ticks = 0
    private var probing = false
    var onCapture: (() -> Void)?

    static var isGranted: Bool {
        CGPreflightScreenCaptureAccess() && !UserDefaults.standard.bool(forKey: forceKey)
    }

    func showOnLaunch() {
        if !Self.isGranted {
            show()
        } else if UserDefaults.standard.bool(forKey: Self.pendingSuccessKey) {
            UserDefaults.standard.removeObject(forKey: Self.pendingSuccessKey)
            show()
        }
    }

    func show() {
        if Self.isGranted {
            step = .granted
        } else {
            if step == .granted || step == .restarting { step = .intro }
            UserDefaults.standard.set(true, forKey: Self.pendingSuccessKey)
        }
        let window = self.window ?? makeWindow()
        self.window = window
        NSApp.activate(ignoringOtherApps: true)
        if !window.isVisible { window.center() }
        window.makeKeyAndOrderFront(nil)
        startPolling()
    }

    func openSystemSettings() {
        NSWorkspace.shared.open(Self.settingsURL)
        step = .waiting
        window?.level = .floating
        dockNextToSystemSettings(attempt: 0)
    }

    func close() {
        window?.close()
    }

    func takeScreenshot() {
        close()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.onCapture?() }
    }

    func relaunch() {
        Updater.relaunch()
    }

    func dragBegan() {
        guard step != .granted else { return }
        if step != .dragging { stepBeforeDrag = step }
        step = .dragging
    }

    func dragEnded(operation: NSDragOperation, at point: NSPoint) {
        guard step == .dragging else { return }
        let droppedOnItself = window?.frame.contains(point) ?? false
        step = !operation.isEmpty && !droppedOnItself ? .dropped : stepBeforeDrag
    }

    func windowWillClose(_ notification: Notification) {
        guard (notification.object as? NSWindow) === window else { return }
        timer?.invalidate()
        timer = nil
        window?.level = .normal
    }

    private func dockNextToSystemSettings(attempt: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self, let window = self.window, self.step != .granted else { return }
            guard let settings = Self.systemSettingsFrame() else {
                if attempt < 10 { self.dockNextToSystemSettings(attempt: attempt + 1) }
                return
            }
            window.setFrameOrigin(Self.origin(for: window.frame.size, beside: settings))
            window.orderFrontRegardless()
        }
    }

    private static func systemSettingsFrame() -> CGRect? {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]],
              let info = list.first(where: {
                  ($0[kCGWindowOwnerName as String] as? String) == "System Settings" && ($0[kCGWindowLayer as String] as? Int) == 0
              }),
              let bounds = info[kCGWindowBounds as String] as? [String: Any],
              let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary),
              let primary = NSScreen.screens.first else { return nil }
        return CGRect(x: rect.minX, y: primary.frame.maxY - rect.maxY, width: rect.width, height: rect.height)
    }

    private static func origin(for size: CGSize, beside settings: CGRect) -> CGPoint {
        let screen = NSScreen.screens.first { $0.frame.intersects(settings) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? settings
        let gap: CGFloat = 12
        let y = min(max(settings.minY, visible.minY), visible.maxY - size.height)
        if settings.maxX + gap + size.width <= visible.maxX { return CGPoint(x: settings.maxX + gap, y: y) }
        if settings.minX - gap - size.width >= visible.minX { return CGPoint(x: settings.minX - gap - size.width, y: y) }
        let x = min(settings.maxX - size.width * 0.75, visible.maxX - size.width)
        return CGPoint(x: max(x, visible.minX), y: max(settings.minY - size.height * 0.25, visible.minY))
    }

    private func startPolling() {
        timer?.invalidate()
        ticks = 0
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            MainActor.assumeIsolated { PermissionSetup.shared.poll() }
        }
    }

    private func poll() {
        guard step != .granted, step != .restarting, !probing else { return }
        ticks += 1
        let forced = UserDefaults.standard.bool(forKey: Self.forceKey)
        let preflight = CGPreflightScreenCaptureAccess() && !forced
        guard preflight || (step == .dropped && ticks % 3 == 0 && !forced) else { return }
        probing = true
        Task {
            let works = await Self.captureWorks()
            probing = false
            if works {
                granted()
            } else if preflight {
                restart()
            }
        }
    }

    private static func captureWorks() async -> Bool {
        (try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)) != nil
    }

    private func granted() {
        guard step != .granted else { return }
        step = .granted
        UserDefaults.standard.removeObject(forKey: Self.pendingSuccessKey)
        stopPolling()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    private func restart() {
        step = .restarting
        stopPolling()
        window?.makeKeyAndOrderFront(nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { Updater.relaunch() }
    }

    private func stopPolling() {
        timer?.invalidate()
        timer = nil
        window?.level = .normal
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 440, height: 420),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered, defer: false
        )
        window.title = "Set Up Amazshot"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = Theme.nsNavy
        window.delegate = self
        let host = NSHostingView(rootView: PermissionSetupView(setup: self).ignoresSafeArea())
        host.safeAreaRegions = []
        window.contentView = host
        return window
    }
}

private struct PermissionSetupView: View {
    @ObservedObject var setup: PermissionSetup

    var body: some View {
        VStack(spacing: 18) {
            Spacer(minLength: 24)
            if setup.step == .granted || setup.step == .restarting {
                ZStack(alignment: .bottomTrailing) {
                    AppIconImage(size: 104)
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 34))
                        .foregroundStyle(.white, .green)
                        .offset(x: 6, y: 6)
                }
            } else {
                DragHint(iconSize: 104, animating: setup.step != .dragging && setup.step != .dropped)
            }
            VStack(spacing: 8) {
                Text(title).font(.system(size: 22, weight: .heavy)).foregroundColor(Theme.text)
                Text(detail)
                    .font(.system(size: 13))
                    .foregroundColor(Theme.textDim)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 36)
            Spacer(minLength: 0)
            buttons
            Spacer(minLength: 20)
        }
        .frame(width: 440, height: 420)
        .background(Theme.background)
    }

    private var title: String {
        switch setup.step {
        case .intro: return "Allow Screen Recording"
        case .waiting: return "Drag this icon into the list"
        case .dragging: return "Drop it in the Screen Recording list"
        case .dropped: return "Waiting for macOS…"
        case .restarting: return "Permission granted"
        case .granted: return "You're all set"
        }
    }

    private var detail: String {
        switch setup.step {
        case .intro:
            return "Amazshot needs Screen Recording to take screenshots. Open System Settings, then drag the Amazshot icon above into the list."
        case .waiting:
            return "Drag the Amazshot icon above into Screen & System Audio Recording, or turn on Amazshot if it's already there."
        case .dragging:
            return "Let go over the app list in System Settings."
        case .dropped:
            return "Make sure the Amazshot switch is on. This window updates as soon as macOS allows it."
        case .restarting:
            return "Restarting Amazshot so macOS applies it…"
        case .granted:
            if let area = SettingsStore.shared.settings.shortcuts[.area]?.displayString {
                return "Amazshot can take screenshots now. Press \(area) to capture an area, or use the menu bar icon."
            }
            return "Amazshot can take screenshots now. Use the menu bar icon to capture."
        }
    }

    @ViewBuilder private var buttons: some View {
        switch setup.step {
        case .intro:
            PrimaryButton(title: "Open System Settings", action: setup.openSystemSettings)
        case .waiting, .dragging, .dropped:
            VStack(spacing: 12) {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Waiting for permission…").font(.system(size: 12)).foregroundColor(Theme.textDim)
                }
                HStack(spacing: 10) {
                    Button("Open System Settings", action: setup.openSystemSettings)
                    Button("Relaunch Amazshot", action: setup.relaunch)
                }
                .controlSize(.large)
            }
        case .restarting:
            VStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Button("Relaunch Now", action: setup.relaunch).buttonStyle(.plain).foregroundColor(Theme.textDim)
            }
        case .granted:
            VStack(spacing: 10) {
                PrimaryButton(title: "Take a Screenshot", action: setup.takeScreenshot)
                Button("Done", action: setup.close).buttonStyle(.plain).foregroundColor(Theme.textDim)
            }
        }
    }
}

private struct PrimaryButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(Theme.navy)
                .padding(.horizontal, 22)
                .padding(.vertical, 10)
                .background(Capsule().fill(Theme.accent))
        }
        .buttonStyle(.plain)
    }
}

private struct AppIconImage: View {
    let size: CGFloat

    var body: some View {
        Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: size, height: size)
    }
}

private struct DragHint: View {
    let iconSize: CGFloat
    let animating: Bool
    @State private var moving = false

    var body: some View {
        ZStack {
            if animating {
                Image(systemName: "hand.point.up.left.fill")
                    .font(.system(size: 22))
                    .foregroundColor(.white)
                    .shadow(radius: 3)
                    .offset(x: moving ? iconSize * 0.95 : iconSize * 0.2, y: moving ? -iconSize * 0.3 : iconSize * 0.2)
                    .opacity(moving ? 0 : 1)
                    .allowsHitTesting(false)
                    .zIndex(1)
            }
            DraggableAppIcon()
                .frame(width: iconSize, height: iconSize)
                .offset(x: animating && moving ? 6 : 0, y: animating && moving ? -3 : 0)
                .opacity(animating ? 1 : 0.45)
                .help("Drag into System Settings")
        }
        .frame(width: iconSize * 2.2, height: iconSize * 1.3)
        .onAppear {
            withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: false)) { moving = true }
        }
    }
}

private struct DraggableAppIcon: NSViewRepresentable {
    func makeNSView(context: Context) -> AppIconDragView { AppIconDragView() }
    func updateNSView(_ view: AppIconDragView, context: Context) {}
}

final class AppIconDragView: NSView, NSDraggingSource {
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSApp.applicationIconImage.draw(in: bounds)
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .openHand)
    }

    override func mouseDown(with event: NSEvent) {}

    override func mouseDragged(with event: NSEvent) {
        let item = NSDraggingItem(pasteboardWriter: Bundle.main.bundleURL as NSURL)
        item.setDraggingFrame(bounds, contents: NSApp.applicationIconImage)
        beginDraggingSession(with: [item], event: event, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        [.copy, .link, .generic]
    }

    func draggingSession(_ session: NSDraggingSession, willBeginAt screenPoint: NSPoint) {
        MainActor.assumeIsolated { PermissionSetup.shared.dragBegan() }
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        MainActor.assumeIsolated { PermissionSetup.shared.dragEnded(operation: operation, at: screenPoint) }
    }
}
