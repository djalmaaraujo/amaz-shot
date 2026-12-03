import AppKit
import Combine

final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

final class CenteringClipView: NSClipView {
    override func constrainBoundsRect(_ proposedBounds: NSRect) -> NSRect {
        var rect = super.constrainBoundsRect(proposedBounds)
        guard let doc = documentView else { return rect }
        if rect.width > doc.frame.width { rect.origin.x = (doc.frame.width - rect.width) / 2 }
        if rect.height > doc.frame.height { rect.origin.y = (doc.frame.height - rect.height) / 2 }
        return rect
    }
}

final class CheckerView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        NSColor(white: 0.16, alpha: 1).setFill()
        dirtyRect.fill()
        NSColor(white: 0.20, alpha: 1).setFill()
        let size: CGFloat = 10
        let startX = Int(dirtyRect.minX / size), endX = Int(dirtyRect.maxX / size) + 1
        let startY = Int(dirtyRect.minY / size), endY = Int(dirtyRect.maxY / size) + 1
        for x in startX...endX {
            for y in startY...endY where (x + y) % 2 == 0 {
                NSRect(x: CGFloat(x) * size, y: CGFloat(y) * size, width: size, height: size).fill()
            }
        }
    }
}

@MainActor
final class CanvasView: NSView, NSTextViewDelegate {
    let model: EditorModel
    var onEscapeWithNothingSelected: (() -> Void)?

    private enum Drag {
        case none
        case creating(UUID)
        case moving(UUID, last: CGPoint)
        case handle(UUID, Int)
        case cropping(CGPoint)
        case cropMoving(CGRect, start: CGPoint)
    }

    private var drag: Drag = .none
    private var annotationsBeforeDrag: [Annotation]?
    private var textBeforeEditing: String?
    private var textView: NSTextView?
    private var cancellables = Set<AnyCancellable>()

    init(model: EditorModel) {
        self.model = model
        super.init(frame: CGRect(origin: .zero, size: model.pointSize))
        model.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] in self?.needsDisplay = true }
            .store(in: &cancellables)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect, .cursorUpdate], owner: self))
    }

    override func cursorUpdate(with event: NSEvent) {
        cursor(for: convert(event.locationInWindow, from: nil)).set()
    }

    private func cursor(for p: CGPoint) -> NSCursor {
        switch model.tool {
        case .select:
            if handleIndex(at: p) != nil { return .crosshair }
            return AnnotationList.topmost(at: p, in: model.annotations) != nil ? .openHand : .arrow
        case .text: return .iBeam
        case .picker: return Self.eyedropperCursor
        default: return .crosshair
        }
    }

    private static let eyedropperCursor: NSCursor = {
        let config = NSImage.SymbolConfiguration(pointSize: 16, weight: .semibold)
        guard let image = NSImage(systemSymbolName: "eyedropper", accessibilityDescription: nil)?.withSymbolConfiguration(config) else { return .crosshair }
        return NSCursor(image: image, hotSpot: CGPoint(x: 1, y: image.size.height - 1))
    }()

    private var handleRadius: CGFloat { 5 / max(model.zoom, 0.05) }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        Renderer.drawAnnotations(
            model.annotations,
            canvas: bounds,
            pixelated: model.needsPixelated ? model.pixelated : nil,
            hiddenID: model.editingTextID,
            ctx: ctx
        )
        if let selected = model.selected, model.editingTextID != selected.id { drawSelection(selected, ctx: ctx) }
        if let crop = model.pendingCrop { drawCrop(crop, ctx: ctx) }
    }

    private func drawSelection(_ a: Annotation, ctx: CGContext) {
        let unit = 1 / max(model.zoom, 0.05)
        ctx.saveGState()
        ctx.setStrokeColor(Theme.nsCyan.cgColor)
        ctx.setLineWidth(unit)
        ctx.setLineDash(phase: 0, lengths: [4 * unit, 3 * unit])
        if a.handles.isEmpty {
            ctx.stroke(a.bounds.insetBy(dx: -3 * unit, dy: -3 * unit))
        }
        ctx.setLineDash(phase: 0, lengths: [])
        for h in a.handles {
            let r = CGRect(x: h.x - handleRadius, y: h.y - handleRadius, width: handleRadius * 2, height: handleRadius * 2)
            ctx.setFillColor(NSColor.white.cgColor)
            ctx.fillEllipse(in: r)
            ctx.setStrokeColor(Theme.nsCyan.cgColor)
            ctx.setLineWidth(1.5 * unit)
            ctx.strokeEllipse(in: r)
        }
        ctx.restoreGState()
    }

    private func drawCrop(_ crop: CGRect, ctx: CGContext) {
        let unit = 1 / max(model.zoom, 0.05)
        ctx.saveGState()
        let path = CGMutablePath()
        path.addRect(bounds)
        path.addRect(crop)
        ctx.addPath(path)
        ctx.setFillColor(NSColor(white: 0, alpha: 0.55).cgColor)
        ctx.fillPath(using: .evenOdd)
        ctx.setStrokeColor(NSColor.white.cgColor)
        ctx.setLineWidth(unit)
        ctx.stroke(crop)
        ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.35).cgColor)
        for i in 1...2 {
            let fx = crop.minX + crop.width * CGFloat(i) / 3
            let fy = crop.minY + crop.height * CGFloat(i) / 3
            ctx.strokeLineSegments(between: [CGPoint(x: fx, y: crop.minY), CGPoint(x: fx, y: crop.maxY), CGPoint(x: crop.minX, y: fy), CGPoint(x: crop.maxX, y: fy)])
        }
        ctx.restoreGState()

        let label = "\(Int(crop.width)) × \(Int(crop.height))  ·  ↩ crop  ·  esc cancel" as NSString
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 11 * unit, weight: .semibold),
            .foregroundColor: NSColor.white,
        ]
        let size = label.size(withAttributes: attributes)
        var origin = CGPoint(x: crop.minX, y: crop.maxY + 6 * unit)
        if origin.y + size.height > bounds.maxY { origin.y = crop.maxY - size.height - 10 * unit }
        let pill = CGRect(x: origin.x, y: origin.y, width: size.width + 14 * unit, height: size.height + 6 * unit)
        ctx.setFillColor(Theme.nsNavy.withAlphaComponent(0.92).cgColor)
        ctx.addPath(CGPath(roundedRect: pill, cornerWidth: 5 * unit, cornerHeight: 5 * unit, transform: nil))
        ctx.fillPath()
        label.draw(at: CGPoint(x: pill.minX + 7 * unit, y: pill.minY + 3 * unit), withAttributes: attributes)
    }

    // MARK: Mouse

    private func point(_ event: NSEvent) -> CGPoint {
        convert(event.locationInWindow, from: nil)
    }

    private func handleIndex(at p: CGPoint) -> Int? {
        guard let selected = model.selected else { return nil }
        return selected.handles.firstIndex { hypot($0.x - p.x, $0.y - p.y) <= handleRadius * 1.6 }
    }

    override func mouseMoved(with event: NSEvent) {
        let p = point(event)
        model.hoverColor = bounds.contains(p) ? model.colorAt(p) : nil
        cursor(for: p).set()
    }

    override func mouseExited(with event: NSEvent) {
        model.hoverColor = nil
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        if model.editingTextID != nil {
            commitText()
            return
        }
        let p = point(event)

        if model.tool == .picker {
            if let picked = model.pickColor(at: p) {
                ImageOutput.copyText(picked.hex)
                HUD.show("Picked \(picked.hex) · copied", symbol: "eyedropper")
            }
            window?.invalidateCursorRects(for: self)
            return
        }

        if model.tool == .crop {
            if let crop = model.pendingCrop, crop.contains(p) {
                drag = .cropMoving(crop, start: p)
            } else {
                drag = .cropping(p)
                model.pendingCrop = CGRect(origin: p, size: .zero)
            }
            return
        }

        if let selectedID = model.selectedID, let index = handleIndex(at: p) {
            model.recordUndo()
            annotationsBeforeDrag = model.annotations
            drag = .handle(selectedID, index)
            return
        }

        let hit = AnnotationList.topmost(at: p, in: model.annotations)

        if event.clickCount == 2, let hit, hit.kind == .text {
            model.selectedID = hit.id
            beginEditing(hit.id)
            return
        }

        if let hit, model.tool == .select || hit.id == model.selectedID {
            model.recordUndo()
            annotationsBeforeDrag = model.annotations
            if event.modifierFlags.contains(.option) {
                var copy = hit
                copy.id = UUID()
                model.add(copy)
                drag = .moving(copy.id, last: p)
            } else {
                model.selectedID = hit.id
                drag = .moving(hit.id, last: p)
            }
            NSCursor.closedHand.set()
            return
        }

        guard let kind = model.tool.annotationKind else {
            model.selectedID = nil
            drag = .none
            return
        }

        model.recordUndo()
        switch kind {
        case .text:
            let lineHeight = TextLayout.lineHeight(fontSize: model.stroke.fontSize)
            let annotation = model.newAnnotation(.text, at: CGPoint(x: p.x, y: p.y - lineHeight / 2))
            model.add(annotation)
            beginEditing(annotation.id)
            drag = .none
        case .counter:
            let annotation = model.newAnnotation(.counter, at: p)
            model.add(annotation)
            drag = .moving(annotation.id, last: p)
        default:
            let annotation = model.newAnnotation(kind, at: p)
            model.add(annotation)
            drag = .creating(annotation.id)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let p = point(event)
        let shift = event.modifierFlags.contains(.shift)
        switch drag {
        case .none:
            return
        case let .creating(id):
            model.update(id) { a in
                guard let first = a.points.first else { return }
                switch a.kind {
                case .pencil:
                    if let last = a.points.last, hypot(last.x - p.x, last.y - p.y) > 1 / max(model.zoom, 0.1) { a.points.append(p) }
                case .arrow:
                    a.points = [first, shift ? Geometry.snapAngle(from: first, to: p) : p]
                default:
                    let r = Geometry.rect(from: first, to: p, square: shift)
                    let end = CGPoint(x: p.x < first.x ? r.minX : r.maxX, y: p.y < first.y ? r.minY : r.maxY)
                    a.points = [first, end]
                }
            }
        case let .moving(id, last):
            model.update(id) { $0.translate(dx: p.x - last.x, dy: p.y - last.y) }
            drag = .moving(id, last: p)
        case let .handle(id, index):
            model.update(id) { $0.moveHandle(index, to: p) }
        case let .cropping(start):
            let clamped = CGPoint(x: min(max(p.x, 0), bounds.width), y: min(max(p.y, 0), bounds.height))
            model.pendingCrop = Geometry.rect(from: start, to: clamped, square: shift)
        case let .cropMoving(original, start):
            var r = original.offsetBy(dx: p.x - start.x, dy: p.y - start.y)
            r.origin.x = min(max(r.minX, 0), bounds.width - r.width)
            r.origin.y = min(max(r.minY, 0), bounds.height - r.height)
            model.pendingCrop = r
        }
    }

    override func mouseUp(with event: NSEvent) {
        defer {
            drag = .none
            annotationsBeforeDrag = nil
        }
        if let before = annotationsBeforeDrag, before == model.annotations { model.discardLastUndo() }
        switch drag {
        case let .creating(id):
            if let a = model.annotations.first(where: { $0.id == id }), a.isDegenerate {
                model.remove(id)
                model.discardLastUndo()
            }
        case .cropping:
            if let crop = model.pendingCrop, crop.width < 4 || crop.height < 4 { model.pendingCrop = nil }
        default:
            break
        }
        cursor(for: point(event)).set()
    }

    // MARK: Keyboard

    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let shiftStep: CGFloat = flags.contains(.shift) ? 10 : 1
        switch Int(event.keyCode) {
        case 36, 76:
            if model.pendingCrop != nil { model.applyCrop(); return }
            if let selected = model.selected, selected.kind == .text { beginEditing(selected.id); return }
        case 53:
            if model.pendingCrop != nil { model.pendingCrop = nil; return }
            if model.selectedID != nil { model.selectedID = nil; return }
            if model.tool != .select && model.tool != .arrow { model.tool = .arrow; return }
            onEscapeWithNothingSelected?()
            return
        case 51, 117:
            model.deleteSelected()
            return
        case 48:
            if let color = model.hoverColor {
                ImageOutput.copyText(color.hex)
                HUD.show("Copied \(color.hex)", symbol: "eyedropper")
            }
            return
        case 123: model.nudgeSelected(dx: -shiftStep, dy: 0); return
        case 124: model.nudgeSelected(dx: shiftStep, dy: 0); return
        case 125: model.nudgeSelected(dx: 0, dy: shiftStep); return
        case 126: model.nudgeSelected(dx: 0, dy: -shiftStep); return
        default:
            break
        }
        if flags.intersection([.command, .control, .option]).isEmpty, event.charactersIgnoringModifiers?.lowercased() == "f" {
            model.cycleFill()
            HUD.show("Fill: \(model.fill.title)", symbol: "square.fill.on.square", duration: 0.9)
            return
        }
        if flags.intersection([.command, .control, .option]).isEmpty,
           let c = event.charactersIgnoringModifiers?.first, let tool = Tool.forShortcut(c) {
            model.tool = tool
            return
        }
        super.keyDown(with: event)
    }

    // MARK: Text editing

    func beginEditing(_ id: UUID) {
        guard let annotation = model.annotations.first(where: { $0.id == id }), let origin = annotation.points.first else { return }
        commitText()
        if annotation.text.isEmpty {
            textBeforeEditing = nil
        } else {
            model.recordUndo()
            textBeforeEditing = annotation.text
        }
        model.editingTextID = id
        let text = NSTextView(frame: .zero)
        text.delegate = self
        text.drawsBackground = false
        text.isRichText = false
        text.allowsUndo = true
        text.font = TextLayout.font(size: annotation.fontSize) as NSFont
        text.textColor = NSColor(cgColor: annotation.color.cgColor)
        text.insertionPointColor = Theme.nsCyan
        let pad = TextLayout.padding(fontSize: annotation.fontSize)
        text.textContainerInset = NSSize(width: pad - (text.textContainer?.lineFragmentPadding ?? 5), height: pad)
        text.textContainer?.widthTracksTextView = false
        text.textContainer?.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        text.isHorizontallyResizable = true
        text.isVerticallyResizable = true
        text.string = annotation.text
        text.wantsLayer = true
        text.layer?.borderColor = Theme.nsCyan.withAlphaComponent(0.8).cgColor
        text.layer?.borderWidth = 1 / max(model.zoom, 0.1)
        text.layer?.cornerRadius = 3
        text.frame = CGRect(origin: origin, size: annotation.bounds.size)
        addSubview(text)
        textView = text
        window?.makeFirstResponder(text)
        text.selectAll(nil)
    }

    func textDidChange(_ notification: Notification) {
        guard let text = textView, let id = model.editingTextID else { return }
        model.update(id) { $0.text = text.string }
        if let a = model.annotations.first(where: { $0.id == id }) {
            text.frame.size = CGSize(width: max(a.bounds.width, 20), height: a.bounds.height)
        }
    }

    func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if selector == #selector(NSResponder.insertNewline(_:)) {
            if NSApp.currentEvent?.modifierFlags.contains(.shift) == true {
                textView.insertText("\n", replacementRange: textView.selectedRange())
            } else {
                commitText()
            }
            return true
        }
        if selector == #selector(NSResponder.cancelOperation(_:)) {
            commitText()
            return true
        }
        return false
    }

    func commitText() {
        guard let text = textView, let id = model.editingTextID else { return }
        model.update(id) { $0.text = text.string }
        textView = nil
        text.removeFromSuperview()
        model.editingTextID = nil
        let isNew = textBeforeEditing == nil
        let unchanged = textBeforeEditing == text.string
        textBeforeEditing = nil
        if let a = model.annotations.first(where: { $0.id == id }), a.isDegenerate {
            model.remove(id)
            if isNew { model.discardLastUndo() }
        } else if unchanged {
            model.discardLastUndo()
        }
        window?.makeFirstResponder(self)
    }
}
