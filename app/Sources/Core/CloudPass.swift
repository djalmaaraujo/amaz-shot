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

struct CloudPricing: Codable, Equatable {
    static let bundled = CloudPricing(priceCents: 1200, regularPriceCents: 1900, monthlyCents: 50, launch: true,
                                      launchEndsAt: "2027-03-31T23:59:59Z", intervalMonths: 24, linkLimit: 100)
    static let refreshInterval: TimeInterval = 6 * 3600

    var currency: String
    var priceCents: Int
    var regularPriceCents: Int?
    var monthlyCents: Int?
    var launch: Bool
    var launchEndsAt: String?
    var intervalMonths: Int
    var linkLimit: Int

    enum CodingKeys: String, CodingKey {
        case currency, launch
        case priceCents = "price_cents", regularPriceCents = "regular_price_cents", monthlyCents = "monthly_cents"
        case launchEndsAt = "launch_ends_at", intervalMonths = "interval_months", linkLimit = "link_limit"
    }

    init(currency: String = "USD", priceCents: Int, regularPriceCents: Int? = nil, monthlyCents: Int? = nil, launch: Bool = false,
         launchEndsAt: String? = nil, intervalMonths: Int = 24, linkLimit: Int = CloudAccount.defaultLinkLimit) {
        self.currency = currency
        self.priceCents = priceCents
        self.regularPriceCents = regularPriceCents
        self.monthlyCents = monthlyCents
        self.launch = launch
        self.launchEndsAt = launchEndsAt
        self.intervalMonths = intervalMonths
        self.linkLimit = linkLimit
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        priceCents = try c.decode(Int.self, forKey: .priceCents)
        guard priceCents > 0 else {
            throw DecodingError.dataCorruptedError(forKey: .priceCents, in: c, debugDescription: "price must be positive")
        }
        let currency = (try? c.decodeIfPresent(String.self, forKey: .currency))?.trimmed.uppercased() ?? ""
        self.currency = currency.isEmpty ? "USD" : currency
        regularPriceCents = (try? c.decodeIfPresent(Int.self, forKey: .regularPriceCents)).flatMap { $0 > 0 ? $0 : nil }
        monthlyCents = (try? c.decodeIfPresent(Int.self, forKey: .monthlyCents)).flatMap { $0 > 0 ? $0 : nil }
        launch = (try? c.decodeIfPresent(Bool.self, forKey: .launch)) ?? false
        launchEndsAt = try? c.decodeIfPresent(String.self, forKey: .launchEndsAt)
        let interval = (try? c.decodeIfPresent(Int.self, forKey: .intervalMonths)) ?? 24
        intervalMonths = interval > 0 ? interval : 24
        let limit = (try? c.decodeIfPresent(Int.self, forKey: .linkLimit)) ?? CloudAccount.defaultLinkLimit
        linkLimit = limit > 0 ? limit : CloudAccount.defaultLinkLimit
    }

    var launchEndsDate: Date? { launchEndsAt.flatMap(CloudDate.parse) }

    static func needsRefresh(fetchedAt: Date?, now: Date) -> Bool {
        guard let fetchedAt else { return true }
        return now.timeIntervalSince(fetchedAt) >= refreshInterval || fetchedAt > now
    }

    func isLaunch(now: Date) -> Bool {
        guard launch else { return false }
        return launchEndsDate.map { now < $0 } ?? true
    }
}

struct CloudOffer: Equatable {
    let headline: String
    let price: String
    let regularPrice: String?
    let note: String?
    let interval: String
    let linkLimit: Int

    init(_ pricing: CloudPricing, now: Date) {
        let launch = pricing.isLaunch(now: now)
        price = CloudMoney.format(pricing.priceCents, currency: pricing.currency)
        interval = CloudMoney.interval(months: pricing.intervalMonths)
        headline = pricing.monthlyCents.map { "\(CloudMoney.format($0, currency: pricing.currency))/month" } ?? "\(price) \(interval)"
        let regular = pricing.regularPriceCents.flatMap { $0 > pricing.priceCents ? $0 : nil }
        regularPrice = launch ? regular.map { CloudMoney.format($0, currency: pricing.currency) } : nil
        note = launch ? pricing.launchEndsDate.map { "Launch price until \(CloudDate.long($0, timeZone: TimeZone(identifier: "UTC")!))" } : nil
        linkLimit = pricing.linkLimit
    }

    static func current(_ pricing: CloudPricing?, now: Date) -> CloudOffer {
        CloudOffer(pricing ?? .bundled, now: now)
    }

    static func renewalPrice(_ account: CloudAccount, currency: String = "USD") -> String? {
        account.renewalPriceCents.map { CloudMoney.format($0, currency: currency) }
    }

    var billing: String { "billed \(price) \(interval)" }

    var summary: String {
        headline.hasSuffix(interval) ? headline : "\(headline) · \(billing)"
    }
}

enum CloudMoney {
    static func format(_ cents: Int, currency: String) -> String {
        let symbol = currency == "USD" ? "US$" : "\(currency) "
        let whole = cents / 100, rest = abs(cents % 100)
        return rest == 0 ? "\(symbol)\(whole)" : String(format: "%@%d.%02d", symbol, whole, rest)
    }

    static func interval(months: Int) -> String {
        switch months {
        case 1: return "every month"
        case 12: return "every year"
        case let m where m % 12 == 0: return "every \(m / 12) years"
        default: return "every \(months) months"
        }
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
