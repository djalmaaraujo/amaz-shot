import AppKit
import ImageIO
import UniformTypeIdentifiers

enum ImageOutput {
    static func pngData(_ image: CGImage, scale: CGFloat) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        let dpi = 72 * scale
        let props: [CFString: Any] = [kCGImagePropertyDPIWidth: dpi, kCGImagePropertyDPIHeight: dpi]
        CGImageDestinationAddImage(dest, image, props as CFDictionary)
        return CGImageDestinationFinalize(dest) ? data as Data : nil
    }

    static func nsImage(_ capture: CapturedImage) -> NSImage {
        NSImage(cgImage: capture.image, size: capture.pointSize)
    }

    static func copy(_ capture: CapturedImage) {
        let pb = NSPasteboard.general
        pb.clearContents()
        let item = NSPasteboardItem()
        if let png = pngData(capture.image, scale: capture.scale) { item.setData(png, forType: .png) }
        if let tiff = nsImage(capture).tiffRepresentation { item.setData(tiff, forType: .tiff) }
        pb.writeObjects([item])
    }

    static func copyText(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    static func filename(_ settings: AppSettings, date: Date = Date()) -> String {
        Filename.render(settings.filenameTemplate, date: date)
    }

    @discardableResult
    static func save(_ capture: CapturedImage, settings: AppSettings) throws -> URL {
        let folder = URL(fileURLWithPath: settings.expandedSaveFolder, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = Filename.uniqueURL(in: folder, base: filename(settings), ext: "png") { FileManager.default.fileExists(atPath: $0.path) }
        try write(capture, to: url)
        return url
    }

    static func write(_ capture: CapturedImage, to url: URL) throws {
        guard let data = pngData(capture.image, scale: capture.scale) else { throw CocoaError(.fileWriteUnknown) }
        try data.write(to: url, options: .atomic)
    }

    static func temporaryFile(_ capture: CapturedImage, name: String) -> URL? {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("Amazshot", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("\(name).png")
        return (try? write(capture, to: url)) != nil ? url : nil
    }

    static func load(_ url: URL) -> CapturedImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return load(source)
    }

    static func load(data: Data) -> CapturedImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return load(source)
    }

    private static func load(_ source: CGImageSource) -> CapturedImage? {
        guard let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let dpi = (props?[kCGImagePropertyDPIWidth] as? Double) ?? 72
        return CapturedImage(image: image, scale: max(1, (dpi / 72).rounded()))
    }

    static func fromPasteboard() -> CapturedImage? {
        let pb = NSPasteboard.general
        if let data = pb.data(forType: .png), let capture = load(data: data) { return capture }
        if let url = (pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL])?.first,
           let capture = load(url) { return capture }
        guard let image = NSImage(pasteboard: pb),
              let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let scale = image.size.width > 0 ? max(1, (CGFloat(cg.width) / image.size.width).rounded()) : 1
        return CapturedImage(image: cg, scale: scale)
    }

    static var lastCaptureURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Amazshot", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("last.png")
    }

    @MainActor private(set) static var lastCapture: CapturedImage?

    @MainActor static func rememberLast(_ capture: CapturedImage) {
        lastCapture = capture
        let image = capture.image
        DispatchQueue.global(qos: .utility).async {
            try? write(capture, to: lastCaptureURL)
            DispatchQueue.main.async { if lastCapture?.image === image { lastCapture = nil } }
        }
    }

    static func pixelColor(_ image: CGImage, x: Int, y: Int) -> RGBA? {
        guard x >= 0, y >= 0, x < image.width, y < image.height,
              let pixel = image.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)) else { return nil }
        var data = [UInt8](repeating: 0, count: 4)
        guard let ctx = CGContext(
            data: &data, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return RGBA(bytes: data[0], data[1], data[2])
    }
}
