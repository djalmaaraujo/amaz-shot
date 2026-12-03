import AppKit
import SwiftUI

@MainActor
final class CloudLinksWindowController: NSWindowController {
    static let shared = CloudLinksWindowController()
    private let model = CloudLinksModel()

    private init() {
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 620, height: 560),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered, defer: false
        )
        window.title = "Cloud Links"
        window.minSize = NSSize(width: 480, height: 360)
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.contentView = NSHostingView(rootView: CloudLinksView(model: model, store: SettingsStore.shared))
        window.center()
    }

    required init?(coder: NSCoder) { fatalError() }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        model.reload()
    }
}

@MainActor
final class CloudLinksModel: ObservableObject {
    @Published private(set) var links: [CloudLink] = []
    @Published private(set) var next: String?
    @Published private(set) var loading = false
    @Published private(set) var busy: Set<String> = []
    @Published var message: String?

    private var token: String { SettingsStore.shared.cloudToken }

    func reload() {
        links = []
        next = nil
        load(before: nil)
    }

    func loadMore() {
        guard let next else { return }
        load(before: next)
    }

    private func load(before: String?) {
        guard !loading, !token.isEmpty else { return }
        loading = true
        message = nil
        Task {
            defer { loading = false }
            do {
                let page = try await CloudClient().links(token: token, before: before)
                let known = Set(links.map(\.id))
                links += page.images.filter { !known.contains($0.id) }
                next = page.next
            } catch {
                message = error.localizedDescription
            }
        }
    }

    func setDisabled(_ link: CloudLink, _ disabled: Bool) {
        run(link) {
            let state = try await CloudClient().setLink(link.id, disabled: disabled, token: self.token)
            if let index = self.links.firstIndex(where: { $0.id == state.id }) { self.links[index].disabled = state.disabled }
        }
    }

    func delete(_ link: CloudLink) {
        run(link) {
            do {
                try await CloudClient().deleteLink(link.id, token: self.token)
            } catch CloudError.notFound {
            }
            self.links.removeAll { $0.id == link.id }
            if let account = SettingsStore.shared.cloudAccount {
                SettingsStore.shared.updateCloudUsage(activeLinks: max(account.activeLinks - 1, 0), linkLimit: nil)
            }
            SettingsStore.shared.removeRecentUploads([link.url, link.imageURL])
        }
    }

    private func run(_ link: CloudLink, _ work: @escaping @MainActor () async throws -> Void) {
        busy.insert(link.id)
        message = nil
        Task {
            defer { busy.remove(link.id) }
            do { try await work() } catch { message = error.localizedDescription }
        }
    }
}

private struct CloudLinksView: View {
    @ObservedObject var model: CloudLinksModel
    @ObservedObject var store: SettingsStore
    @State private var pendingDelete: CloudLink?

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            content
        }
        .frame(minWidth: 480, minHeight: 360)
        .confirmationDialog("Delete this link?", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }), presenting: pendingDelete) { link in
            Button("Delete", role: .destructive) { model.delete(link) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("The link stops working and the image is deleted. This can't be undone. It can take up to an hour to disappear everywhere.")
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Cloud Links").font(.title3.weight(.semibold))
                if let account = store.cloudAccount {
                    Text(verbatim: "\(CloudLimits.usage(account)) · uploading past \(account.linkLimit) replaces the oldest")
                        .font(.caption).foregroundColor(.secondary)
                }
            }
            Spacer()
            if model.loading { ProgressView().controlSize(.small) }
            Button { model.reload() } label: { Image(systemName: "arrow.clockwise") }
                .help("Reload")
                .disabled(model.loading)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    @ViewBuilder private var content: some View {
        if model.links.isEmpty {
            VStack(spacing: 10) {
                Spacer()
                if let message = model.message {
                    Image(systemName: "exclamationmark.triangle").font(.largeTitle).foregroundColor(.orange)
                    Text(verbatim: message).foregroundColor(.secondary).multilineTextAlignment(.center)
                    Button("Try again") { model.reload() }
                } else if model.loading {
                    ProgressView()
                } else {
                    Image(systemName: "icloud").font(.largeTitle).foregroundColor(.secondary)
                    Text("No links yet. Upload a capture with ⌘U.").foregroundColor(.secondary)
                }
                Spacer()
            }
            .frame(maxWidth: .infinity)
        } else {
            List {
                ForEach(model.links) { link in
                    CloudLinkRow(link: link, kind: store.settings.cloudLinkKind, busy: model.busy.contains(link.id),
                                 toggle: { model.setDisabled(link, !link.disabled) },
                                 delete: { pendingDelete = link })
                }
                if model.next != nil {
                    HStack {
                        Spacer()
                        Button(model.loading ? "Loading…" : "Load more") { model.loadMore() }.disabled(model.loading)
                        Spacer()
                    }
                    .padding(.vertical, 6)
                }
                if let message = model.message {
                    Text(verbatim: message).font(.caption).foregroundColor(.red)
                }
            }
            .listStyle(.inset(alternatesRowBackgrounds: true))
        }
    }
}

private struct CloudLinkRow: View {
    let link: CloudLink
    let kind: CloudLinkKind
    let busy: Bool
    let toggle: () -> Void
    let delete: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            thumbnail
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(verbatim: link.url.replacingOccurrences(of: "https://", with: ""))
                        .font(.system(.body, design: .monospaced)).lineLimit(1).truncationMode(.middle)
                    if link.disabled {
                        Text("Disabled")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6).padding(.vertical, 1)
                            .background(Capsule().fill(Color.orange.opacity(0.2)))
                            .foregroundColor(.orange)
                    }
                }
                Text(verbatim: details).font(.caption).foregroundColor(.secondary)
            }
            Spacer(minLength: 8)
            if busy { ProgressView().controlSize(.small) }
            actions
        }
        .padding(.vertical, 4)
        .opacity(link.disabled ? 0.7 : 1)
    }

    private var thumbnail: some View {
        AsyncImage(url: URL(string: link.imageURL)) { phase in
            if let image = phase.image {
                image.resizable().aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: link.disabled ? "eye.slash" : "photo").foregroundColor(.secondary)
            }
        }
        .frame(width: 64, height: 40)
        .background(Color.secondary.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 5))
        .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.secondary.opacity(0.25)))
    }

    private var actions: some View {
        HStack(spacing: 4) {
            Button { copy() } label: { Image(systemName: "doc.on.doc") }.help("Copy link")
            Button { if let url = URL(string: link.url) { NSWorkspace.shared.open(url) } } label: { Image(systemName: "safari") }
                .help("Open")
            Button(action: toggle) { Image(systemName: link.disabled ? "eye" : "eye.slash") }
                .help(link.disabled ? "Enable" : "Disable")
            Button(action: delete) { Image(systemName: "trash") }.help("Delete")
        }
        .buttonStyle(.borderless)
        .disabled(busy)
    }

    private var details: String {
        let date = link.createdDate.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? link.createdAt
        return [date, link.bytes > 0 ? ByteCountFormatter.string(fromByteCount: Int64(link.bytes), countStyle: .file) : nil]
            .compactMap { $0 }.joined(separator: " · ")
    }

    private func copy() {
        ImageOutput.copyText(kind == .image && !link.imageURL.isEmpty ? link.imageURL : link.url)
        HUD.show("Link copied", symbol: "link")
    }
}
