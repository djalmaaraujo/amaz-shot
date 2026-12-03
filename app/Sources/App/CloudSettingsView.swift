import AppKit
import SwiftUI

struct CloudSettings: View {
    @ObservedObject var store: SettingsStore
    @ObservedObject var connection: CloudConnection

    var body: some View {
        Form {
            if case let .waiting(code) = connection.phase {
                DeviceCodeWaiting(code: code, connection: connection)
            } else if store.cloudToken.isEmpty {
                if connection.signedOutElsewhere { SignedOutNotice() }
                CloudIntro(store: store)
                if let pending = connection.pendingActivation {
                    CheckEmail(pending: pending, connection: connection)
                } else if connection.useDeviceCode {
                    DeviceCodeStart(connection: connection)
                } else {
                    GetCloud(connection: connection)
                }
            } else {
                CloudLinked(store: store, connection: connection)
            }
        }
        .formStyle(.grouped)
        .onAppear {
            store.refreshCloudPricing()
            connection.checkSession()
        }
    }
}

struct CloudUploadSummary: View {
    @ObservedObject var store: SettingsStore
    let openCloudTab: () -> Void

    var body: some View {
        Section {
            HStack {
                if store.cloudToken.isEmpty {
                    Image(systemName: "exclamationmark.circle").foregroundColor(.orange)
                    Text("Amazshot Cloud isn't set up on this computer yet.")
                } else {
                    Image(systemName: "checkmark.circle.fill").foregroundColor(.green)
                    Text(verbatim: store.cloudAccount?.username.map { "Uploading to \($0).amazshot.cloud" } ?? "Connected to Amazshot Cloud")
                }
                Spacer()
                Button(store.cloudToken.isEmpty ? "Set up in the Cloud tab" : "Open the Cloud tab", action: openCloudTab)
                    .buttonStyle(.link)
            }
        }
    }
}

private struct SignedOutNotice: View {
    var body: some View {
        Section {
            Label { Text(CloudSession.signedOutNotice).fixedSize(horizontal: false, vertical: true) } icon: {
                Image(systemName: "person.crop.circle.badge.exclamationmark").foregroundColor(.orange)
            }
            .font(.callout)
        }
    }
}

private struct CloudIntro: View {
    @ObservedObject var store: SettingsStore
    private var offer: CloudOffer { store.cloudOffer }
    private var uploadKeys: String {
        store.settings.shortcuts[.uploadLast].map { "\($0.displayString) anywhere, or ⌘U in the editor," } ?? "⌘U in the editor"
    }

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    Image(systemName: "cloud.fill").font(.system(size: 26)).foregroundStyle(Theme.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Amazshot Cloud").font(.title3.weight(.semibold))
                        Text(verbatim: "Press \(uploadKeys) and get a link on your own subdomain, like you.amazshot.cloud.")
                            .font(.callout).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(verbatim: offer.headline).font(.system(size: 26, weight: .heavy)).foregroundStyle(Theme.accent)
                    if let regular = offer.regularPrice {
                        Text(verbatim: regular).strikethrough().foregroundColor(.secondary)
                    }
                }
                Text(verbatim: details).font(.caption).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 4)
        }
    }

    private var details: String {
        ["Billed \(offer.price) \(offer.interval)", offer.note, "\(offer.linkLimit) active links", "turn auto-renew off any time"]
            .compactMap { $0 }.joined(separator: " · ")
    }
}

private struct ErrorLine: View {
    let message: String?

    var body: some View {
        if let message {
            Text(verbatim: message).font(.caption).foregroundColor(.red).fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct GetCloud: View {
    @ObservedObject var connection: CloudConnection
    @State private var email = ""

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                Text("Get Amazshot Cloud").font(.headline)
                Text("Enter your email. We'll send you a link that turns Amazshot Cloud on for this computer.")
                    .font(.callout).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    TextField("Email", text: $email, prompt: Text("you@example.com"))
                        .labelsHidden()
                        .multilineTextAlignment(.leading)
                        .textFieldStyle(.roundedBorder)
                        .textContentType(.emailAddress)
                        .onSubmit(send)
                    Button(connection.phase == .sendingEmail ? "Sending…" : "Continue", action: send)
                        .buttonStyle(.borderedProminent)
                        .disabled(connection.phase == .sendingEmail || CloudActivationInput.email(email) == nil)
                }
                Label(CloudSession.activationWarning, systemImage: "info.circle")
                    .font(.caption).foregroundColor(.secondary)
                ErrorLine(message: connection.message)
                Button("Link with a code instead") { connection.useDeviceCode = true }
                    .buttonStyle(.link).font(.caption)
            }
            .padding(.vertical, 4)
        }
    }

    private func send() { connection.sendEmail(email) }
}

private struct CheckEmail: View {
    let pending: CloudConnection.EmailActivation
    @ObservedObject var connection: CloudConnection
    @State private var code = ""

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                Label("Check your email", systemImage: "envelope.badge").font(.title3.weight(.semibold))
                Text("We sent a link to **\(pending.email)**. Open it on this computer and Amazshot finishes by itself.")
                    .font(.callout).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
                Text("Opened it on another device? Type the 6-digit code from the email:")
                    .font(.callout).foregroundColor(.secondary)
                HStack {
                    TextField("Code", text: $code, prompt: Text("123456"))
                        .labelsHidden()
                        .multilineTextAlignment(.leading)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(.title3, design: .monospaced))
                        .frame(width: 130)
                        .onSubmit(activate)
                    Button(completing ? "Activating…" : "Activate", action: activate)
                        .buttonStyle(.borderedProminent)
                        .disabled(completing || CloudActivationInput.code(code) == nil)
                    if completing { ProgressView().controlSize(.small) }
                }
                ErrorLine(message: connection.message)
                HStack(spacing: 16) {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        let ready = CloudActivationInput.canResend(sentAt: pending.sentAt, now: context.date)
                        Button(ready ? "Resend email" : "Resend in \(Int(CloudActivationInput.resendDelay - context.date.timeIntervalSince(pending.sentAt)) + 1)s",
                               action: connection.resend)
                            .disabled(!ready || completing)
                    }
                    Button("Use a different email", action: connection.useDifferentEmail)
                    Spacer()
                }
                .buttonStyle(.link).font(.caption)
            }
            .padding(.vertical, 4)
        }
    }

    private var completing: Bool {
        if case .completing = connection.phase { return true }
        return false
    }

    private func activate() { connection.complete(code: code) }
}

private struct DeviceCodeStart: View {
    @ObservedObject var connection: CloudConnection

    var body: some View {
        Section {
            Text("Link this computer by approving a code in your browser, where you're already signed in to Amazshot Cloud.")
                .font(.callout).foregroundColor(.secondary)
            HStack {
                Button(connection.phase == .starting ? "Connecting…" : "Show a code…", action: connection.connectWithCode)
                    .buttonStyle(.borderedProminent)
                    .disabled(connection.phase == .starting)
                Spacer()
                Button("Use email instead") { connection.useDeviceCode = false }.buttonStyle(.link).font(.caption)
            }
            ErrorLine(message: connection.message)
        }
    }
}

private struct DeviceCodeWaiting: View {
    let code: CloudDeviceCode
    @ObservedObject var connection: CloudConnection

    var body: some View {
        Section {
            VStack(spacing: 12) {
                Text("Approve this computer in your browser. Check that it shows this code:")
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
}

private struct CloudLinked: View {
    @ObservedObject var store: SettingsStore
    @ObservedObject var connection: CloudConnection
    @State private var username = ""

    var body: some View {
        Group {
            if let account = store.cloudAccount {
                if account.username == nil {
                    pickUsername
                } else {
                    let status = CloudPassStatus(account, now: Date())
                    if account.launcherPerk { LaunchSupporter() }
                    if status.isActive {
                        if connection.celebrating { Celebration(status: status) }
                        active(account, status)
                    } else {
                        OfferCard(offer: store.cloudOffer, waiting: connection.waitingForPayment, status: status, linkLimit: account.linkLimit, subscribe: connection.subscribe)
                    }
                    links
                }
            }
            accountSection
        }
        .onAppear(perform: connection.refresh)
    }

    private var pickUsername: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                Text("Pick your link address").font(.title3.weight(.semibold))
                Text("Your links will start with this address.")
                    .font(.callout).foregroundColor(.secondary)
                HStack(spacing: 4) {
                    TextField("Address", text: $username, prompt: Text("you"))
                        .labelsHidden()
                        .multilineTextAlignment(.trailing)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 180)
                        .onSubmit { connection.setUsername(username) }
                    Text(verbatim: ".amazshot.cloud").foregroundColor(.secondary)
                    Spacer()
                    Button(connection.savingUsername ? "Saving…" : "Save") { connection.setUsername(username) }
                        .buttonStyle(.borderedProminent)
                        .disabled(connection.savingUsername || CloudActivationInput.username(username).isEmpty)
                }
                ErrorLine(message: connection.usernameError)
            }
            .padding(.vertical, 4)
        }
    }

    private func active(_ account: CloudAccount, _ status: CloudPassStatus) -> some View {
        Section("Amazshot Cloud") {
            HStack {
                Image(systemName: "checkmark.seal.fill").foregroundStyle(Theme.accent)
                Text(verbatim: status.title()).fontWeight(.medium)
                Spacer()
                Text(verbatim: CloudLimits.usage(account)).foregroundColor(.secondary).monospacedDigit()
            }
            ProgressView(value: Double(min(account.activeLinks, account.linkLimit)), total: Double(account.linkLimit))
                .tint(CloudLimits.isNearLimit(account) ? .orange : Theme.cyan)
            VStack(alignment: .leading, spacing: 2) {
                Toggle("Renew automatically", isOn: Binding(get: { account.renews }, set: connection.setRenewal))
                    .disabled(connection.savingRenewal)
                if let line = status.renewal(price: CloudOffer.renewalPrice(account, currency: (store.cloudPricing ?? .bundled).currency)) {
                    Text(verbatim: line).font(.caption).foregroundColor(.secondary)
                }
            }
            HStack {
                Button("Manage Links…") { CloudLinksWindowController.shared.show() }
                Button("Manage or cancel…") { connection.openWeb("/billing") }
                Spacer()
                Button("Open Dashboard") { connection.openWeb("/") }
            }
        }
    }

    private var links: some View {
        Section {
            Picker("Copy", selection: $store.settings.cloudLinkKind) {
                ForEach(CloudLinkKind.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            Toggle("Ask before an upload replaces my oldest link", isOn: $store.settings.cloudAskBeforeReplacing)
        } header: {
            Text("Links")
        } footer: {
            Text(verbatim: linkExample).font(.caption).foregroundColor(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var accountSection: some View {
        Section("Account") {
            HStack {
                Image(systemName: "person.crop.circle.fill").foregroundColor(.secondary)
                Text(verbatim: accountLine).lineLimit(1).truncationMode(.middle)
                Spacer()
                Button("Sign out", role: .destructive, action: connection.disconnect)
            }
            ErrorLine(message: connection.message)
        }
    }

    private var accountLine: String {
        guard let account = store.cloudAccount else { return "Connected" }
        let address = account.username.map { "\($0).amazshot.cloud" }
        return [account.email.isEmpty ? nil : account.email, address].compactMap { $0 }.joined(separator: " · ")
    }

    private var linkExample: String {
        let user = store.cloudAccount?.username ?? "you"
        switch store.settings.cloudLinkKind {
        case .page: return "A page that shows the image: \(user).amazshot.cloud/k3x9…"
        case .image: return "The image file itself, for Markdown and chat embeds: \(user).amazshot.cloud/k3x9….png"
        }
    }
}

private struct OfferCard: View {
    let offer: CloudOffer
    let waiting: Bool
    let status: CloudPassStatus
    let linkLimit: Int
    let subscribe: () -> Void

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                if case .grace = status {
                    Label(status.title(), systemImage: "exclamationmark.triangle.fill").foregroundColor(.orange).font(.callout)
                }
                Text("Amazshot Cloud").font(.title3.weight(.semibold))
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(verbatim: offer.headline).font(.system(size: 30, weight: .heavy)).foregroundStyle(Theme.accent)
                    if let regular = offer.regularPrice {
                        Text(verbatim: regular).strikethrough().foregroundColor(.secondary)
                    }
                }
                Text(verbatim: details).font(.callout).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 4) {
                    bullet("\(linkLimit) active links on your own address")
                    bullet("Disable or delete any link")
                    bullet("Turn auto-renew off with one click")
                    bullet("Full refund within 7 days")
                }
                .font(.callout)
                HStack {
                    Button("Subscribe", action: subscribe)
                        .buttonStyle(.borderedProminent)
                        .disabled(waiting)
                    if waiting {
                        ProgressView().controlSize(.small)
                        Text("Waiting for your payment… this updates by itself.").font(.caption).foregroundColor(.secondary)
                    }
                }
            }
            .padding(.vertical, 4)
        }
    }

    private var details: String {
        ["Billed \(offer.price) \(offer.interval)", offer.note, "cancel any time"].compactMap { $0 }.joined(separator: " · ")
    }

    private func bullet(_ text: String) -> some View {
        Label { Text(text) } icon: { Image(systemName: "checkmark").foregroundColor(Theme.cyan) }
    }
}

private struct Celebration: View {
    let status: CloudPassStatus
    @State private var shown = false

    var body: some View {
        Section {
            HStack(spacing: 12) {
                Image(systemName: "party.popper.fill")
                    .font(.system(size: 28))
                    .foregroundStyle(Theme.accent)
                    .scaleEffect(shown ? 1 : 0.3)
                    .rotationEffect(.degrees(shown ? 0 : -30))
                VStack(alignment: .leading, spacing: 2) {
                    Text("You're all set").font(.headline)
                    Text(verbatim: "Your pass is \(status.title().prefix(1).lowercased())\(status.title().dropFirst()).").font(.callout).foregroundColor(.secondary)
                }
                Spacer()
            }
            .padding(.vertical, 4)
            .opacity(shown ? 1 : 0)
            .onAppear { withAnimation(.spring(response: 0.5, dampingFraction: 0.55)) { shown = true } }
        }
    }
}

struct LaunchSupporterBadge: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shine = false

    var body: some View {
        Label("Launch supporter", systemImage: "star.fill")
            .font(.caption.weight(.bold))
            .foregroundColor(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Capsule().fill(Theme.accent))
            .overlay {
                if !reduceMotion {
                    GeometryReader { proxy in
                        LinearGradient(colors: [.clear, .white.opacity(0.45), .clear], startPoint: .leading, endPoint: .trailing)
                            .frame(width: proxy.size.width * 0.4)
                            .offset(x: shine ? proxy.size.width * 1.2 : -proxy.size.width * 0.6)
                    }
                    .clipShape(Capsule())
                    .allowsHitTesting(false)
                }
            }
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 1.6).delay(0.4).repeatForever(autoreverses: false).delay(2.5)) { shine = true }
            }
            .accessibilityLabel("Launch supporter")
    }
}

struct LaunchSupporterNote: View {
    var body: some View {
        Text("Thanks for backing Amazshot at launch — your launch price is locked in.")
            .font(.callout).foregroundColor(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct LaunchSupporter: View {
    var body: some View {
        Section {
            HStack(spacing: 12) {
                LaunchSupporterBadge()
                LaunchSupporterNote()
                Spacer(minLength: 0)
            }
            .padding(.vertical, 2)
        }
    }
}
