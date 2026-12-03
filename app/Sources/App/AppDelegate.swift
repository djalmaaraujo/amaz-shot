import AppKit
import Combine

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private let capture = CaptureController()
    private var cancellables = Set<AnyCancellable>()
    private let updateDot = NSView()
    private var pricingTimer: Timer?

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSAppleEventManager.shared().setEventHandler(
            self, andSelector: #selector(handleURL(_:reply:)),
            forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL)
        )
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = MainMenu.build()
        setUpStatusItem()
        HotKeyCenter.shared.onTrigger = { [weak self] action in self?.capture.perform(action) }
        let failed = HotKeyCenter.shared.apply(SettingsStore.shared.settings.shortcuts)
        Outputs.shared.openUploadSettings = {
            SettingsWindowController.shared.show(tab: SettingsStore.shared.settings.uploadDestination == .cloud ? .cloud : .upload)
        }
        NSApp.servicesProvider = FinderService.shared
        SettingsStore.shared.refreshCloudPricing()
        CloudConnection.shared.startWatchingSession()
        pricingTimer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { _ in
            Task { @MainActor in SettingsStore.shared.refreshCloudPricing() }
        }
        NSUpdateDynamicServices()
        SettingsStore.shared.$settings
            .map(\.shortcuts)
            .removeDuplicates()
            .dropFirst()
            .sink { HotKeyCenter.shared.apply($0) }
            .store(in: &cancellables)
        Updater.shared.$available
            .map { $0 != nil }
            .removeDuplicates()
            .sink { [weak self] in self?.showUpdateMarker($0) }
            .store(in: &cancellables)
        Updater.shared.start()
        PermissionSetup.shared.onCapture = { [weak self] in self?.capture.perform(.area) }
        PermissionSetup.shared.showOnLaunch()
        if !failed.isEmpty {
            HUD.show("Some shortcuts are taken by another app — change them in Settings", symbol: "exclamationmark.triangle.fill", duration: 4)
        } else if PermissionSetup.isGranted, !UserDefaults.standard.bool(forKey: "welcomed") {
            UserDefaults.standard.set(true, forKey: "welcomed")
            let area = SettingsStore.shared.settings.shortcuts[.area]?.displayString ?? ""
            HUD.show("Amazshot lives in your menu bar  ·  \(area) to capture", symbol: "camera.viewfinder", duration: 4)
        }
    }

    @objc private func handleURL(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
        guard let string = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue,
              let url = URL(string: string), let command = URLCommand.parse(url) else { return }
        switch command {
        case let .capture(action): capture.perform(action)
        case let .delayed(seconds): capture.delayed(seconds: seconds)
        case .openClipboard: capture.openClipboard()
        case .settings: SettingsWindowController.shared.show()
        case .setup: PermissionSetup.shared.show()
        case .checkForUpdates: Updater.shared.check(manual: true)
        case let .cloudActivate(id, token): CloudConnection.shared.handleActivationLink(id: id, token: token)
        case let .agent(request): AgentService(capture: capture).handle(request)
        }
    }

    private func setUpStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = Self.menubarImage()
            button.toolTip = "Amazshot"
            updateDot.wantsLayer = true
            updateDot.layer?.backgroundColor = Theme.nsCyan.cgColor
            updateDot.layer?.cornerRadius = 3.5
            updateDot.isHidden = true
            updateDot.translatesAutoresizingMaskIntoConstraints = false
            button.addSubview(updateDot)
            NSLayoutConstraint.activate([
                updateDot.widthAnchor.constraint(equalToConstant: 7),
                updateDot.heightAnchor.constraint(equalToConstant: 7),
                updateDot.trailingAnchor.constraint(equalTo: button.trailingAnchor, constant: -1),
                updateDot.topAnchor.constraint(equalTo: button.topAnchor, constant: 3),
            ])
        }
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
    }

    private func showUpdateMarker(_ visible: Bool) {
        updateDot.isHidden = !visible
        statusItem.button?.toolTip = visible ? "Amazshot · update available" : "Amazshot"
    }

    static func menubarImage() -> NSImage {
        if let url = Bundle.main.url(forResource: "menubar-mark", withExtension: "png"), let image = NSImage(contentsOf: url) {
            let height: CGFloat = 16
            image.size = NSSize(width: height * image.size.width / max(image.size.height, 1), height: height)
            image.isTemplate = true
            return image
        }
        let fallback = NSImage(systemSymbolName: "camera.viewfinder", accessibilityDescription: "Amazshot") ?? NSImage()
        fallback.isTemplate = true
        return fallback
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let shortcuts = SettingsStore.shared.settings.shortcuts
        func item(_ title: String, _ action: Selector, combo: KeyCombo? = nil, symbol: String? = nil) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            if let symbol { item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
            if let combo { Self.applyKeyEquivalent(combo, to: item) }
            return item
        }
        if let update = Updater.shared.available {
            let title = Updater.shared.phase == .idle ? "Update to \(update.version)…" : "Updating to \(update.version)…"
            let row = item(title, #selector(installUpdate), symbol: "arrow.down.circle.fill")
            row.image = row.image?.withSymbolConfiguration(.init(paletteColors: [.white, Theme.nsCyan]))
            row.isEnabled = Updater.shared.phase == .idle
            menu.addItem(row)
            menu.addItem(.separator())
        }
        if !ScreenCapture.hasPermission {
            menu.addItem(item("Allow Screen Recording…", #selector(openSetup), symbol: "exclamationmark.triangle.fill"))
            menu.addItem(.separator())
        }
        menu.addItem(item("Capture Area", #selector(captureArea), combo: shortcuts[.area], symbol: "viewfinder"))
        menu.addItem(item("Capture Fullscreen", #selector(captureFullscreen), combo: shortcuts[.fullscreen], symbol: "display"))
        menu.addItem(item("Capture Window", #selector(captureWindow), combo: shortcuts[.window], symbol: "macwindow"))
        menu.addItem(item("Delayed Capture (\(SettingsStore.shared.settings.delaySeconds)s)", #selector(captureDelayed), combo: shortcuts[.delayedArea], symbol: "timer"))
        menu.addItem(item("Repeat Last Area", #selector(repeatArea), combo: shortcuts[.repeatArea], symbol: "arrow.counterclockwise"))
        menu.addItem(.separator())
        menu.addItem(item("Open from Clipboard", #selector(openClipboard), combo: shortcuts[.openClipboard], symbol: "doc.on.clipboard"))
        menu.addItem(item("Upload Last Capture", #selector(uploadLast), combo: shortcuts[.uploadLast], symbol: "icloud.and.arrow.up"))
        menu.addItem(item("Open File…", #selector(openFile), symbol: "folder"))
        menu.addItem(item("Restore Last Capture", #selector(restoreLast), symbol: "clock.arrow.circlepath"))
        if !SettingsStore.shared.cloudToken.isEmpty {
            menu.addItem(item("Cloud Links…", #selector(openCloudLinks), symbol: "link.icloud"))
        }

        let recent = SettingsStore.shared.recentUploads
        if !recent.isEmpty {
            let uploads = NSMenuItem(title: "Recent Uploads", action: nil, keyEquivalent: "")
            uploads.image = NSImage(systemSymbolName: "icloud", accessibilityDescription: nil)
            let sub = NSMenu()
            for link in recent {
                let row = NSMenuItem(title: link.replacingOccurrences(of: "https://", with: ""), action: #selector(copyRecent(_:)), keyEquivalent: "")
                row.target = self
                row.representedObject = link
                row.toolTip = "Copy link"
                sub.addItem(row)
            }
            sub.addItem(.separator())
            let clear = NSMenuItem(title: "Clear", action: #selector(clearRecent), keyEquivalent: "")
            clear.target = self
            sub.addItem(clear)
            uploads.submenu = sub
            menu.addItem(uploads)
        }

        menu.addItem(.separator())
        let agents = NSMenuItem(title: "Command Line & AI Agents", action: nil, keyEquivalent: "")
        agents.image = NSImage(systemSymbolName: "terminal", accessibilityDescription: nil)
        let agentMenu = NSMenu()
        if let path = AgentSetup.installedCommandPath {
            let installed = NSMenuItem(title: "amazshot command installed", action: nil, keyEquivalent: "")
            installed.toolTip = path
            installed.state = .on
            installed.isEnabled = false
            agentMenu.addItem(installed)
        } else {
            agentMenu.addItem(item("Install Command Line Tool…", #selector(installCommandLineTool)))
        }
        agentMenu.addItem(item("Install Skill for AI Agents", #selector(installAgentSkill)))
        agentMenu.addItem(item("Copy Agent Setup Command", #selector(copyAgentCommand)))
        agents.submenu = agentMenu
        menu.addItem(agents)
        menu.addItem(item("Check for Updates…", #selector(checkForUpdates), symbol: "arrow.triangle.2.circlepath"))
        let settings = item("Settings…", #selector(openSettings), symbol: "gearshape")
        settings.keyEquivalent = ","
        menu.addItem(settings)
        let quit = item("Quit Amazshot", #selector(quit), symbol: "power")
        quit.keyEquivalent = "q"
        menu.addItem(quit)
    }

    static func applyKeyEquivalent(_ combo: KeyCombo, to item: NSMenuItem) {
        let name = KeyCombo.keyName(combo.keyCode)
        guard name.count == 1 else { return }
        item.keyEquivalent = name.lowercased()
        var mask: NSEvent.ModifierFlags = []
        if combo.modifiers & KeyCombo.command != 0 { mask.insert(.command) }
        if combo.modifiers & KeyCombo.shift != 0 { mask.insert(.shift) }
        if combo.modifiers & KeyCombo.option != 0 { mask.insert(.option) }
        if combo.modifiers & KeyCombo.control != 0 { mask.insert(.control) }
        item.keyEquivalentModifierMask = mask
    }

    @objc private func captureArea() { later { $0.capture.perform(.area) } }
    @objc private func captureFullscreen() { later { $0.capture.perform(.fullscreen) } }
    @objc private func captureWindow() { later { $0.capture.perform(.window) } }
    @objc private func captureDelayed() { capture.perform(.delayedArea) }
    @objc private func repeatArea() { later { $0.capture.perform(.repeatArea) } }
    @objc private func openClipboard() { capture.openClipboard() }
    @objc private func uploadLast() { capture.uploadLast() }
    @objc private func openFile() { capture.openFile() }
    @objc private func restoreLast() { capture.restoreLast() }
    @objc private func openSettings() { SettingsWindowController.shared.show() }
    @objc private func openCloudLinks() { CloudLinksWindowController.shared.show() }
    @objc private func openSetup() { PermissionSetup.shared.show() }
    @objc private func installUpdate() { Updater.shared.install() }
    @objc private func checkForUpdates() { Updater.shared.check(manual: true) }
    @objc private func installCommandLineTool() { AgentSetup.installCommandLineTool() }
    @objc private func installAgentSkill() { AgentSetup.installSkill() }
    @objc private func copyAgentCommand() { AgentSetup.copyAgentCommand() }
    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func copyRecent(_ sender: NSMenuItem) {
        guard let link = sender.representedObject as? String else { return }
        ImageOutput.copyText(link)
        HUD.show("Link copied", symbol: "link")
    }

    @objc private func clearRecent() { SettingsStore.shared.clearRecentUploads() }

    private func later(_ run: @escaping (AppDelegate) -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self else { return }
            run(self)
        }
    }
}

enum MainMenu {
    static func build() -> NSMenu {
        let main = NSMenu()

        let app = NSMenu(title: "Amazshot")
        app.addItem(withTitle: "Settings…", action: #selector(AppDelegate.openSettingsFromMenu), keyEquivalent: ",")
        app.addItem(.separator())
        app.addItem(withTitle: "Hide Amazshot", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: "Quit Amazshot", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        add(app, to: main)

        let file = NSMenu(title: "File")
        file.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        file.addItem(withTitle: "Save", action: #selector(EditorWindow.saveDocument(_:)), keyEquivalent: "s")
        let saveAs = file.addItem(withTitle: "Save As…", action: #selector(EditorWindow.saveDocumentAs(_:)), keyEquivalent: "S")
        saveAs.keyEquivalentModifierMask = [.command, .shift]
        add(file, to: main)

        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        add(edit, to: main)

        let image = NSMenu(title: "Image")
        image.addItem(withTitle: "Pin to Screen", action: #selector(EditorWindow.pinImage(_:)), keyEquivalent: "p")
        image.addItem(withTitle: "Upload", action: #selector(EditorWindow.uploadImage(_:)), keyEquivalent: "u")
        image.addItem(.separator())
        image.addItem(withTitle: "Zoom In", action: #selector(EditorWindow.zoomInImage(_:)), keyEquivalent: "=")
        image.addItem(withTitle: "Zoom Out", action: #selector(EditorWindow.zoomOutImage(_:)), keyEquivalent: "-")
        image.addItem(withTitle: "Zoom to Fit", action: #selector(EditorWindow.zoomToFit(_:)), keyEquivalent: "0")
        image.addItem(withTitle: "Actual Size", action: #selector(EditorWindow.zoomToActualSize(_:)), keyEquivalent: "1")
        add(image, to: main)

        return main
    }

    private static func add(_ menu: NSMenu, to main: NSMenu) {
        let item = NSMenuItem(title: menu.title, action: nil, keyEquivalent: "")
        item.submenu = menu
        main.addItem(item)
    }
}

extension AppDelegate {
    @objc func openSettingsFromMenu() { SettingsWindowController.shared.show() }
}
