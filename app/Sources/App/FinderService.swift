import AppKit
import UniformTypeIdentifiers

@MainActor
final class FinderService: NSObject {
    static let shared = FinderService()

    @objc func openInAmazshot(_ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let files = Self.imageFiles(pasteboard)
        guard !files.isEmpty else { return }
        NSApp.activate(ignoringOtherApps: true)
        for file in files {
            if let image = ImageOutput.load(file) {
                Outputs.shared.edit(image)
            } else {
                HUD.show("Couldn't open \(file.lastPathComponent)", symbol: "exclamationmark.triangle.fill", duration: 3)
            }
        }
    }

    @objc func uploadWithAmazshot(_ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let files = Self.imageFiles(pasteboard)
        guard !files.isEmpty else { return }
        let uploader: S3Uploader
        do {
            uploader = try S3Uploader.current()
        } catch {
            NSApp.activate(ignoringOtherApps: true)
            HUD.show("Uploads aren't set up yet — add your bucket in Settings", symbol: "icloud.slash", duration: 3.5)
            Outputs.shared.openUploadSettings?()
            return
        }
        HUD.show(files.count == 1 ? "Uploading…" : "Uploading \(files.count) images…", symbol: "icloud.and.arrow.up", duration: 60)
        Task { @MainActor in
            var links: [String] = []
            for file in files {
                do {
                    let data = try Data(contentsOf: file)
                    let type = UTType(filenameExtension: file.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
                    let link = try await uploader.upload(data, contentType: type)
                    SettingsStore.shared.addRecentUpload(link)
                    links.append(link.absoluteString)
                } catch {
                    HUD.show("Upload failed: \(error.localizedDescription)", symbol: "exclamationmark.triangle.fill", duration: 4)
                    return
                }
            }
            ImageOutput.copyText(links.joined(separator: "\n"))
            HUD.show(links.count == 1 ? "Uploaded — link copied" : "Uploaded \(links.count) — links copied", symbol: "link.circle.fill", duration: 2.2)
        }
    }

    private static func imageFiles(_ pasteboard: NSPasteboard) -> [URL] {
        let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        return urls.filter { UTType(filenameExtension: $0.pathExtension)?.conforms(to: .image) == true }
    }
}
