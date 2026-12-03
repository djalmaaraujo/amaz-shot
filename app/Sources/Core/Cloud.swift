import Foundation

enum UploadDestination: String, Codable, CaseIterable {
    case cloud, s3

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
    static let defaultLinkLimit = 100

    var username: String?
    var email: String
    var passActive: Bool
    var renews: Bool
    var renewalPriceCents: Int?
    var launcherPerk: Bool
    var passExpiresAt: String?
    var graceEndsAt: String?
    var activeLinks: Int
    var linkLimit: Int

    private enum CodingKeys: String, CodingKey {
        case username, email, passActive = "pass_active", renews, renewalPriceCents = "renewal_price_cents", launcherPerk = "launcher_perk", passExpiresAt = "pass_expires_at", graceEndsAt = "grace_ends_at"
        case activeLinks = "active_links", linkLimit = "link_limit"
    }

    init(username: String?, email: String = "", passActive: Bool = false, renews: Bool = false, renewalPriceCents: Int? = nil, launcherPerk: Bool = false, passExpiresAt: String? = nil, graceEndsAt: String? = nil,
         activeLinks: Int = 0, linkLimit: Int = CloudAccount.defaultLinkLimit) {
        self.username = username
        self.email = email
        self.passActive = passActive
        self.renews = renews
        self.renewalPriceCents = renewalPriceCents
        self.launcherPerk = launcherPerk
        self.passExpiresAt = passExpiresAt
        self.graceEndsAt = graceEndsAt
        self.activeLinks = activeLinks
        self.linkLimit = linkLimit
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let name = ((try? c.decodeIfPresent(String.self, forKey: .username)) ?? "").trimmed
        username = name.isEmpty ? nil : name
        email = (try? c.decodeIfPresent(String.self, forKey: .email)) ?? ""
        passActive = (try? c.decodeIfPresent(Bool.self, forKey: .passActive)) ?? false
        renews = (try? c.decodeIfPresent(Bool.self, forKey: .renews)) ?? false
        renewalPriceCents = (try? c.decodeIfPresent(Int.self, forKey: .renewalPriceCents)).flatMap { $0 > 0 ? $0 : nil }
        launcherPerk = (try? c.decodeIfPresent(Bool.self, forKey: .launcherPerk)) ?? false
        passExpiresAt = (try? c.decodeIfPresent(String.self, forKey: .passExpiresAt))
        graceEndsAt = (try? c.decodeIfPresent(String.self, forKey: .graceEndsAt))
        activeLinks = max((try? c.decodeIfPresent(Int.self, forKey: .activeLinks)) ?? 0, 0)
        let limit = (try? c.decodeIfPresent(Int.self, forKey: .linkLimit)) ?? Self.defaultLinkLimit
        linkLimit = limit > 0 ? limit : Self.defaultLinkLimit
    }

    var passExpiresDate: Date? { passExpiresAt.flatMap(CloudDate.parse) }
    var graceEndsDate: Date? { graceEndsAt.flatMap(CloudDate.parse) }
}

struct CloudReplaced: Decodable, Equatable {
    let id: String
    let url: String
}

struct CloudImage: Decodable, Equatable {
    let id: String
    let url: String
    let imageURL: String
    let activeLinks: Int?
    let linkLimit: Int?
    let replaced: CloudReplaced?

    private enum CodingKeys: String, CodingKey {
        case id, url, imageURL = "image_url", activeLinks = "active_links", linkLimit = "link_limit", replaced
    }

    func link(_ kind: CloudLinkKind) -> URL? {
        URL(string: kind == .image ? imageURL : url)
    }
}

struct CloudLink: Decodable, Equatable, Identifiable {
    let id: String
    let url: String
    let imageURL: String
    let createdAt: String
    var disabled: Bool
    let bytes: Int

    private enum CodingKeys: String, CodingKey {
        case id, url, imageURL = "image_url", createdAt = "created_at", disabled, bytes
    }

    init(id: String, url: String, imageURL: String, createdAt: String, disabled: Bool = false, bytes: Int = 0) {
        self.id = id
        self.url = url
        self.imageURL = imageURL
        self.createdAt = createdAt
        self.disabled = disabled
        self.bytes = bytes
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        url = try c.decode(String.self, forKey: .url)
        imageURL = (try? c.decodeIfPresent(String.self, forKey: .imageURL)) ?? ""
        createdAt = (try? c.decodeIfPresent(String.self, forKey: .createdAt)) ?? ""
        disabled = (try? c.decodeIfPresent(Bool.self, forKey: .disabled)) ?? false
        bytes = (try? c.decodeIfPresent(Int.self, forKey: .bytes)) ?? 0
    }

    var createdDate: Date? { CloudDate.parse(createdAt) }
}

struct CloudLinkPage: Decodable, Equatable {
    let images: [CloudLink]
    let next: String?
}

struct CloudLinkState: Decodable, Equatable {
    let id: String
    let disabled: Bool
}

struct CloudActivation: Decodable, Equatable {
    let activationID: String
    let expiresIn: Int

    private enum CodingKeys: String, CodingKey {
        case activationID = "activation_id", expiresIn = "expires_in"
    }
}

struct CloudActivationResult: Decodable, Equatable {
    let apiToken: String
    let me: CloudAccount

    private enum CodingKeys: String, CodingKey {
        case apiToken = "api_token", me
    }
}

struct CloudWebSession: Decodable, Equatable {
    let url: String
}

enum CloudDate {
    static func parse(_ text: String) -> Date? {
        let plain = ISO8601DateFormatter()
        if let date = plain.date(from: text) { return date }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: text)
    }

    static func day(_ date: Date, timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "d MMM yyyy"
        return formatter.string(from: date)
    }

    static func long(_ date: Date, timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "MMMM d, yyyy"
        return formatter.string(from: date)
    }
}

enum CloudSession {
    static let signedOutNotice = "Amazshot Cloud was activated on another computer. Amazshot keeps working here — capture, edit, copy, save and S3 uploads are unchanged. Activate again to upload to Amazshot Cloud from this computer."
    static let uploadSignedOut = "Not uploaded — Amazshot Cloud is signed out on this computer. Everything else still works."
    static let activationWarning = "Activating here signs out any other computer."
    static let checkInterval: TimeInterval = 600

    static func signsOut(_ error: Error) -> Bool {
        if case CloudError.unauthorized = error { return true }
        return false
    }

    static func signsOut(status: Int) -> Bool { status == 401 }

    static func shouldCheck(lastCheck: Date?, now: Date, interval: TimeInterval = checkInterval) -> Bool {
        guard let lastCheck, lastCheck <= now else { return true }
        return now.timeIntervalSince(lastCheck) >= interval
    }

    static func bearerToken(_ request: URLRequest) -> String? {
        guard let value = request.value(forHTTPHeaderField: "Authorization"), value.hasPrefix("Bearer ") else { return nil }
        let token = String(value.dropFirst("Bearer ".count))
        return token.isEmpty ? nil : token
    }
}

enum CloudError: LocalizedError, Equatable {
    case unauthorized(String)
    case badRequest(String)
    case noPass(String)
    case noUsername(String)
    case notFound(String)
    case conflict(String)
    case tooLarge(String)
    case unsupportedType(String)
    case server(Int, String)
    case badResponse

    var errorDescription: String? {
        switch self {
        case let .unauthorized(m): return m.isEmpty ? CloudSession.signedOutNotice : m
        case let .badRequest(m): return m.isEmpty ? "Amazshot Cloud turned this request down." : m
        case let .noPass(m): return m.isEmpty ? "Your Amazshot Cloud pass is not active." : m
        case let .noUsername(m): return m.isEmpty ? "Pick your link address in Settings → Cloud first." : m
        case let .notFound(m): return m.isEmpty ? "That link no longer exists." : m
        case let .conflict(m): return m.isEmpty ? "That's already taken." : m
        case let .tooLarge(m): return m.isEmpty ? "The image is over 10 MB." : m
        case let .unsupportedType(m): return m.isEmpty ? "Amazshot Cloud takes PNG, JPEG, GIF and WebP images." : m
        case let .server(code, m): return m.isEmpty ? "Amazshot Cloud answered HTTP \(code)." : m
        case .badResponse: return "Amazshot Cloud sent a reply the app couldn't read."
        }
    }

    static func from(status: Int, data: Data) -> CloudError {
        let message = CloudAPI.errorMessage(data) ?? ""
        switch status {
        case 400: return .badRequest(message)
        case 401: return .unauthorized(message)
        case 402: return .noPass(message)
        case 403: return .noUsername(message)
        case 404: return .notFound(message)
        case 409: return .conflict(message)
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
    static let billingURL = URL(string: "\(defaultDashboard)/billing")!
    static let overrideKey = "cloudAPIBase"
    static let pageSize = 50

    let base: URL

    init(override: String? = nil) {
        let raw = override?.trimmed ?? ""
        var text = raw.isEmpty ? Self.defaultBase : raw
        while text.hasSuffix("/") { text.removeLast() }
        base = URL(string: text) ?? URL(string: Self.defaultBase)!
    }

    func startRequest(name: String) -> URLRequest {
        request("POST", "v1/device/start", json: ["name": name])
    }

    func tokenRequest(deviceCode: String) -> URLRequest {
        request("POST", "v1/device/token", json: ["device_code": deviceCode])
    }

    func activationStartRequest(email: String, deviceName: String, challenge: String) -> URLRequest {
        request("POST", "v1/activation/start", json: ["email": email, "device_name": deviceName, "challenge": challenge])
    }

    func activationCompleteRequest(activationID: String, verifier: String, token: String? = nil, code: String? = nil) -> URLRequest {
        var body = ["activation_id": activationID, "verifier": verifier]
        if let token { body["token"] = token }
        if let code { body["code"] = code }
        return request("POST", "v1/activation/complete", json: body)
    }

    func pricingRequest() -> URLRequest {
        request("GET", "v1/pricing", timeout: 15)
    }

    func meRequest(token: String) -> URLRequest {
        request("GET", "v1/me", token: token)
    }

    func usernameRequest(token: String, username: String) -> URLRequest {
        request("POST", "v1/me/username", token: token, json: ["username": username])
    }

    func renewalRequest(token: String, renews: Bool) -> URLRequest {
        var request = request("POST", "v1/me/renewal", token: token)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data("{\"renews\":\(renews)}".utf8)
        return request
    }

    func webSessionRequest(token: String, next: String) -> URLRequest {
        request("POST", "v1/web-session", token: token, json: ["next": next])
    }

    func uploadRequest(token: String, contentType: String) -> URLRequest {
        var request = request("POST", "v1/images", token: token, timeout: 120)
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        return request
    }

    func linksRequest(token: String, limit: Int = CloudAPI.pageSize, before: String? = nil) -> URLRequest {
        var query = [URLQueryItem(name: "limit", value: String(limit))]
        if let before { query.append(URLQueryItem(name: "before", value: before)) }
        return request("GET", "v1/images", token: token, query: query)
    }

    func linkStateRequest(token: String, id: String, disabled: Bool) -> URLRequest {
        request("POST", "v1/images/\(Self.pathSegment(id))/\(disabled ? "disable" : "enable")", token: token)
    }

    func deleteLinkRequest(token: String, id: String) -> URLRequest {
        request("DELETE", "v1/images/\(Self.pathSegment(id))", token: token)
    }

    private func request(_ method: String, _ path: String, token: String? = nil, query: [URLQueryItem] = [],
                         json: [String: String]? = nil, timeout: TimeInterval = 30) -> URLRequest {
        var components = URLComponents(string: base.absoluteString + "/" + path)!
        if !query.isEmpty { components.queryItems = query }
        var request = URLRequest(url: components.url!, timeoutInterval: timeout)
        request.httpMethod = method
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let json {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try? JSONSerialization.data(withJSONObject: json, options: [.sortedKeys])
        }
        return request
    }

    private static func pathSegment(_ id: String) -> String {
        id.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-_"))) ?? id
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

    static func check(status: Int, data: Data) throws {
        guard (200..<300).contains(status) else { throw CloudError.from(status: status, data: data) }
    }
}
