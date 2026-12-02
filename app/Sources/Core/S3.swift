import CryptoKit
import Foundation

struct S3Config: Codable, Equatable {
    var enabled = false
    var endpoint = ""
    var region = "us-east-1"
    var bucket = ""
    var accessKeyID = ""
    var pathPrefix = "amazshot"
    var publicBaseURL = ""
    var pathStyle = false
    var publicReadACL = false

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = S3Config()
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? d.enabled
        endpoint = try c.decodeIfPresent(String.self, forKey: .endpoint) ?? d.endpoint
        region = try c.decodeIfPresent(String.self, forKey: .region) ?? d.region
        bucket = try c.decodeIfPresent(String.self, forKey: .bucket) ?? d.bucket
        accessKeyID = try c.decodeIfPresent(String.self, forKey: .accessKeyID) ?? d.accessKeyID
        pathPrefix = try c.decodeIfPresent(String.self, forKey: .pathPrefix) ?? d.pathPrefix
        publicBaseURL = try c.decodeIfPresent(String.self, forKey: .publicBaseURL) ?? d.publicBaseURL
        pathStyle = try c.decodeIfPresent(Bool.self, forKey: .pathStyle) ?? d.pathStyle
        publicReadACL = try c.decodeIfPresent(Bool.self, forKey: .publicReadACL) ?? d.publicReadACL
    }

    var isComplete: Bool {
        !bucket.trimmed.isEmpty && !accessKeyID.trimmed.isEmpty && !region.trimmed.isEmpty
    }

    func objectURL(key: String) -> URL? {
        let encodedKey = S3Signer.encodePath(key)
        let bucket = self.bucket.trimmed
        if endpoint.trimmed.isEmpty {
            let host = "s3.\(region.trimmed).amazonaws.com"
            return pathStyle
                ? URL(string: "https://\(host)/\(bucket)/\(encodedKey)")
                : URL(string: "https://\(bucket).\(host)/\(encodedKey)")
        }
        var base = endpoint.trimmed
        if !base.contains("://") { base = "https://" + base }
        while base.hasSuffix("/") { base.removeLast() }
        guard var components = URLComponents(string: base), let host = components.host else { return nil }
        if pathStyle {
            return URL(string: "\(base)/\(bucket)/\(encodedKey)")
        }
        components.host = "\(bucket).\(host)"
        guard let virtualBase = components.string else { return nil }
        return URL(string: "\(virtualBase)/\(encodedKey)")
    }

    func publicURL(key: String) -> URL? {
        let base = publicBaseURL.trimmed
        guard !base.isEmpty else { return objectURL(key: key) }
        var b = base.contains("://") ? base : "https://" + base
        while b.hasSuffix("/") { b.removeLast() }
        return URL(string: "\(b)/\(S3Signer.encodePath(key))")
    }
}

struct S3Signer {
    let accessKeyID: String
    let secretAccessKey: String
    let region: String
    var service = "s3"

    static let emptyPayloadHash = sha256Hex(Data())

    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func amzDate(_ date: Date) -> (stamp: String, day: String) {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        let stamp = f.string(from: date)
        return (stamp, String(stamp.prefix(8)))
    }

    static func encodePath(_ path: String) -> String {
        path.split(separator: "/", omittingEmptySubsequences: false)
            .map { encode(String($0)) }
            .joined(separator: "/")
    }

    static func encode(_ s: String) -> String {
        let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return s.addingPercentEncoding(withAllowedCharacters: unreserved) ?? s
    }

    func signedHeaders(method: String, url: URL, headers: [String: String], payloadHash: String, date: Date) -> [String: String] {
        let (stamp, day) = Self.amzDate(date)
        var all: [String: String] = [:]
        for (k, v) in headers { all[k.lowercased()] = v.trimmed }
        all["host"] = Self.hostHeader(url)
        all["x-amz-date"] = stamp
        all["x-amz-content-sha256"] = payloadHash

        let names = all.keys.sorted()
        let canonicalHeaders = names.map { "\($0):\(all[$0]!)\n" }.joined()
        let signedNames = names.joined(separator: ";")
        let path = url.path.isEmpty ? "/" : (URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedPath ?? url.path)
        let query = Self.canonicalQuery(url)
        let canonicalRequest = [method, path, query, canonicalHeaders, signedNames, payloadHash].joined(separator: "\n")

        let scope = "\(day)/\(region)/\(service)/aws4_request"
        let stringToSign = ["AWS4-HMAC-SHA256", stamp, scope, Self.sha256Hex(Data(canonicalRequest.utf8))].joined(separator: "\n")

        var key = SymmetricKey(data: Data("AWS4\(secretAccessKey)".utf8))
        for part in [day, region, service, "aws4_request"] {
            key = SymmetricKey(data: Data(HMAC<SHA256>.authenticationCode(for: Data(part.utf8), using: key)))
        }
        let signature = HMAC<SHA256>.authenticationCode(for: Data(stringToSign.utf8), using: key)
            .map { String(format: "%02x", $0) }.joined()

        var result = headers
        result["x-amz-date"] = stamp
        result["x-amz-content-sha256"] = payloadHash
        result["Authorization"] = "AWS4-HMAC-SHA256 Credential=\(accessKeyID)/\(scope), SignedHeaders=\(signedNames), Signature=\(signature)"
        return result
    }

    static func hostHeader(_ url: URL) -> String {
        let host = url.host ?? ""
        guard let port = url.port else { return host }
        let isDefault = (url.scheme == "https" && port == 443) || (url.scheme == "http" && port == 80)
        return isDefault ? host : "\(host):\(port)"
    }

    static func canonicalQuery(_ url: URL) -> String {
        guard let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else { return "" }
        let pairs: [(name: String, value: String)] = items.map { (encode($0.name), encode($0.value ?? "")) }
        let sorted = pairs.sorted { lhs, rhs in
            lhs.name == rhs.name ? lhs.value < rhs.value : lhs.name < rhs.name
        }
        return sorted.map { "\($0.name)=\($0.value)" }.joined(separator: "&")
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
