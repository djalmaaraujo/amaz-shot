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
        let uploader: ImageUploader
        do {
            uploader = try Uploader.current()
        } catch {
            NSApp.activate(ignoringOtherApps: true)
            HUD.show(Uploader.notConfiguredMessage, symbol: "icloud.slash", duration: 3.5)
            Outputs.shared.openUploadSettings?()
            return
        }
        Task { @MainActor in
            guard let gate = await CloudGate.check(uploads: files.count) else { return }
            HUD.show(files.count == 1 ? "Uploading…" : "Uploading \(files.count) images…", symbol: "icloud.and.arrow.up", duration: 60)
            var links: [String] = []
            var replaced = false
            for file in files {
                do {
                    let data = try Data(contentsOf: file)
                    let type = UTType(filenameExtension: file.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
                    let result = try await uploader.upload(data, contentType: type)
                    SettingsStore.shared.addRecentUpload(result.url)
                    links.append(result.url.absoluteString)
                    replaced = replaced || result.replacedOldest
                } catch {
                    if !links.isEmpty { ImageOutput.copyText(links.joined(separator: "\n")) }
                    Outputs.shared.uploadFailed(error)
                    return
                }
            }
            ImageOutput.copyText(links.joined(separator: "\n"))
            Outputs.shared.uploaded(count: links.count, replaced: replaced, gate: gate)
        }
    }

    private static func imageFiles(_ pasteboard: NSPasteboard) -> [URL] {
        let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        return urls.filter { UTType(filenameExtension: $0.pathExtension)?.conforms(to: .image) == true }
    }
}
