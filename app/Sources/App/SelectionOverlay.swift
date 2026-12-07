import AppKit

enum SelectionResult {
    case area(FrozenScreen, CGRect)
    case window(WindowInfo)
    case screen(FrozenScreen)
}

enum SelectionMode {
    case area, window
}

final class OverlayWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

@MainActor
final class SelectionSession {
    private(set) var mode: SelectionMode
    private var windows: [OverlayWindow] = []
    private var views: [OverlayView] = []
    private var completion: ((SelectionResult?) -> Void)?
    let settings: AppSettings
    let windowList: [WindowInfo]

    var mouse: CGPoint = NSEvent.mouseLocation
    var hoveredWindow: WindowInfo?

    init(frozen: [FrozenScreen], mode: SelectionMode, settings: AppSettings, completion: @escaping (SelectionResult?) -> Void) {
        self.mode = mode
        self.settings = settings
        self.completion = completion
        self.windowList = ScreenCapture.onScreenWindows()
        for screen in frozen {
            let window = OverlayWindow(contentRect: screen.screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.level = .screenSaver
            window.isOpaque = true
            window.hasShadow = false
            window.backgroundColor = .black
            window.animationBehavior = .none
            window.acceptsMouseMovedEvents = true
            window.isReleasedWhenClosed = false
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            let container = NSView(frame: NSRect(origin: .zero, size: screen.screen.frame.size))
            container.wantsLayer = true
            container.layer?.contents = screen.image
            container.layer?.contentsGravity = .resize
            let view = OverlayView(frozen: screen, session: self)
            view.autoresizingMask = [.width, .height]
            container.addSubview(view)
            window.contentView = container
            window.setFrame(screen.screen.frame, display: false)
            windows.append(window)
            views.append(view)
        }
        updateHover()
    }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        for window in windows { window.orderFrontRegardless() }
        let index = windows.firstIndex { NSMouseInRect(mouse, $0.frame, false) } ?? 0
        if windows.indices.contains(index) {
            windows[index].makeKeyAndOrderFront(nil)
            windows[index].makeFirstResponder(views[index])
        }
        NSCursor.crosshair.set()
        refresh()
    }

    func refresh() {
        views.forEach { $0.needsDisplay = true }
    }

    func mouseMoved(to p: CGPoint) {
        mouse = p
        updateHover()
        if let index = windows.firstIndex(where: { NSMouseInRect(p, $0.frame, false) }), !windows[index].isKeyWindow {
            windows[index].makeKeyAndOrderFront(nil)
            windows[index].makeFirstResponder(views[index])
        }
        refresh()
    }

    func toggleMode() {
        mode = mode == .area ? .window : .area
        updateHover()
        refresh()
    }

    private func updateHover() {
        hoveredWindow = windowList.first { NSMouseInRect(mouse, $0.frame, false) }
    }

    func finish(_ result: SelectionResult?) {
        guard let completion else { return }
        self.completion = nil
        for window in windows {
            window.orderOut(nil)
            window.contentView?.layer?.contents = nil
            window.contentView = nil
            window.close()
        }
        windows.removeAll()
        views.removeAll()
        DispatchQueue.main.async { completion(result) }
    }
}

final class OverlayView: NSView {
    let frozen: FrozenScreen
    unowned let session: SelectionSession
    private var dragStart: CGPoint?
    private var dragCurrent: CGPoint?
    private var isDragging = false
    private var shiftDown = false

    private let accent = NSColor(srgbRed: 0x22 / 255, green: 0xD3 / 255, blue: 0xEE / 255, alpha: 1)

    init(frozen: FrozenScreen, session: SelectionSession) {
        self.frozen = frozen
        self.session = session
        super.init(frame: NSRect(origin: .zero, size: frozen.screen.frame.size))
    }

    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .activeAlways, .inVisibleRect, .cursorUpdate], owner: self))
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
    }

    override func cursorUpdate(with event: NSEvent) {
        NSCursor.crosshair.set()
    }

    private var screenOrigin: CGPoint { frozen.screen.frame.origin }

    private func local(_ global: CGPoint) -> CGPoint {
        CGPoint(x: global.x - screenOrigin.x, y: global.y - screenOrigin.y)
    }

    private var mouseInside: Bool { NSMouseInRect(session.mouse, frozen.screen.frame, false) }

    private var selection: CGRect? {
        guard isDragging, let a = dragStart, let b = dragCurrent else { return nil }
        return Geometry.rect(from: a, to: b, square: shiftDown).intersection(bounds)
    }

    override func mouseMoved(with event: NSEvent) {
        NSCursor.crosshair.set()
        session.mouseMoved(to: NSEvent.mouseLocation)
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        dragStart = p
        dragCurrent = p
        isDragging = false
        shiftDown = event.modifierFlags.contains(.shift)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = dragStart, session.mode == .area else { return }
        let p = convert(event.locationInWindow, from: nil)
        dragCurrent = CGPoint(x: min(max(p.x, 0), bounds.width), y: min(max(p.y, 0), bounds.height))
        shiftDown = event.modifierFlags.contains(.shift)
        if !isDragging, hypot(p.x - start.x, p.y - start.y) > 3 { isDragging = true }
        session.mouseMoved(to: NSEvent.mouseLocation)
    }

    override func mouseUp(with event: NSEvent) {
        defer { dragStart = nil; dragCurrent = nil; isDragging = false }
        if session.mode == .area, let rect = selection, rect.width >= 2, rect.height >= 2 {
            session.finish(.area(frozen, rect))
            return
        }
        if let window = session.hoveredWindow {
            session.finish(.window(window))
        } else if session.mode == .area {
            session.finish(.screen(frozen))
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        session.finish(nil)
    }

    override func flagsChanged(with event: NSEvent) {
        shiftDown = event.modifierFlags.contains(.shift)
        needsDisplay = true
    }

    override func keyDown(with event: NSEvent) {
        switch Int(event.keyCode) {
        case 53: session.finish(nil)
        case 49: if !isDragging { session.toggleMode() }
        case 36, 76: session.finish(.screen(frozen))
        case 123, 124, 125, 126: nudgeCursor(event)
        default: super.keyDown(with: event)
        }
    }

    private func nudgeCursor(_ event: NSEvent) {
        let step: CGFloat = event.modifierFlags.contains(.shift) ? 10 : 1
        var p = NSEvent.mouseLocation
        switch Int(event.keyCode) {
        case 123: p.x -= step
        case 124: p.x += step
        case 125: p.y -= step
        default: p.y += step
        }
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        CGWarpMouseCursorPosition(CGPoint(x: p.x, y: primaryHeight - p.y))
        if isDragging || dragStart != nil { dragCurrent = local(p) }
        session.mouseMoved(to: p)
    }

    private let dimLayer = CAShapeLayer()
    private let outlineLayer = CAShapeLayer()
    private let crossShadowLayer = CAShapeLayer()
    private let crossLayer = CAShapeLayer()
    private var decorLayers: [CALayer] = []

    /// Drawing in `draw(_:)` gives this full-screen view a 5K backing store that Core Animation keeps
    /// after the window closes (~113 MB). Shape layers and small images have no full-screen bitmap.
    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        installLayers()
        dimLayer.path = nil
        outlineLayer.path = nil
        crossShadowLayer.path = nil
        crossLayer.path = nil
        decorLayers.forEach { $0.removeFromSuperlayer() }
        decorLayers.removeAll()
        let mouse = local(session.mouse)

        if let rect = selection {
            dim(except: rect, radius: 0)
            outline(CGPath(rect: rect.insetBy(dx: -0.5, dy: -0.5), transform: nil), color: NSColor.white.withAlphaComponent(0.9), width: 1)
            addSizeLabel(for: rect)
            if session.settings.showMagnifier, let current = dragCurrent { addLoupe(at: current) }
            return
        }

        if session.mode == .window {
            if let w = session.hoveredWindow {
                let r = CGRect(x: w.frame.minX - screenOrigin.x, y: w.frame.minY - screenOrigin.y, width: w.frame.width, height: w.frame.height)
                dim(except: r, radius: 10)
                outline(CGPath(roundedRect: r.insetBy(dx: 1.5, dy: 1.5), cornerWidth: 10, cornerHeight: 10, transform: nil), color: accent, width: 3)
                if mouseInside { addPill("\(w.owner)  ·  \(Int(w.frame.width)) × \(Int(w.frame.height))", center: CGPoint(x: r.midX, y: r.midY)) }
            } else {
                dim(except: .null, radius: 0)
            }
            if mouseInside { addHint("Click a window to capture  ·  Space: area mode  ·  Esc: cancel") }
            return
        }

        guard mouseInside else { return }
        if session.settings.showCrosshair { crosshair(at: mouse) }
        if session.settings.showMagnifier { addLoupe(at: mouse) }
        addHint("Drag to capture  ·  Click: window under cursor  ·  Space: window mode  ·  ↩: full screen  ·  Esc: cancel")
    }

    private func installLayers() {
        guard let layer, dimLayer.superlayer == nil else { return }
        dimLayer.fillRule = .evenOdd
        dimLayer.fillColor = NSColor(white: 0, alpha: 0.45).cgColor
        outlineLayer.fillColor = nil
        crossShadowLayer.strokeColor = NSColor(white: 0, alpha: 0.45).cgColor
        crossShadowLayer.lineWidth = 1
        crossLayer.strokeColor = NSColor(white: 1, alpha: 0.75).cgColor
        crossLayer.lineWidth = 1
        for shape in [dimLayer, outlineLayer, crossShadowLayer, crossLayer] {
            shape.frame = bounds
            layer.addSublayer(shape)
        }
    }

    override func layout() {
        super.layout()
        for shape in [dimLayer, outlineLayer, crossShadowLayer, crossLayer] { shape.frame = bounds }
    }

    private func dim(except hole: CGRect, radius: CGFloat) {
        let path = CGMutablePath()
        path.addRect(bounds)
        if !hole.isNull, hole.width > 0, hole.height > 0 {
            path.addRoundedRect(in: hole, cornerWidth: min(radius, hole.width / 2), cornerHeight: min(radius, hole.height / 2))
        }
        dimLayer.path = path
    }

    private func outline(_ path: CGPath, color: NSColor, width: CGFloat) {
        outlineLayer.strokeColor = color.cgColor
        outlineLayer.lineWidth = width
        outlineLayer.path = path
    }

    private func crosshair(at p: CGPoint) {
        let x = p.x.rounded(.down) + 0.5, y = p.y.rounded(.down) + 0.5
        func lines(_ x: CGFloat, _ y: CGFloat) -> CGPath {
            let path = CGMutablePath()
            path.addLines(between: [CGPoint(x: 0, y: y), CGPoint(x: bounds.width, y: y)])
            path.addLines(between: [CGPoint(x: x, y: 0), CGPoint(x: x, y: bounds.height)])
            return path
        }
        crossShadowLayer.path = lines(x + 1, y - 1)
        crossLayer.path = lines(x, y)
    }

    private func addDecor(covering rect: CGRect, margin: CGFloat, _ draw: (CGContext) -> Void) {
        let frame = rect.insetBy(dx: -margin, dy: -margin).integral
        let scale = window?.backingScaleFactor ?? frozen.scale
        guard frame.width > 0, frame.height > 0,
              let ctx = CGContext(
                  data: nil, width: Int(frame.width * scale), height: Int(frame.height * scale), bitsPerComponent: 8, bytesPerRow: 0,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
              ) else { return }
        ctx.scaleBy(x: scale, y: scale)
        ctx.translateBy(x: -frame.minX, y: -frame.minY)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        draw(ctx)
        NSGraphicsContext.restoreGraphicsState()
        let decor = CALayer()
        decor.frame = frame
        decor.contentsScale = scale
        decor.contents = ctx.makeImage()
        layer?.addSublayer(decor)
        decorLayers.append(decor)
    }

    private func addPill(_ text: String, center: CGPoint, size: CGFloat = 12, alpha: CGFloat = 1) {
        addDecor(covering: pillRect(text, center: center, size: size), margin: 12) { drawPill(text, center: center, ctx: $0, size: size, alpha: alpha) }
    }

    private func addLoupe(at p: CGPoint) {
        addDecor(covering: loupeCard(at: p), margin: 24) { drawLoupe(at: p, ctx: $0) }
    }

    private func pixel(at p: CGPoint) -> (x: Int, y: Int) {
        let s = frozen.scale
        return (Int((p.x * s).rounded(.down)), Int(((bounds.height - p.y) * s).rounded(.down)))
    }

    private static let loupeCells = 15, loupeCell: CGFloat = 8, loupeInfoHeight: CGFloat = 40

    private func loupeCard(at p: CGPoint) -> CGRect {
        let side = CGFloat(Self.loupeCells) * Self.loupeCell
        var origin = CGPoint(x: p.x + 24, y: p.y - 24 - side - Self.loupeInfoHeight)
        if origin.x + side > bounds.width - 8 { origin.x = p.x - 24 - side }
        if origin.y < 8 { origin.y = p.y + 24 }
        return CGRect(x: origin.x, y: origin.y, width: side, height: side + Self.loupeInfoHeight)
    }

    private func drawLoupe(at p: CGPoint, ctx: CGContext) {
        let cells = Self.loupeCells, cell = Self.loupeCell
        let side = CGFloat(cells) * cell
        let center = pixel(at: p)
        let half = cells / 2
        let card = loupeCard(at: p)
        let box = CGRect(x: card.minX, y: card.minY + Self.loupeInfoHeight, width: side, height: side)

        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -4), blur: 14, color: NSColor(white: 0, alpha: 0.5).cgColor)
        ctx.addPath(CGPath(roundedRect: card, cornerWidth: 12, cornerHeight: 12, transform: nil))
        ctx.setFillColor(NSColor(srgbRed: 0x0F / 255, green: 0x17 / 255, blue: 0x2A / 255, alpha: 0.96).cgColor)
        ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(CGPath(roundedRect: box, cornerWidth: 12, cornerHeight: 12, transform: nil))
        ctx.clip()
        ctx.setFillColor(NSColor.black.cgColor)
        ctx.fill(box)
        let sample = CGRect(x: center.x - half, y: center.y - half, width: cells, height: cells)
        let imageBounds = CGRect(x: 0, y: 0, width: frozen.image.width, height: frozen.image.height)
        let clipped = sample.intersection(imageBounds)
        if !clipped.isNull, let crop = frozen.image.cropping(to: clipped) {
            ctx.interpolationQuality = .none
            let dx = (clipped.minX - sample.minX) * cell
            let dy = (sample.maxY - clipped.maxY) * cell
            ctx.draw(crop, in: CGRect(x: box.minX + dx, y: box.minY + dy, width: clipped.width * cell, height: clipped.height * cell))
        }
        ctx.setStrokeColor(NSColor(white: 1, alpha: 0.08).cgColor)
        ctx.setLineWidth(0.5)
        for i in 1..<cells {
            let o = CGFloat(i) * cell
            ctx.strokeLineSegments(between: [CGPoint(x: box.minX + o, y: box.minY), CGPoint(x: box.minX + o, y: box.maxY), CGPoint(x: box.minX, y: box.minY + o), CGPoint(x: box.maxX, y: box.minY + o)])
        }
        let mid = CGRect(x: box.minX + CGFloat(half) * cell, y: box.minY + CGFloat(half) * cell, width: cell, height: cell)
        ctx.setStrokeColor(NSColor.black.cgColor)
        ctx.setLineWidth(2)
        ctx.stroke(mid.insetBy(dx: -1, dy: -1))
        ctx.setStrokeColor(NSColor.white.cgColor)
        ctx.setLineWidth(1)
        ctx.stroke(mid)
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(CGPath(roundedRect: card.insetBy(dx: 0.5, dy: 0.5), cornerWidth: 12, cornerHeight: 12, transform: nil))
        ctx.setStrokeColor(accent.withAlphaComponent(0.55).cgColor)
        ctx.setLineWidth(1)
        ctx.strokePath()
        ctx.restoreGState()

        let color = ImageOutput.pixelColor(frozen.image, x: center.x, y: center.y)
        let swatch = CGRect(x: card.minX + 10, y: card.minY + 22, width: 12, height: 12)
        if let color {
            ctx.setFillColor(color.cgColor)
            ctx.addPath(CGPath(roundedRect: swatch, cornerWidth: 4, cornerHeight: 4, transform: nil))
            ctx.fillPath()
        }
        let pointX = Int(p.x), pointY = Int(bounds.height - p.y)
        drawText(color?.hex ?? "—", at: CGPoint(x: swatch.maxX + 6, y: card.minY + 20), size: 11, weight: .semibold, ctx: ctx)
        drawText("\(pointX), \(pointY)", at: CGPoint(x: card.minX + 10, y: card.minY + 4), size: 10, weight: .regular, alpha: 0.6, ctx: ctx)
    }

    private func addSizeLabel(for rect: CGRect) {
        let label = "\(Int(rect.width.rounded())) × \(Int(rect.height.rounded()))"
        var center = CGPoint(x: rect.midX, y: rect.minY - 18)
        if center.y < 16 { center.y = rect.minY + 18 }
        addPill(label, center: center)
    }

    private func addHint(_ text: String) {
        let mouse = local(session.mouse)
        let y: CGFloat = mouse.y < 120 ? bounds.height - 60 : 48
        addPill(text, center: CGPoint(x: bounds.midX, y: y), size: 12, alpha: 0.85)
    }

    private func pillRect(_ text: String, center: CGPoint, size: CGFloat) -> CGRect {
        let textSize = attributedText(text, size: size, weight: .semibold).size()
        return CGRect(x: center.x - textSize.width / 2 - 12, y: center.y - textSize.height / 2 - 6, width: textSize.width + 24, height: textSize.height + 12)
    }

    private func drawPill(_ text: String, center: CGPoint, ctx: CGContext, size: CGFloat = 12, alpha: CGFloat = 1) {
        let attributed = attributedText(text, size: size, weight: .semibold)
        let pill = pillRect(text, center: center, size: size)
        ctx.saveGState()
        ctx.setAlpha(alpha)
        ctx.setShadow(offset: CGSize(width: 0, height: -2), blur: 8, color: NSColor(white: 0, alpha: 0.4).cgColor)
        ctx.addPath(CGPath(roundedRect: pill, cornerWidth: pill.height / 2, cornerHeight: pill.height / 2, transform: nil))
        ctx.setFillColor(NSColor(srgbRed: 0x0F / 255, green: 0x17 / 255, blue: 0x2A / 255, alpha: 0.92).cgColor)
        ctx.fillPath()
        ctx.restoreGState()
        NSGraphicsContext.saveGraphicsState()
        attributed.draw(at: CGPoint(x: pill.minX + 12, y: pill.minY + 6))
        NSGraphicsContext.restoreGraphicsState()
    }

    private func attributedText(_ text: String, size: CGFloat, weight: NSFont.Weight, alpha: CGFloat = 1) -> NSAttributedString {
        NSAttributedString(string: text, attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: size, weight: weight),
            .foregroundColor: NSColor(srgbRed: 0xE2 / 255, green: 0xE8 / 255, blue: 0xF0 / 255, alpha: alpha),
        ])
    }

    private func drawText(_ text: String, at p: CGPoint, size: CGFloat, weight: NSFont.Weight, alpha: CGFloat = 1, ctx: CGContext) {
        attributedText(text, size: size, weight: weight, alpha: alpha).draw(at: p)
    }
}
