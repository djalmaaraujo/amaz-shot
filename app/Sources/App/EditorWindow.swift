import AppKit
import Combine
import SwiftUI

@MainActor
final class EditorWindow: NSWindow {
    weak var controller: EditorWindowController?

    @objc func copy(_ sender: Any?) { controller?.copyImage() }
    @objc func saveDocument(_ sender: Any?) { controller?.save() }
    @objc func saveDocumentAs(_ sender: Any?) { controller?.saveAs() }
    @objc func undo(_ sender: Any?) { controller?.model.undo() }
    @objc func redo(_ sender: Any?) { controller?.model.redo() }
    @objc func delete(_ sender: Any?) { controller?.model.deleteSelected() }
    @objc func pinImage(_ sender: Any?) { controller?.pin() }
    @objc func uploadImage(_ sender: Any?) { controller?.upload() }
    @objc func zoomInImage(_ sender: Any?) { controller?.zoom(by: 1.25) }
    @objc func zoomOutImage(_ sender: Any?) { controller?.zoom(by: 0.8) }
    @objc func zoomToFit(_ sender: Any?) { controller?.zoomToFit() }
    @objc func zoomToActualSize(_ sender: Any?) { controller?.setZoom(1) }
}

@MainActor
final class EditorWindowController: NSWindowController, NSWindowDelegate {
    private static var open: [EditorWindowController] = []

    let model: EditorModel
    private let canvas: CanvasView
    private let baseView = FlippedView()
    private let documentView = FlippedView()
    private let scrollView = NSScrollView()
    private var cancellables = Set<AnyCancellable>()
    private static let headerHeight: CGFloat = 52

    static func show(_ capture: CapturedImage) {
        let controller = EditorWindowController(capture: capture)
        open.append(controller)
        controller.present()
    }

    init(capture: CapturedImage) {
        model = EditorModel(capture: capture)
        canvas = CanvasView(model: model)
        let window = EditorWindow(
            contentRect: CGRect(x: 0, y: 0, width: 960, height: 640),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false
        )
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.title = "Amazshot"
        window.appearance = NSAppearance(named: .darkAqua)
        window.isReleasedWhenClosed = false
        window.minSize = CGSize(width: 900, height: 420)
        window.backgroundColor = NSColor(white: 0.13, alpha: 1)
        window.tabbingMode = .disallowed
        let toolbar = NSToolbar(identifier: "EditorToolbar")
        toolbar.showsBaselineSeparator = false
        window.toolbar = toolbar
        window.toolbarStyle = .unified
        super.init(window: window)
        window.controller = self
        window.delegate = self
        buildContent()
        bind()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func buildContent() {
        guard let window, let content = window.contentView else { return }
        let header = NSHostingView(rootView: EditorToolbar(model: model, actions: EditorActions(
            copy: { [weak self] in self?.copyImage() },
            save: { [weak self] in self?.save() },
            pin: { [weak self] in self?.pin() },
            upload: { [weak self] in self?.upload() },
            fit: { [weak self] in self?.zoomToFit() },
            focusCanvas: { [weak self] in self?.focusCanvas() }
        )).ignoresSafeArea())
        header.safeAreaRegions = []
        let checker = CheckerView()
        for v in [checker, scrollView, header] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(v)
        }
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: content.topAnchor),
            header.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            header.heightAnchor.constraint(equalToConstant: Self.headerHeight),
            checker.topAnchor.constraint(equalTo: header.bottomAnchor),
            checker.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            checker.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            checker.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            scrollView.topAnchor.constraint(equalTo: header.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: content.bottomAnchor),
        ])

        let clip = CenteringClipView()
        clip.drawsBackground = false
        scrollView.contentView = clip
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.allowsMagnification = true
        scrollView.minMagnification = 0.05
        scrollView.maxMagnification = 16
        scrollView.automaticallyAdjustsContentInsets = false

        baseView.wantsLayer = true
        baseView.layer?.magnificationFilter = .nearest
        baseView.layer?.minificationFilter = .trilinear
        baseView.layer?.shadowColor = NSColor.black.cgColor
        baseView.layer?.shadowOpacity = 0.45
        baseView.layer?.shadowRadius = 12
        baseView.layer?.shadowOffset = CGSize(width: 0, height: -4)
        documentView.addSubview(baseView)
        documentView.addSubview(canvas)
        scrollView.documentView = documentView
        layoutDocument()

        canvas.onEscapeWithNothingSelected = { [weak self] in self?.window?.performClose(nil) }
    }

    private func bind() {
        model.$image
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.layoutDocument() }
            .store(in: &cancellables)
        NotificationCenter.default.addObserver(forName: NSScrollView.didEndLiveMagnifyNotification, object: scrollView, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.syncZoom() }
        }
        scrollView.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: scrollView.contentView, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.syncZoom() }
        }
    }

    private func layoutDocument() {
        let size = model.pointSize
        let frame = CGRect(origin: .zero, size: size)
        documentView.frame = frame
        baseView.frame = frame
        canvas.frame = frame
        baseView.layer?.contents = model.image
        baseView.layer?.shadowPath = CGPath(rect: frame, transform: nil)
        canvas.needsDisplay = true
    }

    private func syncZoom() {
        if abs(model.zoom - scrollView.magnification) > 0.0001 { model.zoom = scrollView.magnification }
    }

    private func present() {
        guard let window else { return }
        let visible = (NSScreen.withMouse ?? NSScreen.main)?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let image = model.pointSize
        let width = min(max(image.width + 96, window.minSize.width), visible.width * 0.9)
        let height = min(max(image.height + Self.headerHeight + 96, window.minSize.height), visible.height * 0.9)
        window.setFrame(CGRect(x: visible.midX - width / 2, y: visible.midY - height / 2, width: width, height: height), display: false)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.layoutIfNeeded()
        zoomToFit()
        focusCanvas()
    }

    func focusCanvas() {
        if model.editingTextID == nil { window?.makeFirstResponder(canvas) }
    }

    func setZoom(_ value: CGFloat) {
        let clamped = min(max(value, scrollView.minMagnification), scrollView.maxMagnification)
        let center = CGPoint(x: scrollView.contentView.bounds.midX, y: scrollView.contentView.bounds.midY)
        scrollView.setMagnification(clamped, centeredAt: center)
        syncZoom()
    }

    func zoom(by factor: CGFloat) { setZoom(scrollView.magnification * factor) }

    func zoomToFit() {
        let viewport = scrollView.frame.size
        setZoom(Geometry.fitZoom(content: model.pointSize, viewport: viewport, padding: 32))
    }

    func copyImage() {
        canvas.commitText()
        Outputs.shared.copy(model.rendered())
        if SettingsStore.shared.settings.closeEditorOnCopy { window?.performClose(nil) }
    }

    func save() {
        canvas.commitText()
        Outputs.shared.save(model.rendered())
    }

    func saveAs() {
        canvas.commitText()
        Outputs.shared.saveAs(model.rendered(), from: window)
    }

    func pin() {
        canvas.commitText()
        Outputs.shared.pin(model.rendered())
    }

    func upload() {
        canvas.commitText()
        Outputs.shared.upload(model.rendered())
    }

    func windowWillClose(_ notification: Notification) {
        canvas.commitText()
        Self.open.removeAll { $0 === self }
    }
}

struct EditorActions {
    let copy: () -> Void
    let save: () -> Void
    let pin: () -> Void
    let upload: () -> Void
    let fit: () -> Void
    let focusCanvas: () -> Void
}

struct EditorToolbar: View {
    @ObservedObject var model: EditorModel
    let actions: EditorActions
    @State private var showStyle = false

    private static let tools: [(Tool, String)] = [
        (.select, "cursorarrow"), (.arrow, "arrow.up.right"), (.text, "textformat"),
        (.rectangle, "rectangle"), (.oval, "circle"), (.pencil, "scribble.variable"),
        (.highlighter, "highlighter"), (.blur, "checkerboard.rectangle"), (.counter, "1.circle"),
        (.spotlight, "light.max"), (.crop, "crop"), (.picker, "eyedropper"),
    ]

    var body: some View {
        HStack(spacing: 0) {
            Spacer().frame(width: 84)
            group {
                iconButton("doc.on.doc", help: "Copy (⌘C)", run: actions.copy)
                iconButton("square.and.arrow.down", help: "Save (⌘S)", run: actions.save)
                iconButton("pin", help: "Pin to screen (⌘P)", run: actions.pin)
                iconButton("icloud.and.arrow.up", help: "Upload (⌘U)", run: actions.upload)
            }
            divider
            group {
                ForEach(Self.tools, id: \.0) { tool, symbol in
                    toolButton(tool, symbol: symbol)
                }
            }
            divider
            styleButton
            Spacer(minLength: 12)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 0) { colorInfo; infoDivider; sizeInfo; infoDivider; zoomInfo }
                HStack(spacing: 0) { sizeInfo; infoDivider; zoomInfo }
                zoomInfo
            }
            Spacer().frame(width: 14)
        }
        .frame(height: 52)
        .background(
            LinearGradient(colors: [Color(white: 0.17), Color(white: 0.14)], startPoint: .top, endPoint: .bottom)
                .overlay(alignment: .bottom) { Rectangle().fill(Color.black.opacity(0.5)).frame(height: 1) }
        )
    }

    private func group<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 2) { content() }
    }

    private var divider: some View {
        Rectangle().fill(Color.white.opacity(0.12)).frame(width: 1, height: 22).padding(.horizontal, 8)
    }

    private var infoDivider: some View {
        Rectangle().fill(Color.white.opacity(0.12)).frame(width: 1, height: 28).padding(.horizontal, 12)
    }

    private func iconButton(_ symbol: String, help: String, run: @escaping () -> Void) -> some View {
        Button {
            run()
            actions.focusCanvas()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .regular))
                .frame(width: 32, height: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(ToolbarButtonStyle(selected: false))
        .help(help)
    }

    private func toolButton(_ tool: Tool, symbol: String) -> some View {
        Button {
            model.tool = tool
            actions.focusCanvas()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .regular))
                .frame(width: 32, height: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(ToolbarButtonStyle(selected: model.tool == tool))
        .help("\(tool.title) (\(String(tool.shortcut).uppercased()))")
    }

    private var styleButton: some View {
        Button { showStyle.toggle() } label: {
            HStack(spacing: 6) {
                Circle()
                    .fill(model.color.color)
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.7), lineWidth: 1.5))
                    .frame(width: 18, height: 18)
                Text(model.stroke.title)
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundColor(Theme.textDim)
            }
            .padding(.horizontal, 6)
            .frame(height: 30)
            .contentShape(Rectangle())
        }
        .buttonStyle(ToolbarButtonStyle(selected: showStyle))
        .help("Color and size")
        .popover(isPresented: $showStyle, arrowEdge: .bottom) {
            StylePicker(model: model) { showStyle = false; actions.focusCanvas() }
        }
    }

    private var colorInfo: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(model.hoverColor?.color ?? Color.clear)
                .overlay(Circle().strokeBorder(Color.white.opacity(0.25), lineWidth: 1))
                .frame(width: 22, height: 22)
            info(model.hoverColor?.hex ?? "—", "Tab to copy")
                .frame(width: 78, alignment: .leading)
        }
    }

    private var sizeInfo: some View {
        info("\(Int(model.pointSize.width))×\(Int(model.pointSize.height))pt", "Image size")
    }

    private var zoomInfo: some View {
        Button(action: actions.fit) {
            info("\(Int((model.zoom * 100).rounded()))%", "Zoom")
        }
        .buttonStyle(.plain)
        .help("Fit to window (⌘0)")
    }

    private func info(_ value: String, _ caption: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: value)
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundColor(Theme.text)
            Text(verbatim: caption)
                .font(.system(size: 11))
                .foregroundColor(Theme.textDim)
        }
        .fixedSize()
    }
}

private struct ToolbarButtonStyle: ButtonStyle {
    let selected: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundColor(selected ? .white : Theme.text.opacity(0.85))
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(selected ? AnyShapeStyle(Theme.accent.opacity(0.55)) : AnyShapeStyle(Color.white.opacity(configuration.isPressed ? 0.12 : 0)))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(selected ? Theme.cyan.opacity(0.7) : Color.clear, lineWidth: 1)
            )
    }
}

private struct StylePicker: View {
    @ObservedObject var model: EditorModel
    let done: () -> Void

    private var showsFill: Bool {
        model.selected?.kind.supportsFill ?? (model.tool == .rectangle || model.tool == .oval)
    }

    private var currentFill: ShapeFill {
        model.selected.flatMap { $0.kind.supportsFill ? $0.fill : nil } ?? model.fill
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(26), spacing: 8), count: 5), spacing: 8) {
                ForEach(RGBA.palette, id: \.self) { color in
                    Button { model.apply(color: color) } label: {
                        Circle()
                            .fill(color.color)
                            .overlay(Circle().strokeBorder(Color.white.opacity(model.color == color ? 1 : 0.25), lineWidth: model.color == color ? 2.5 : 1))
                            .frame(width: 26, height: 26)
                    }
                    .buttonStyle(.plain)
                }
                ColorPicker("", selection: Binding(
                    get: { model.color.color },
                    set: { if let rgba = RGBA(NSColor($0)) { model.apply(color: rgba) } }
                ), supportsOpacity: false)
                .labelsHidden()
                .frame(width: 26, height: 26)
                .help("Any color")
            }
            HStack(spacing: 8) {
                Text(model.color.hex).font(.system(size: 12, weight: .semibold, design: .monospaced))
                Spacer()
                Button {
                    model.tool = .picker
                    done()
                } label: { Label("Pick", systemImage: "eyedropper") }
                .help("Pick a color from the image (I)")
                Button {
                    ImageOutput.copyText(model.color.hex)
                    HUD.show("Copied \(model.color.hex)", symbol: "eyedropper")
                } label: { Image(systemName: "doc.on.doc") }
                .help("Copy the hex code")
            }
            .controlSize(.small)
            Picker("", selection: Binding(get: { model.stroke }, set: { model.apply(stroke: $0) })) {
                ForEach(StrokeSize.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            if showsFill {
                HStack(spacing: 6) {
                    ForEach(ShapeFill.allCases, id: \.self) { fill in
                        Button { model.apply(fill: fill) } label: {
                            FillSwatch(fill: fill, color: model.color.color)
                                .frame(width: 30, height: 24)
                                .padding(3)
                                .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(currentFill == fill ? 0.16 : 0)))
                        }
                        .buttonStyle(.plain)
                        .help("\(fill.title) (F cycles)")
                    }
                }
            }
        }
        .padding(14)
        .frame(width: 206)
    }
}

private struct FillSwatch: View {
    let fill: ShapeFill
    let color: Color

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 4)
        ZStack {
            switch fill {
            case .outline: Color.clear
            case .tint: shape.fill(color.opacity(0.28))
            case .solid: shape.fill(color)
            case .hatch:
                Canvas { ctx, size in
                    var path = Path()
                    var x = -size.height
                    while x < size.width {
                        path.move(to: CGPoint(x: x, y: size.height))
                        path.addLine(to: CGPoint(x: x + size.height, y: 0))
                        x += 5
                    }
                    ctx.stroke(path, with: .color(color), lineWidth: 1.5)
                }
                .clipShape(shape)
            }
            shape.strokeBorder(color, lineWidth: 2)
        }
    }
}
