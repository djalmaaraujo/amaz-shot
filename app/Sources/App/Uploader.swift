import Foundation

protocol ImageUploader {
    func upload(_ data: Data, contentType: String) async throws -> URL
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

    func upload(_ data: Data, contentType: String = "image/png") async throws -> URL {
        let key = Filename.uploadKey(prefix: config.pathPrefix, date: Date(), random: Filename.randomID())
        try await put(data, key: key, contentType: contentType)
        guard let url = config.publicURL(key: key) else { throw UploadError.badURL }
        return url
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
    let retention: CloudRetention
    let linkKind: CloudLinkKind

    static func current() throws -> CloudUploader {
        let store = SettingsStore.shared
        let token = store.cloudToken
        guard !token.isEmpty else { throw UploadError.notConfigured }
        return CloudUploader(client: CloudClient(), token: token, retention: store.settings.cloudRetention, linkKind: store.settings.cloudLinkKind)
    }

    func upload(_ data: Data, contentType: String = "image/png") async throws -> URL {
        let image = try await client.upload(data, contentType: contentType, token: token, retention: retention)
        if let credits = image.credits { await MainActor.run { SettingsStore.shared.updateCloudCredits(credits) } }
        guard let link = image.link(linkKind) else { throw CloudError.badResponse }
        return link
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

    func me(token: String) async throws -> CloudAccount {
        let (status, data) = try await send(api.meRequest(token: token))
        return try CloudAPI.decode(CloudAccount.self, status: status, data: data)
    }

    func upload(_ body: Data, contentType: String, token: String, retention: CloudRetention) async throws -> CloudImage {
        let request = api.uploadRequest(token: token, retention: retention, contentType: contentType)
        let (data, response) = try await session.upload(for: request, from: body)
        return try CloudAPI.decode(CloudImage.self, status: (response as? HTTPURLResponse)?.statusCode ?? 0, data: data)
    }

    private func send(_ request: URLRequest) async throws -> (Int, Data) {
        let (data, response) = try await session.data(for: request)
        return ((response as? HTTPURLResponse)?.statusCode ?? 0, data)
    }
}
