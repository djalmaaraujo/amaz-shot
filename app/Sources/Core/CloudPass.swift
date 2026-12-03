import CryptoKit
import Foundation

enum CloudPassStatus: Equatable {
    case active(until: Date?, renews: Bool)
    case grace(linksDeletedOn: Date?)
    case none

    init(_ account: CloudAccount, now: Date) {
        if account.passActive {
            self = .active(until: account.passExpiresDate, renews: account.renews)
        } else if let grace = account.graceEndsDate, grace > now {
            self = .grace(linksDeletedOn: grace)
        } else {
            self = .none
        }
    }

    func renewal(price: String?, timeZone: TimeZone = .current) -> String? {
        guard case let .active(until?, renews) = self else { return nil }
        let day = CloudDate.day(until, timeZone: timeZone)
        guard renews else { return "Ends on \(day) — links deleted 30 days later" }
        return price.map { "Renews on \(day) for \($0)" } ?? "Renews on \(day)"
    }

    var isActive: Bool {
        if case .active = self { return true }
        return false
    }

    func title(timeZone: TimeZone = .current) -> String {
        switch self {
        case let .active(until, _):
            return until.map { "Active until \(CloudDate.day($0, timeZone: timeZone))" } ?? "Active"
        case let .grace(date):
            return date.map { "Ended — links deleted on \(CloudDate.day($0, timeZone: timeZone))" } ?? "Ended"
        case .none:
            return "No pass"
        }
    }
}

struct CloudOffer: Equatable {
    static let launchEnds = CloudDate.parse("2027-04-01T03:00:00Z")!
    static let launchEndsText = "March 31, 2027"

    let headline: String
    let price: String
    let regularPrice: String?
    let note: String?

    static func current(now: Date) -> CloudOffer {
        if now < launchEnds {
            return CloudOffer(headline: "US$0.50/month", price: "US$12", regularPrice: "US$19", note: "Launch price until \(launchEndsText)")
        }
        return CloudOffer(headline: "US$19", price: "US$19", regularPrice: nil, note: nil)
    }

    static func renewalPrice(_ account: CloudAccount, now: Date) -> String? {
        if let price = account.renewalPrice?.trimmed, !price.isEmpty { return price }
        return now < launchEnds ? "US$12" : nil
    }

    var billing: String { "billed \(price) every 2 years" }

    var summary: String {
        headline == price ? "\(price) every 2 years" : "\(headline), \(billing)"
    }
}

enum CloudUploadDecision: Equatable {
    case upload(nearLimitNotice: Bool)
    case confirmReplace(count: Int)
    case noPass
    case noUsername
}

enum CloudLimits {
    static func nearLimitThreshold(_ limit: Int) -> Int {
        (limit * 9 + 9) / 10
    }

    static func isNearLimit(_ account: CloudAccount) -> Bool {
        account.activeLinks >= nearLimitThreshold(account.linkLimit)
    }

    static func decide(_ account: CloudAccount, uploads: Int = 1, askBeforeReplacing: Bool, nearLimitNoticeShown: Bool) -> CloudUploadDecision {
        guard account.username != nil else { return .noUsername }
        guard account.passActive else { return .noPass }
        let after = account.activeLinks + max(uploads, 1)
        let replaced = min(after - account.linkLimit, max(uploads, 1))
        if replaced > 0 {
            return askBeforeReplacing ? .confirmReplace(count: replaced) : .upload(nearLimitNotice: false)
        }
        return .upload(nearLimitNotice: !nearLimitNoticeShown && after >= nearLimitThreshold(account.linkLimit))
    }

    static func usage(_ account: CloudAccount) -> String {
        "\(account.activeLinks) of \(account.linkLimit) links"
    }
}

struct CloudPKCE: Equatable {
    let verifier: String
    let challenge: String

    init(verifier: String) {
        self.verifier = verifier
        challenge = Self.base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
    }

    init(randomBytes: Data) {
        self.init(verifier: Self.base64URL(randomBytes))
    }

    static func random() -> CloudPKCE {
        CloudPKCE(randomBytes: Data((0..<32).map { _ in UInt8.random(in: .min ... .max) }))
    }

    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

enum CloudActivationInput {
    static let resendDelay: TimeInterval = 30

    static func code(_ text: String) -> String? {
        let digits = text.filter(\.isASCII).filter(\.isNumber)
        return digits.count == 6 && digits.count == text.filter { !$0.isWhitespace && $0 != "-" }.count ? digits : nil
    }

    static func email(_ text: String) -> String? {
        let email = text.trimmed
        let parts = email.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, parts[1].contains("."), !parts[1].hasPrefix("."), !parts[1].hasSuffix("."),
              !email.contains(where: \.isWhitespace) else { return nil }
        return email
    }

    static func username(_ text: String) -> String {
        text.trimmed.lowercased()
    }

    static func canResend(sentAt: Date, now: Date) -> Bool {
        now.timeIntervalSince(sentAt) >= resendDelay
    }
}
