import AppKit
import ScreenCaptureKit

struct CapturedImage {
    let image: CGImage
    let scale: CGFloat

    var pointSize: CGSize { CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale) }

    /// A crop of a ScreenCaptureKit image keeps the whole IOSurface of the screen alive. Redraw it into its own buffer.
    func detached() -> CapturedImage {
        let space = image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(
            data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return self }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return ctx.makeImage().map { CapturedImage(image: $0, scale: scale) } ?? self
    }
}

struct FrozenScreen {
    let screen: NSScreen
    let displayID: CGDirectDisplayID
    let image: CGImage

    var scale: CGFloat { CGFloat(image.width) / screen.frame.width }
}

struct WindowInfo: Equatable {
    let id: CGWindowID
    let frame: CGRect
    let owner: String
}

enum CaptureError: LocalizedError {
    case noDisplay, noWindow

    var errorDescription: String? {
        switch self {
        case .noDisplay: return "Couldn't find that display."
        case .noWindow: return "That window is gone."
        }
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber).map { CGDirectDisplayID($0.uint32Value) }
    }

    static var withMouse: NSScreen? {
        let p = NSEvent.mouseLocation
        return screens.first { NSMouseInRect(p, $0.frame, false) } ?? main
    }
}

enum TransientWindows {
    static var numbers = Set<Int>()
}

enum ScreenCapture {
    static var hasPermission: Bool { CGPreflightScreenCaptureAccess() }

    @MainActor
    static func ensurePermission() -> Bool {
        if CGPreflightScreenCaptureAccess() { return true }
        PermissionSetup.shared.show()
        return false
    }

    @MainActor
    static func reportFailure(_ error: Error, _ title: String = "Capture failed") {
        if hasPermission {
            HUD.show("\(title): \(error.localizedDescription)", symbol: "exclamationmark.triangle.fill", duration: 3)
        } else {
            PermissionSetup.shared.show()
        }
    }

    @MainActor
    static func freeze(screens: [NSScreen] = NSScreen.screens) async throws -> [FrozenScreen] {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let excluded = content.windows.filter { TransientWindows.numbers.contains(Int($0.windowID)) }
        var result: [FrozenScreen] = []
        for screen in screens {
            guard let id = screen.displayID, let display = content.displays.first(where: { $0.displayID == id }) else { continue }
            let filter = SCContentFilter(display: display, excludingWindows: excluded)
            let config = SCStreamConfiguration()
            config.width = Int(screen.frame.width * screen.backingScaleFactor)
            config.height = Int(screen.frame.height * screen.backingScaleFactor)
            config.showsCursor = false
            config.captureResolution = .best
            config.colorSpaceName = CGColorSpace.sRGB
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            result.append(FrozenScreen(screen: screen, displayID: id, image: image))
        }
        return result
    }

    @MainActor
    static func captureWindow(id: CGWindowID, shadow: Bool) async throws -> CapturedImage {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let window = content.windows.first(where: { $0.windowID == id }) else { throw CaptureError.noWindow }
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let scale = CGFloat(filter.pointPixelScale)
        let config = SCStreamConfiguration()
        config.width = Int(filter.contentRect.width * scale)
        config.height = Int(filter.contentRect.height * scale)
        config.showsCursor = false
        config.captureResolution = .best
        config.ignoreShadowsSingleWindow = true
        config.shouldBeOpaque = false
        config.colorSpaceName = CGColorSpace.sRGB
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        let captureScale = CGFloat(image.width) / max(filter.contentRect.width, 1)
        guard shadow, let shadowed = Renderer.addingShadow(to: image, scale: captureScale) else {
            return CapturedImage(image: image, scale: captureScale)
        }
        return CapturedImage(image: shadowed, scale: captureScale)
    }

    static func onScreenWindows() -> [WindowInfo] {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return [] }
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        let ownPID = ProcessInfo.processInfo.processIdentifier
        return list.compactMap { info in
            guard (info[kCGWindowLayer as String] as? Int) == 0,
                  (info[kCGWindowOwnerPID as String] as? Int32) != ownPID,
                  ((info[kCGWindowAlpha as String] as? Double) ?? 1) > 0.01,
                  let number = info[kCGWindowNumber as String] as? Int,
                  let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
                  bounds.width > 40, bounds.height > 40
            else { return nil }
            return WindowInfo(
                id: CGWindowID(number),
                frame: Geometry.cocoaRect(fromQuartz: bounds, primaryScreenHeight: primaryHeight),
                owner: info[kCGWindowOwnerName as String] as? String ?? ""
            )
        }
    }
}
