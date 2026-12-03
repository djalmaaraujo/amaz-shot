import AppKit
import Combine

struct EditorSnapshot {
    let image: CGImage
    let annotations: [Annotation]
}

enum StrokeSize: CGFloat, CaseIterable {
    case small = 2, medium = 4, large = 8

    var fontSize: CGFloat {
        switch self {
        case .small: return 16
        case .medium: return 24
        case .large: return 40
        }
    }

    var title: String {
        switch self {
        case .small: return "S"
        case .medium: return "M"
        case .large: return "L"
        }
    }
}

@MainActor
final class EditorModel: ObservableObject {
    @Published private(set) var image: CGImage
    let scale: CGFloat
    @Published var annotations: [Annotation] = []
    @Published var selectedID: UUID?
    @Published var tool: Tool = .arrow { didSet { if tool != oldValue { toolChanged() } } }
    @Published var color: RGBA = .red
    @Published var stroke: StrokeSize = .medium
    @Published var fill: ShapeFill = .outline
    private(set) var toolBeforePicker: Tool = .arrow
    @Published var hoverColor: RGBA?
    @Published var zoom: CGFloat = 1
    @Published var pendingCrop: CGRect?
    @Published var editingTextID: UUID?
    @Published private(set) var canUndo = false
    @Published private(set) var canRedo = false

    private var history = History<EditorSnapshot>()
    private var pixelatedCache: CGImage?

    init(capture: CapturedImage) {
        image = capture.image
        scale = capture.scale
    }

    var pointSize: CGSize { CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale) }

    var canvasRect: CGRect { CGRect(origin: .zero, size: pointSize) }

    var selected: Annotation? { annotations.first { $0.id == selectedID } }

    var pixelated: CGImage? {
        if pixelatedCache == nil { pixelatedCache = Renderer.pixelated(image, scale: scale) }
        return pixelatedCache
    }

    var needsPixelated: Bool { annotations.contains { $0.kind == .blur } }

    private func toolChanged() {
        if tool != .crop { pendingCrop = nil }
        if tool == .picker { return }
        toolBeforePicker = tool
        if tool != .select, let selected, selected.kind != tool.annotationKind { selectedID = nil }
    }

    func apply(fill: ShapeFill) {
        self.fill = fill
        guard let selected, selected.kind.supportsFill else { return }
        recordUndo()
        update(selectedID) { $0.fill = fill }
    }

    func cycleFill() {
        apply(fill: (selected?.kind.supportsFill == true ? selected!.fill : fill).next)
    }

    func pickColor(at p: CGPoint) -> RGBA? {
        guard let picked = colorAt(p) else { return nil }
        apply(color: picked)
        tool = toolBeforePicker
        return picked
    }

    func recordUndo() {
        history.record(EditorSnapshot(image: image, annotations: annotations))
        syncHistoryFlags()
    }

    func discardLastUndo() {
        history.discardLast()
        syncHistoryFlags()
    }

    func undo() {
        guard let previous = history.undo(current: EditorSnapshot(image: image, annotations: annotations)) else { return }
        restore(previous)
    }

    func redo() {
        guard let next = history.redo(current: EditorSnapshot(image: image, annotations: annotations)) else { return }
        restore(next)
    }

    private func restore(_ snapshot: EditorSnapshot) {
        if snapshot.image !== image { pixelatedCache = nil }
        image = snapshot.image
        annotations = snapshot.annotations
        if let selectedID, !annotations.contains(where: { $0.id == selectedID }) { self.selectedID = nil }
        editingTextID = nil
        pendingCrop = nil
        syncHistoryFlags()
    }

    private func syncHistoryFlags() {
        canUndo = history.canUndo
        canRedo = history.canRedo
    }

    func index(of id: UUID?) -> Int? {
        guard let id else { return nil }
        return annotations.firstIndex { $0.id == id }
    }

    func update(_ id: UUID?, _ change: (inout Annotation) -> Void) {
        guard let i = index(of: id) else { return }
        change(&annotations[i])
    }

    func add(_ annotation: Annotation) {
        annotations.append(annotation)
        selectedID = annotation.id
    }

    func remove(_ id: UUID?) {
        annotations.removeAll { $0.id == id }
        if selectedID == id { selectedID = nil }
    }

    func deleteSelected() {
        guard selectedID != nil else { return }
        recordUndo()
        remove(selectedID)
    }

    func nudgeSelected(dx: CGFloat, dy: CGFloat) {
        guard selectedID != nil else { return }
        recordUndo()
        update(selectedID) { $0.translate(dx: dx, dy: dy) }
    }

    func apply(color: RGBA) {
        self.color = color
        guard selectedID != nil else { return }
        recordUndo()
        update(selectedID) { $0.color = color }
    }

    func apply(stroke: StrokeSize) {
        self.stroke = stroke
        guard selectedID != nil else { return }
        recordUndo()
        update(selectedID) {
            $0.lineWidth = stroke.rawValue
            $0.fontSize = stroke.fontSize
        }
    }

    func newAnnotation(_ kind: AnnotationKind, at p: CGPoint) -> Annotation {
        var a = Annotation(kind: kind, points: kind.isDragCreated ? [p, p] : [p], color: color, lineWidth: stroke.rawValue, fontSize: stroke.fontSize)
        if kind == .pencil { a.points = [p] }
        if kind == .counter { a.number = AnnotationList.nextCounterNumber(in: annotations) }
        if kind.supportsFill { a.fill = fill }
        if kind == .highlighter, color == .red { a.color = RGBA(hex: "#FFCC00")! }
        return a
    }

    func applyCrop() {
        guard let crop = pendingCrop?.integral.intersection(canvasRect), crop.width >= 4, crop.height >= 4 else {
            pendingCrop = nil
            return
        }
        let pixels = Geometry.pixelRect(forImagePointRect: crop, scale: scale, imagePixelSize: CGSize(width: image.width, height: image.height))
        guard let cropped = image.cropping(to: pixels) else { return }
        recordUndo()
        image = cropped
        pixelatedCache = nil
        annotations = AnnotationList.cropped(annotations, to: crop)
        pendingCrop = nil
        tool = .select
    }

    func colorAt(_ p: CGPoint) -> RGBA? {
        ImageOutput.pixelColor(image, x: Int((p.x * scale).rounded(.down)), y: Int((p.y * scale).rounded(.down)))
    }

    func rendered() -> CapturedImage {
        let finished = annotations.filter { !$0.isDegenerate }
        let output = Renderer.export(image: image, scale: scale, annotations: finished) ?? image
        return CapturedImage(image: output, scale: scale)
    }
}
