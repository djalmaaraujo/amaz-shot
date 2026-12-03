import AppKit
import ServiceManagement
import SwiftUI

@MainActor
final class SettingsWindowController: NSWindowController {
    static let shared = SettingsWindowController()
    private let tabs = SettingsTabs()

    private init() {
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 560, height: 520),
            styleMask: [.titled, .closable],
            backing: .buffered, defer: false
        )
        window.title = "Amazshot Settings"
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.contentView = NSHostingView(rootView: SettingsView(store: SettingsStore.shared, tabs: tabs))
        window.center()
    }

    required init?(coder: NSCoder) { fatalError() }

    func show(tab: SettingsTab? = nil) {
        if let tab { tabs.selected = tab }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

enum SettingsTab: Hashable { case general, shortcuts, upload, about }

final class SettingsTabs: ObservableObject {
    @Published var selected: SettingsTab = .general
}

struct SettingsView: View {
    @ObservedObject var store: SettingsStore
    @ObservedObject var tabs: SettingsTabs

    var body: some View {
        TabView(selection: $tabs.selected) {
            GeneralSettings(store: store).tabItem { Label("General", systemImage: "gearshape") }.tag(SettingsTab.general)
            ShortcutSettings(store: store).tabItem { Label("Shortcuts", systemImage: "keyboard") }.tag(SettingsTab.shortcuts)
            UploadSettings(store: store).tabItem { Label("Upload", systemImage: "icloud.and.arrow.up") }.tag(SettingsTab.upload)
            AboutView(store: store, updater: Updater.shared).tabItem { Label("About", systemImage: "info.circle") }.tag(SettingsTab.about)
        }
        .padding(20)
        .frame(width: 560, height: 520)
    }
}

private struct GeneralSettings: View {
    @ObservedObject var store: SettingsStore
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        Form {
            Section {
                Picker("After a capture", selection: $store.settings.afterCapture) {
                    ForEach(AfterCapture.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.radioGroup)
                if store.settings.afterCapture == .thumbnail {
                    LabeledContent("Thumbnail stays for") {
                        Stepper(value: $store.settings.thumbnailSeconds, in: 2...60, step: 1) {
                            Text(verbatim: "\(Int(store.settings.thumbnailSeconds)) s").monospacedDigit()
                        }
                    }
                }
                Toggle("Copy every capture to the clipboard", isOn: $store.settings.copyToClipboard)
                Toggle("Close the editor after copying (⌘C)", isOn: $store.settings.closeEditorOnCopy)
                Toggle("Play the shutter sound", isOn: $store.settings.playSound)
            }
            Section {
                Toggle("Save every capture automatically", isOn: $store.settings.autoSave)
                LabeledContent("Folder") {
                    HStack {
                        Text(verbatim: store.settings.saveFolder).lineLimit(1).truncationMode(.middle).foregroundColor(.secondary)
                        Button("Choose…", action: chooseFolder)
                    }
                }
                TextField("File name", text: $store.settings.filenameTemplate)
                Text(verbatim: "\(ImageOutput.filename(store.settings)).png  ·  tokens: {yyyy} {MM} {dd} {HH} {mm} {ss}")
                    .font(.caption).foregroundColor(.secondary)
            }
            Section {
                Toggle("Show crosshair lines while selecting", isOn: $store.settings.showCrosshair)
                Toggle("Show the magnifier while selecting", isOn: $store.settings.showMagnifier)
                Toggle("Keep the window shadow in window captures", isOn: $store.settings.windowShadow)
                LabeledContent("Delayed capture") {
                    Stepper(value: $store.settings.delaySeconds, in: 1...30) {
                        Text(verbatim: "\(store.settings.delaySeconds) s").monospacedDigit()
                    }
                }
                LabeledContent("Screen Recording") {
                    HStack {
                        if ScreenCapture.hasPermission {
                            Label("Allowed", systemImage: "checkmark.circle.fill").foregroundColor(.green)
                        } else {
                            Label("Not allowed", systemImage: "exclamationmark.triangle.fill").foregroundColor(.orange)
                        }
                        Button("Set Up…") { PermissionSetup.shared.show() }
                    }
                }
                Toggle("Open Amazshot at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, enabled in setLaunchAtLogin(enabled) }
                if let loginError { Text(verbatim: loginError).font(.caption).foregroundColor(.red) }
            }
        }
        .formStyle(.grouped)
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.directoryURL = URL(fileURLWithPath: store.settings.expandedSaveFolder)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        store.settings.saveFolder = (url.path as NSString).abbreviatingWithTildeInPath
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = error.localizedDescription
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}

private struct ShortcutSettings: View {
    @ObservedObject var store: SettingsStore

    var body: some View {
        Form {
            Section {
                ForEach(CaptureAction.allCases, id: \.self) { action in
                    LabeledContent(action.title) { ShortcutRecorder(action: action, store: store) }
                }
            } footer: {
                Text("Click a shortcut, then press the new keys. Esc cancels, ⌫ clears. Every shortcut also works as a link: amazshot://capture/area, /fullscreen, /window, /repeat, /delayed/5, amazshot://open/clipboard.")
                    .font(.caption).foregroundColor(.secondary)
            }
            Section("While selecting an area") {
                hint("Drag", "select an area")
                hint("Shift", "keep it square")
                hint("Click", "capture the window under the cursor")
                hint("Space", "switch between area and window mode")
                hint("↩", "capture the whole screen")
                hint("Arrows", "move the cursor 1 pt (Shift: 10 pt)")
                hint("Esc / right-click", "cancel")
            }
        }
        .formStyle(.grouped)
    }

    private func hint(_ key: String, _ text: String) -> some View {
        LabeledContent { Text(text).foregroundColor(.secondary) } label: {
            Text(verbatim: key).font(.system(.body, design: .monospaced))
        }
    }
}

struct ShortcutRecorder: View {
    let action: CaptureAction
    @ObservedObject var store: SettingsStore
    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        HStack(spacing: 6) {
            Button(action: toggle) {
                Text(verbatim: recording ? "Type shortcut…" : (store.settings.shortcuts[action]?.displayString ?? "Record"))
                    .font(.system(.body, design: .monospaced))
                    .frame(minWidth: 110)
            }
            .buttonStyle(.bordered)
            .tint(recording ? Theme.cyan : nil)
            if store.settings.shortcuts[action] != nil && !recording {
                Button { store.settings.shortcuts[action] = nil; applyShortcuts() } label: {
                    Image(systemName: "xmark.circle.fill").foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
                .help("Remove shortcut")
            }
        }
        .onDisappear(perform: stop)
    }

    private func toggle() {
        recording ? stop() : start()
    }

    private func start() {
        recording = true
        HotKeyCenter.shared.suspend()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            handle(event)
            return nil
        }
    }

    private func handle(_ event: NSEvent) {
        if event.keyCode == 53 { stop(); return }
        if event.keyCode == 51 || event.keyCode == 117 {
            store.settings.shortcuts[action] = nil
            stop()
            return
        }
        let combo = KeyCombo(keyCode: UInt32(event.keyCode), modifiers: Self.carbonModifiers(event.modifierFlags))
        guard combo.isValidGlobalShortcut else { NSSound.beep(); return }
        if let other = store.settings.conflictingAction(for: combo, excluding: action) {
            store.settings.shortcuts[other] = nil
        }
        store.settings.shortcuts[action] = combo
        stop()
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        guard recording else { return }
        recording = false
        HotKeyCenter.shared.resume()
        applyShortcuts()
    }

    private func applyShortcuts() {
        let failed = HotKeyCenter.shared.apply(store.settings.shortcuts)
        if failed.contains(action) {
            HUD.show("That shortcut is taken by another app", symbol: "exclamationmark.triangle.fill", duration: 2.5)
        }
        NotificationCenter.default.post(name: .shortcutsChanged, object: nil)
    }

    static func carbonModifiers(_ flags: NSEvent.ModifierFlags) -> UInt32 {
        var m: UInt32 = 0
        if flags.contains(.command) { m |= KeyCombo.command }
        if flags.contains(.shift) { m |= KeyCombo.shift }
        if flags.contains(.option) { m |= KeyCombo.option }
        if flags.contains(.control) { m |= KeyCombo.control }
        return m
    }
}

extension Notification.Name {
    static let shortcutsChanged = Notification.Name("amazshot.shortcutsChanged")
}

private struct UploadSettings: View {
    @ObservedObject var store: SettingsStore

    var body: some View {
        Form {
            Section {
                Picker("Upload to", selection: $store.settings.uploadDestination) {
                    ForEach(UploadDestination.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                Text(verbatim: caption).font(.caption).foregroundColor(.secondary)
            }
            switch store.settings.uploadDestination {
            case .cloud: CloudUploadSettings(store: store, connection: CloudConnection.shared)
            case .s3: S3UploadSettings(store: store)
            }
        }
        .formStyle(.grouped)
    }

    private var caption: String {
        switch store.settings.uploadDestination {
        case .cloud: return "Hosted links on amazshot.cloud, paid per upload. The link is copied to the clipboard after the upload."
        case .s3: return "Works with AWS S3, Cloudflare R2, Backblaze B2, DigitalOcean Spaces, Wasabi and MinIO. The link is copied to the clipboard after the upload."
        }
    }
}

private struct CloudUploadSettings: View {
    @ObservedObject var store: SettingsStore
    @ObservedObject var connection: CloudConnection

    var body: some View {
        if case let .waiting(code) = connection.phase {
            waiting(code)
        } else if !store.cloudToken.isEmpty {
            linked
        } else {
            notLinked
        }
    }

    private var notLinked: some View {
        Section {
            Text("Amazshot Cloud hosts your screenshots and gives you a short link to share. Connect this Mac to your account to upload there.")
                .font(.callout).foregroundColor(.secondary)
            HStack {
                Button(connection.phase == .starting ? "Connecting…" : "Connect account…", action: connection.connect)
                    .buttonStyle(.borderedProminent)
                    .disabled(connection.phase == .starting)
                Spacer()
            }
            failure
        }
    }

    private func waiting(_ code: CloudDeviceCode) -> some View {
        Section {
            VStack(spacing: 12) {
                Text("Approve this Mac in your browser. Check that it shows this code:")
                    .font(.callout).foregroundColor(.secondary).multilineTextAlignment(.center)
                Text(verbatim: code.userCode)
                    .font(.system(size: 36, weight: .bold, design: .monospaced))
                    .textSelection(.enabled)
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Waiting for approval…").foregroundColor(.secondary)
                }
                HStack {
                    Button("Open the page again") {
                        if let url = URL(string: code.verificationURIComplete) { NSWorkspace.shared.open(url) }
                    }
                    Button("Cancel", action: connection.cancel)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
        }
    }

    @ViewBuilder private var linked: some View {
        Section("Account") {
            HStack {
                Image(systemName: "checkmark.circle.fill").foregroundColor(.green)
                Text(verbatim: accountLine)
                Spacer()
            }
            HStack {
                Button("Open dashboard") { NSWorkspace.shared.open(store.cloudDashboard) }
                Spacer()
                Button("Disconnect", role: .destructive, action: connection.disconnect)
            }
            failure
        }
        .onAppear(perform: connection.refresh)
        Section {
            Picker("Copy", selection: $store.settings.cloudLinkKind) {
                ForEach(CloudLinkKind.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            Picker("Keep images for", selection: $store.settings.cloudRetention) {
                ForEach(CloudRetention.allCases, id: \.self) { Text($0.title).tag($0) }
            }
        } header: {
            Text("Links")
        } footer: {
            Text(verbatim: linkExample).font(.caption).foregroundColor(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private var failure: some View {
        if let message = connection.message {
            Text(verbatim: message).font(.caption).foregroundColor(.red)
        }
    }

    private var accountLine: String {
        guard let account = store.cloudAccount else { return "Connected" }
        return "Connected as \(account.username) · \(account.credits) credit\(account.credits == 1 ? "" : "s")"
    }

    private var linkExample: String {
        let user = store.cloudAccount?.username ?? "you"
        switch store.settings.cloudLinkKind {
        case .page: return "A page that shows the image: \(user).amazshot.cloud/k3x9…"
        case .image: return "The image file itself, for Markdown and chat embeds: \(user).amazshot.cloud/\(store.settings.cloudRetention.rawValue)/k3x9….png"
        }
    }
}

private struct S3UploadSettings: View {
    @ObservedObject var store: SettingsStore
    @State private var secret = SettingsStore.shared.s3Secret
    @State private var testing = false
    @State private var testResult: (ok: Bool, message: String)?

    var body: some View {
        Section("Bucket") {
            TextField("Endpoint", text: $store.settings.s3.endpoint, prompt: Text("empty = AWS · e.g. <account>.r2.cloudflarestorage.com"))
            TextField("Region", text: $store.settings.s3.region, prompt: Text("us-east-1 · auto for R2"))
            TextField("Bucket", text: $store.settings.s3.bucket)
            TextField("Folder", text: $store.settings.s3.pathPrefix, prompt: Text("amazshot"))
            Toggle("Path-style URLs (MinIO and most self-hosted servers)", isOn: $store.settings.s3.pathStyle)
        }
        Section("Credentials") {
            TextField("Access key ID", text: $store.settings.s3.accessKeyID)
            SecureField("Secret access key", text: $secret)
                .onChange(of: secret) { _, value in store.s3Secret = value }
            Text("The secret lives in your Keychain, never in a settings file.").font(.caption).foregroundColor(.secondary)
        }
        Section("Public link") {
            TextField("Public base URL", text: $store.settings.s3.publicBaseURL, prompt: Text("optional · e.g. https://shots.example.com"))
            Toggle("Send x-amz-acl: public-read", isOn: $store.settings.s3.publicReadACL)
        }
        Section {
            HStack {
                Button(testing ? "Testing…" : "Test connection", action: test)
                    .disabled(testing || !store.settings.s3.isComplete || secret.isEmpty)
                if let testResult {
                    Image(systemName: testResult.ok ? "checkmark.circle.fill" : "xmark.octagon.fill")
                        .foregroundColor(testResult.ok ? .green : .red)
                    Text(verbatim: testResult.message).font(.caption).lineLimit(2)
                }
            }
        }
    }

    private func test() {
        testing = true
        testResult = nil
        let uploader = S3Uploader(config: store.settings.s3, secret: secret)
        Task { @MainActor in
            do {
                try await uploader.testConnection()
                testResult = (true, "Wrote and deleted a test file.")
            } catch {
                testResult = (false, error.localizedDescription)
            }
            testing = false
        }
    }
}

@MainActor
final class CloudConnection: ObservableObject {
    static let shared = CloudConnection()

    enum Phase: Equatable {
        case idle, starting
        case waiting(CloudDeviceCode)
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var message: String?
    private var task: Task<Void, Never>?
    private var store: SettingsStore { .shared }

    func connect() {
        task?.cancel()
        message = nil
        phase = .starting
        task = Task { await link() }
    }

    func cancel() {
        task?.cancel()
        task = nil
        phase = .idle
    }

    func disconnect() {
        cancel()
        message = nil
        store.disconnectCloud()
    }

    func refresh() {
        let token = store.cloudToken
        guard !token.isEmpty else { return }
        Task {
            do {
                store.cloudAccount = try await CloudClient().me(token: token)
                message = nil
            } catch CloudError.unauthorized {
                store.disconnectCloud()
                message = "This Mac was disconnected from Amazshot Cloud. Connect it again."
            } catch {
                message = error.localizedDescription
            }
        }
    }

    private func link() async {
        let client = CloudClient()
        do {
            let code = try await client.start(name: Host.current().localizedName ?? "Mac")
            try Task.checkCancellation()
            phase = .waiting(code)
            if let url = URL(string: code.verificationURIComplete) { NSWorkspace.shared.open(url) }
            var flow = DeviceFlow(code, now: Date())
            var wait = flow.interval
            while true {
                try await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
                let poll = try await client.poll(deviceCode: code.deviceCode)
                try Task.checkCancellation()
                switch flow.next(poll, now: Date()) {
                case let .wait(seconds):
                    wait = seconds
                case let .done(token):
                    store.cloudToken = token.accessToken
                    store.cloudAccount = try? await client.me(token: token.accessToken)
                    phase = .idle
                    NSApp.activate(ignoringOtherApps: true)
                    return
                case let .fail(text):
                    message = text
                    phase = .idle
                    return
                }
            }
        } catch is CancellationError {
        } catch {
            guard !Task.isCancelled else { return }
            message = error.localizedDescription
            phase = .idle
        }
    }
}

private struct AboutView: View {
    @ObservedObject var store: SettingsStore
    @ObservedObject var updater: Updater

    var body: some View {
        VStack(spacing: 14) {
            Spacer(minLength: 0)
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 96, height: 96)
            Text("Amazshot").font(.system(size: 26, weight: .heavy))
            Text(verbatim: "Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev")")
                .font(.system(.body, design: .monospaced)).foregroundColor(.secondary)
            Text("Capture, annotate and share screenshots from the menu bar.\nFree and open source.")
                .multilineTextAlignment(.center).foregroundColor(.secondary)
            Link("github.com/djalmaaraujo/amaz-shot", destination: URL(string: "https://github.com/djalmaaraujo/amaz-shot")!)
            Spacer(minLength: 0)
            Form {
                Section("Updates") {
                    Toggle("Check for updates automatically", isOn: $store.settings.checkForUpdates)
                    Toggle("Install updates automatically", isOn: $store.settings.installUpdatesAutomatically)
                        .disabled(!store.settings.checkForUpdates)
                    HStack {
                        status
                        Spacer()
                        actions
                    }
                }
            }
            .formStyle(.grouped)
            .frame(height: 170)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private var status: some View {
        switch updater.phase {
        case .checking: progress("Checking…")
        case .downloading: progress("Downloading…")
        case .installing: progress("Installing…")
        case .idle:
            if let update = updater.available {
                Label("Amazshot \(update.version.description) is available", systemImage: "arrow.down.circle.fill").foregroundColor(Theme.cyan)
            } else if let message = updater.message {
                Text(verbatim: message).font(.caption).foregroundColor(.secondary).lineLimit(2)
            }
        }
    }

    @ViewBuilder private var actions: some View {
        if let update = updater.available {
            Button(updater.canInstall ? "Update to \(update.version.description)" : "Open Release Page") { updater.install() }
                .buttonStyle(.borderedProminent)
                .disabled(updater.phase != .idle)
        } else {
            Button("Check for Updates") { updater.check(manual: true) }
                .disabled(updater.phase != .idle)
        }
    }

    private func progress(_ text: String) -> some View {
        HStack(spacing: 6) {
            ProgressView().controlSize(.small)
            Text(text).foregroundColor(.secondary)
        }
    }
}
