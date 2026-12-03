import Foundation

enum UploadDestination: String, Codable, CaseIterable {
    case s3, cloud

    var title: String {
        switch self {
        case .cloud: return "Amazshot Cloud"
        case .s3: return "Your own S3 bucket"
        }
    }
}

enum CloudLinkKind: String, Codable, CaseIterable {
    case page, image

    var title: String {
        switch self {
        case .page: return "Page link"
        case .image: return "Direct image link"
        }
    }
}

enum CloudRetention: String, Codable, CaseIterable {
    case sixMonths = "6m"
    case twelveMonths = "12m"

    var title: String {
        switch self {
        case .sixMonths: return "6 months · 1 credit"
        case .twelveMonths: return "12 months · 2 credits"
        }
    }
}

struct CloudDeviceCode: Decodable, Equatable {
    let deviceCode: String
    let userCode: String
    let verificationURI: String
    let verificationURIComplete: String
    let interval: Int
    let expiresIn: Int

    private enum CodingKeys: String, CodingKey {
        case deviceCode = "device_code", userCode = "user_code", verificationURI = "verification_uri"
        case verificationURIComplete = "verification_uri_complete", interval, expiresIn = "expires_in"
    }
}

struct CloudToken: Decodable, Equatable {
    let accessToken: String
    let username: String

    private enum CodingKeys: String, CodingKey {
        case accessToken = "access_token", username
    }
}

struct CloudAccount: Codable, Equatable {
    var username: String
    var email: String
    var credits: Int
    var dashboard: String

    private enum CodingKeys: String, CodingKey {
        case username, email, credits, dashboard
    }

    init(username: String, email: String = "", credits: Int, dashboard: String = CloudAPI.defaultDashboard) {
        self.username = username
        self.email = email
        self.credits = credits
        self.dashboard = dashboard
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        username = try c.decode(String.self, forKey: .username)
        email = try c.decodeIfPresent(String.self, forKey: .email) ?? ""
        credits = try c.decodeIfPresent(Int.self, forKey: .credits) ?? 0
        dashboard = try c.decodeIfPresent(String.self, forKey: .dashboard) ?? CloudAPI.defaultDashboard
    }
}

struct CloudImage: Decodable, Equatable {
    let id: String
    let url: String
    let imageURL: String
    let expiresAt: String
    let credits: Int?

    private enum CodingKeys: String, CodingKey {
        case id, url, imageURL = "image_url", expiresAt = "expires_at", credits
    }

    func link(_ kind: CloudLinkKind) -> URL? {
        URL(string: kind == .image ? imageURL : url)
    }
}

enum CloudError: LocalizedError, Equatable {
    case unauthorized(String)
    case outOfCredit(String)
    case yearLimit(String)
    case tooLarge(String)
    case unsupportedType(String)
    case server(Int, String)
    case badResponse

    var errorDescription: String? {
        switch self {
        case let .unauthorized(m): return m.isEmpty ? "Amazshot Cloud didn't accept this Mac. Connect your account again in Settings → Upload." : m
        case let .outOfCredit(m): return m.isEmpty ? "Out of credit." : m
        case let .yearLimit(m): return m.isEmpty ? "You've reached the limit of one-year links. Pick 6 months in Settings → Upload." : m
        case let .tooLarge(m): return m.isEmpty ? "The image is over 10 MB." : m
        case let .unsupportedType(m): return m.isEmpty ? "Amazshot Cloud takes PNG, JPEG, GIF and WebP images." : m
        case let .server(code, m): return m.isEmpty ? "Amazshot Cloud answered HTTP \(code)." : m
        case .badResponse: return "Amazshot Cloud sent a reply the app couldn't read."
        }
    }

    static func from(status: Int, data: Data) -> CloudError {
        let message = CloudAPI.errorMessage(data) ?? ""
        switch status {
        case 401: return .unauthorized(message)
        case 402: return .outOfCredit(message)
        case 403: return .yearLimit(message)
        case 413: return .tooLarge(message)
        case 415: return .unsupportedType(message)
        default: return .server(status, message)
        }
    }
}

enum DevicePoll: Equatable {
    case pending
    case slowDown
    case expired
    case denied
    case approved(CloudToken)
    case failed(String)

    static func from(status: Int, data: Data) -> DevicePoll {
        if (200..<300).contains(status) {
            guard let token = try? JSONDecoder().decode(CloudToken.self, from: data) else { return .failed(CloudError.badResponse.localizedDescription) }
            return .approved(token)
        }
        let message = CloudAPI.errorMessage(data) ?? ""
        switch message {
        case "authorization_pending": return .pending
        case "slow_down": return .slowDown
        case "expired_token": return .expired
        case "access_denied": return .denied
        default: return .failed(CloudError.from(status: status, data: data).localizedDescription)
        }
    }
}

struct DeviceFlow: Equatable {
    enum Step: Equatable {
        case wait(TimeInterval)
        case done(CloudToken)
        case fail(String)
    }

    static let expiredMessage = "The code expired. Try connecting again."
    static let deniedMessage = "The request was turned down in the browser."

    private(set) var interval: TimeInterval
    let expiresAt: Date

    init(_ code: CloudDeviceCode, now: Date) {
        interval = TimeInterval(max(code.interval, 1))
        expiresAt = now.addingTimeInterval(TimeInterval(code.expiresIn))
    }

    mutating func next(_ poll: DevicePoll, now: Date) -> Step {
        switch poll {
        case let .approved(token): return .done(token)
        case .expired: return .fail(Self.expiredMessage)
        case .denied: return .fail(Self.deniedMessage)
        case let .failed(message): return .fail(message)
        case .pending, .slowDown:
            if poll == .slowDown { interval += 5 }
            return now.addingTimeInterval(interval) > expiresAt ? .fail(Self.expiredMessage) : .wait(interval)
        }
    }
}

struct CloudAPI {
    static let defaultBase = "https://api.amazshot.cloud"
    static let defaultDashboard = "https://app.amazshot.cloud"
    static let overrideKey = "cloudAPIBase"

    let base: URL

    init(override: String? = nil) {
        let raw = override?.trimmed ?? ""
        var text = raw.isEmpty ? Self.defaultBase : raw
        while text.hasSuffix("/") { text.removeLast() }
        base = URL(string: text) ?? URL(string: Self.defaultBase)!
    }

    func startRequest(name: String) -> URLRequest {
        json("POST", "/v1/device/start", body: ["name": name])
    }

    func tokenRequest(deviceCode: String) -> URLRequest {
        json("POST", "/v1/device/token", body: ["device_code": deviceCode])
    }

    func meRequest(token: String) -> URLRequest {
        var request = URLRequest(url: base.appendingPathComponent("v1/me"), timeoutInterval: 30)
        request.httpMethod = "GET"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        return request
    }

    func uploadRequest(token: String, retention: CloudRetention, contentType: String) -> URLRequest {
        var components = URLComponents(url: base.appendingPathComponent("v1/images"), resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "retention", value: retention.rawValue)]
        var request = URLRequest(url: components.url!, timeoutInterval: 120)
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        return request
    }

    private func json(_ method: String, _ path: String, body: [String: String]) -> URLRequest {
        var request = URLRequest(url: base.appendingPathComponent(String(path.dropFirst())), timeoutInterval: 30)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
        return request
    }

    static func errorMessage(_ data: Data) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return (object["error"] as? String)?.trimmed
    }

    static func decode<T: Decodable>(_ type: T.Type, status: Int, data: Data) throws -> T {
        guard (200..<300).contains(status) else { throw CloudError.from(status: status, data: data) }
        guard let value = try? JSONDecoder().decode(type, from: data) else { throw CloudError.badResponse }
        return value
    }
}
