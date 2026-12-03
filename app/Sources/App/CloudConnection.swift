import AppKit
import Network

@MainActor
final class CloudConnection: ObservableObject {
    static let shared = CloudConnection()
    private let network = NWPathMonitor()
    private var online = true

    struct EmailActivation: Equatable {
        let id: String
        let email: String
        let sentAt: Date
    }

    enum Phase: Equatable {
        case idle, starting
        case waiting(CloudDeviceCode)
        case sendingEmail
        case checkEmail(EmailActivation)
        case completing(EmailActivation)
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var message: String?
    @Published private(set) var usernameError: String?
    @Published private(set) var savingUsername = false
    @Published private(set) var waitingForPayment = false
    @Published private(set) var savingRenewal = false
    @Published var celebrating = false
    @Published var useDeviceCode = false
    private static let signedOutKey = "cloudSignedOutElsewhere"
    @Published private(set) var signedOutElsewhere = UserDefaults.standard.bool(forKey: CloudConnection.signedOutKey) {
        didSet { UserDefaults.standard.set(signedOutElsewhere, forKey: Self.signedOutKey) }
    }

    private var task: Task<Void, Never>?
    private var watchTask: Task<Void, Never>?
    private var pkce: CloudPKCE?
    private var fetchedAt: Date?
    private var store: SettingsStore { .shared }

    var pendingActivation: EmailActivation? {
        switch phase {
        case let .checkEmail(activation), let .completing(activation): return activation
        default: return nil
        }
    }

    func sendEmail(_ text: String) {
        guard let email = CloudActivationInput.email(text) else {
            message = "Enter a valid email address."
            return
        }
        task?.cancel()
        message = nil
        phase = .sendingEmail
        let pkce = CloudPKCE.random()
        task = Task {
            do {
                let activation = try await CloudClient().startActivation(email: email, deviceName: Host.current().localizedName ?? "Mac", challenge: pkce.challenge)
                try Task.checkCancellation()
                self.pkce = pkce
                phase = .checkEmail(EmailActivation(id: activation.activationID, email: email, sentAt: Date()))
            } catch is CancellationError {
            } catch {
                guard !Task.isCancelled else { return }
                message = error.localizedDescription
                phase = .idle
            }
        }
    }

    func resend() {
        guard let pending = pendingActivation else { return }
        sendEmail(pending.email)
    }

    func useDifferentEmail() {
        task?.cancel()
        pkce = nil
        message = nil
        phase = .idle
    }

    func complete(code text: String) {
        guard let code = CloudActivationInput.code(text) else {
            message = "Enter the 6-digit code from the email."
            return
        }
        guard let pending = pendingActivation else { return }
        complete(pending, token: nil, code: code)
    }

    func handleActivationLink(id: String, token: String) {
        SettingsWindowController.shared.show(tab: .cloud)
        guard let pending = pendingActivation, pending.id == id else {
            message = "This link was requested from another computer. Ask for a new email here."
            return
        }
        complete(pending, token: token, code: nil)
    }

    private func complete(_ pending: EmailActivation, token: String?, code: String?) {
        guard let pkce else { return }
        task?.cancel()
        message = nil
        phase = .completing(pending)
        task = Task {
            do {
                let result = try await CloudClient().completeActivation(id: pending.id, verifier: pkce.verifier, token: token, code: code)
                try Task.checkCancellation()
                linked(token: result.apiToken, account: result.me)
            } catch is CancellationError {
            } catch {
                guard !Task.isCancelled else { return }
                message = error.localizedDescription
                phase = .checkEmail(pending)
            }
        }
    }

    private func linked(token: String, account: CloudAccount?) {
        signedOutElsewhere = false
        store.cloudToken = token
        store.cloudAccount = account
        if !store.settings.s3.isComplete { store.settings.uploadDestination = .cloud }
        fetchedAt = account == nil ? nil : Date()
        pkce = nil
        phase = .idle
        useDeviceCode = false
        SettingsWindowController.shared.show(tab: .cloud)
        if account == nil { refresh() }
    }

    func connectWithCode() {
        task?.cancel()
        message = nil
        phase = .starting
        task = Task { await deviceLink() }
    }

    func cancel() {
        task?.cancel()
        task = nil
        pkce = nil
        phase = .idle
    }

    func disconnect() {
        signedOutElsewhere = false
        cancel()
        stopWatchingPayment()
        message = nil
        celebrating = false
        fetchedAt = nil
        store.disconnectCloud()
    }

    func signedOut(token: String) {
        guard !token.isEmpty, store.cloudToken == token else { return }
        cancel()
        stopWatchingPayment()
        celebrating = false
        fetchedAt = nil
        store.disconnectCloud()
        message = nil
        signedOutElsewhere = true
    }

    func startWatchingSession() {
        network.pathUpdateHandler = { path in
            let satisfied = path.status == .satisfied
            Task { @MainActor in
                let cameBack = satisfied && !self.online
                self.online = satisfied
                if cameBack { self.checkSession() }
            }
        }
        network.start(queue: .global(qos: .utility))
        checkSession(force: true)
    }

    func checkSession(force: Bool = false) {
        guard !store.cloudToken.isEmpty, force || CloudSession.shouldCheck(lastCheck: fetchedAt, now: Date()) else { return }
        Task { _ = try? await account(maxAge: 0) }
    }

    func refresh() {
        Task { _ = try? await account(maxAge: 0) }
    }

    func account(maxAge: TimeInterval) async throws -> CloudAccount? {
        let token = store.cloudToken
        guard !token.isEmpty else { return nil }
        if let cached = store.cloudAccount, let fetchedAt, Date().timeIntervalSince(fetchedAt) < maxAge { return cached }
        do {
            let account = try await CloudClient().me(token: token)
            store.cloudAccount = account
            if !CloudLimits.isNearLimit(account) { store.cloudNearLimitNoticeShown = false }
            fetchedAt = Date()
            message = nil
            return account
        } catch CloudError.unauthorized {
            signedOut(token: token)
            throw CloudError.unauthorized(CloudSession.signedOutNotice)
        } catch {
            message = error.localizedDescription
            throw error
        }
    }

    func setUsername(_ text: String) {
        let username = CloudActivationInput.username(text)
        guard !username.isEmpty else {
            usernameError = "Type the address you want."
            return
        }
        let token = store.cloudToken
        usernameError = nil
        savingUsername = true
        Task {
            defer { savingUsername = false }
            do {
                try await CloudClient().setUsername(username, token: token)
                _ = try? await account(maxAge: 0)
            } catch CloudError.conflict {
                usernameError = "\(username).amazshot.cloud is taken. Try another."
            } catch let CloudError.badRequest(text) {
                usernameError = text.isEmpty ? "Use letters, numbers and hyphens." : text
            } catch {
                usernameError = error.localizedDescription
            }
        }
    }

    func setRenewal(_ renews: Bool) {
        let token = store.cloudToken
        savingRenewal = true
        Task {
            defer { savingRenewal = false }
            do {
                store.cloudAccount = try await CloudClient().setRenewal(renews, token: token)
                fetchedAt = Date()
                message = nil
            } catch {
                message = error.localizedDescription
            }
        }
    }

    func openWeb(_ next: String) {
        let token = store.cloudToken
        Task {
            let fallback = URL(string: CloudAPI.defaultDashboard + next) ?? store.cloudDashboard
            let url = (try? await CloudClient().webSession(next: next, token: token)) ?? fallback
            NSWorkspace.shared.open(url)
        }
    }

    func subscribe() {
        SettingsWindowController.shared.show(tab: .cloud)
        guard !store.cloudToken.isEmpty else {
            NSWorkspace.shared.open(CloudAPI.billingURL)
            return
        }
        openWeb("/billing")
        watchPayment()
    }

    private func watchPayment() {
        watchTask?.cancel()
        waitingForPayment = true
        celebrating = false
        let deadline = Date().addingTimeInterval(15 * 60)
        watchTask = Task {
            defer { waitingForPayment = false }
            while Date() < deadline, !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                guard !Task.isCancelled else { return }
                if let account = try? await account(maxAge: 0), account.passActive {
                    celebrating = true
                    return
                }
            }
        }
    }

    func stopWatchingPayment() {
        watchTask?.cancel()
        watchTask = nil
        waitingForPayment = false
    }

    private func deviceLink() async {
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
                    linked(token: token.accessToken, account: try? await client.me(token: token.accessToken))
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
