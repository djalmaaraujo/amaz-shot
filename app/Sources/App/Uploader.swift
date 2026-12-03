import Foundation

struct UploadResult {
    let url: URL
    var replacedURL: String?
    var linkLimit: Int?

    var replacedOldest: Bool { replacedURL != nil }
}

protocol ImageUploader {
    func upload(_ data: Data, contentType: String) async throws -> UploadResult
}

enum Uploader {
    static func current() throws -> ImageUploader {
        switch SettingsStore.shared.settings.uploadDestination {
        case .s3: return try S3Uploader.current()
        case .cloud: return try CloudUploader.current()
        }
    }

    static var notConfiguredMessage: String {
        switch SettingsStore.shared.settings.uploadDestination {
        case .s3: return "Uploads aren't set up yet — add your bucket in Settings"
        case .cloud: return "Connect your Amazshot Cloud account in Settings"
        }
    }
}

enum UploadError: LocalizedError {
    case notConfigured
    case badURL
    case http(Int, String)

    var errorDescription: String? {
        switch self {
        case .notConfigured: return "Uploads aren't set up yet. Open Settings → Upload."
        case .badURL: return "The endpoint or bucket doesn't make a valid URL."
        case let .http(code, message): return message.isEmpty ? "The server answered HTTP \(code)." : "HTTP \(code): \(message)"
        }
    }
}

struct S3Uploader: ImageUploader {
    let config: S3Config
    let secret: String
    var session: URLSession = .shared

    static func current() throws -> S3Uploader {
        let store = SettingsStore.shared
        let config = store.settings.s3
        let secret = store.s3Secret
        guard config.isComplete, !secret.isEmpty else { throw UploadError.notConfigured }
        return S3Uploader(config: config, secret: secret)
    }

    private var signer: S3Signer {
        S3Signer(accessKeyID: config.accessKeyID.trimmed, secretAccessKey: secret, region: config.region.trimmed)
    }

    func upload(_ data: Data, contentType: String = "image/png") async throws -> UploadResult {
        let key = Filename.uploadKey(prefix: config.pathPrefix, date: Date(), random: Filename.randomID())
        try await put(data, key: key, contentType: contentType)
        guard let url = config.publicURL(key: key) else { throw UploadError.badURL }
        return UploadResult(url: url)
    }

    func testConnection() async throws {
        let key = Filename.uploadKey(prefix: config.pathPrefix, date: Date(), random: "connection-test")
        try await put(Data("amazshot".utf8), key: key, contentType: "text/plain", allowACL: false)
        try await send(method: "DELETE", key: key, body: nil, headers: [:])
    }

    private func put(_ data: Data, key: String, contentType: String, allowACL: Bool = true) async throws {
        var headers = ["Content-Type": contentType, "Cache-Control": "public, max-age=31536000, immutable"]
        if allowACL, config.publicReadACL { headers["x-amz-acl"] = "public-read" }
        try await send(method: "PUT", key: key, body: data, headers: headers)
    }

    private func send(method: String, key: String, body: Data?, headers: [String: String]) async throws {
        guard let url = config.objectURL(key: key) else { throw UploadError.badURL }
        let hash = S3Signer.sha256Hex(body ?? Data())
        let signed = signer.signedHeaders(method: method, url: url, headers: headers, payloadHash: hash, date: Date())
        var request = URLRequest(url: url, timeoutInterval: 60)
        request.httpMethod = method
        signed.forEach { request.setValue($0.value, forHTTPHeaderField: $0.key) }
        let (data, response) = try await {
            if let body { return try await session.upload(for: request, from: body) }
            return try await session.data(for: request)
        }()
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw UploadError.http(status, Self.errorMessage(data)) }
    }

    static func errorMessage(_ data: Data) -> String {
        let body = String(data: data, encoding: .utf8) ?? ""
        guard let start = body.range(of: "<Message>"), let end = body.range(of: "</Message>", range: start.upperBound..<body.endIndex) else {
            return String(body.prefix(160))
        }
        return String(body[start.upperBound..<end.lowerBound])
    }
}

struct CloudUploader: ImageUploader {
    let client: CloudClient
    let token: String
    let linkKind: CloudLinkKind

    static func current() throws -> CloudUploader {
        let store = SettingsStore.shared
        let token = store.cloudToken
        guard !token.isEmpty else { throw UploadError.notConfigured }
        return CloudUploader(client: CloudClient(), token: token, linkKind: store.settings.cloudLinkKind)
    }

    func upload(_ data: Data, contentType: String = "image/png") async throws -> UploadResult {
        let image = try await client.upload(data, contentType: contentType, token: token)
        await MainActor.run { SettingsStore.shared.updateCloudUsage(activeLinks: image.activeLinks, linkLimit: image.linkLimit) }
        guard let link = image.link(linkKind) else { throw CloudError.badResponse }
        return UploadResult(url: link, replacedURL: image.replaced?.url, linkLimit: image.linkLimit)
    }
}

struct CloudClient {
    let api = CloudAPI(override: UserDefaults.standard.string(forKey: CloudAPI.overrideKey))
    var session: URLSession = .shared

    func start(name: String) async throws -> CloudDeviceCode {
        let (status, data) = try await send(api.startRequest(name: name))
        return try CloudAPI.decode(CloudDeviceCode.self, status: status, data: data)
    }

    func poll(deviceCode: String) async throws -> DevicePoll {
        let (status, data) = try await send(api.tokenRequest(deviceCode: deviceCode))
        return DevicePoll.from(status: status, data: data)
    }

    func startActivation(email: String, deviceName: String, challenge: String) async throws -> CloudActivation {
        try await decode(CloudActivation.self, api.activationStartRequest(email: email, deviceName: deviceName, challenge: challenge))
    }

    func completeActivation(id: String, verifier: String, token: String? = nil, code: String? = nil) async throws -> CloudActivationResult {
        try await decode(CloudActivationResult.self, api.activationCompleteRequest(activationID: id, verifier: verifier, token: token, code: code))
    }

    func pricing() async throws -> CloudPricing {
        try await decode(CloudPricing.self, api.pricingRequest())
    }

    func me(token: String) async throws -> CloudAccount {
        try await decode(CloudAccount.self, api.meRequest(token: token))
    }

    func setUsername(_ username: String, token: String) async throws {
        let (status, data) = try await send(api.usernameRequest(token: token, username: username))
        try CloudAPI.check(status: status, data: data)
    }

    func setRenewal(_ renews: Bool, token: String) async throws -> CloudAccount {
        try await decode(CloudAccount.self, api.renewalRequest(token: token, renews: renews))
    }

    func webSession(next: String, token: String) async throws -> URL {
        let session = try await decode(CloudWebSession.self, api.webSessionRequest(token: token, next: next))
        guard let url = URL(string: session.url), url.scheme == "https" || url.scheme == "http" else { throw CloudError.badResponse }
        return url
    }

    func links(token: String, before: String? = nil) async throws -> CloudLinkPage {
        try await decode(CloudLinkPage.self, api.linksRequest(token: token, before: before))
    }

    func setLink(_ id: String, disabled: Bool, token: String) async throws -> CloudLinkState {
        try await decode(CloudLinkState.self, api.linkStateRequest(token: token, id: id, disabled: disabled))
    }

    func deleteLink(_ id: String, token: String) async throws {
        let (status, data) = try await send(api.deleteLinkRequest(token: token, id: id))
        try CloudAPI.check(status: status, data: data)
    }

    func upload(_ body: Data, contentType: String, token: String) async throws -> CloudImage {
        let request = api.uploadRequest(token: token, contentType: contentType)
        let (data, response) = try await session.upload(for: request, from: body)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        await signOutIfRevoked(status: status, request: request)
        return try CloudAPI.decode(CloudImage.self, status: status, data: data)
    }

    private func decode<T: Decodable>(_ type: T.Type, _ request: URLRequest) async throws -> T {
        let (status, data) = try await send(request)
        return try CloudAPI.decode(type, status: status, data: data)
    }

    private func send(_ request: URLRequest) async throws -> (Int, Data) {
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        await signOutIfRevoked(status: status, request: request)
        return (status, data)
    }

    private func signOutIfRevoked(status: Int, request: URLRequest) async {
        guard CloudSession.signsOut(status: status), let token = CloudSession.bearerToken(request) else { return }
        await MainActor.run { CloudConnection.shared.signedOut(token: token) }
    }
}
