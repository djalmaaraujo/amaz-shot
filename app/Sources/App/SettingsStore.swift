import Combine
import Foundation
import Security

final class SettingsStore: ObservableObject {
    static let shared = SettingsStore()

    private static let key = "settings.v1"
    private static let recentUploadsKey = "recentUploads.v1"
    private static let cloudAccountKey = "cloudAccount.v1"
    private static let nearLimitNoticeKey = "cloudNearLimitNoticeShown"

    @Published var settings: AppSettings {
        didSet { if settings != oldValue { save() } }
    }

    @Published private(set) var recentUploads: [String]
    @Published var cloudAccount: CloudAccount? {
        didSet {
            if let data = cloudAccount.flatMap({ try? JSONEncoder().encode($0) }) {
                UserDefaults.standard.set(data, forKey: Self.cloudAccountKey)
            } else {
                UserDefaults.standard.removeObject(forKey: Self.cloudAccountKey)
            }
        }
    }

    private init() {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: Self.key), let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) {
            settings = decoded
        } else {
            settings = AppSettings()
        }
        recentUploads = defaults.stringArray(forKey: Self.recentUploadsKey) ?? []
        cloudAccount = defaults.data(forKey: Self.cloudAccountKey).flatMap { try? JSONDecoder().decode(CloudAccount.self, from: $0) }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        UserDefaults.standard.set(data, forKey: Self.key)
    }

    func addRecentUpload(_ url: URL) {
        recentUploads = Array(([url.absoluteString] + recentUploads.filter { $0 != url.absoluteString }).prefix(10))
        UserDefaults.standard.set(recentUploads, forKey: Self.recentUploadsKey)
    }

    func removeRecentUploads(_ links: [String]) {
        recentUploads.removeAll { links.contains($0) }
        UserDefaults.standard.set(recentUploads, forKey: Self.recentUploadsKey)
    }

    func clearRecentUploads() {
        recentUploads = []
        UserDefaults.standard.removeObject(forKey: Self.recentUploadsKey)
    }

    var s3Secret: String {
        get { Keychain.get(account: "s3-secret") ?? "" }
        set {
            if newValue.isEmpty { Keychain.delete(account: "s3-secret") } else { Keychain.set(newValue, account: "s3-secret") }
            objectWillChange.send()
        }
    }
}

extension SettingsStore {
    var cloudToken: String {
        get { Keychain.get(account: "cloud-token") ?? "" }
        set {
            if newValue.isEmpty { Keychain.delete(account: "cloud-token") } else { Keychain.set(newValue, account: "cloud-token") }
            objectWillChange.send()
        }
    }

    var cloudDashboard: URL { URL(string: CloudAPI.defaultDashboard)! }

    var cloudNearLimitNoticeShown: Bool {
        get { UserDefaults.standard.bool(forKey: Self.nearLimitNoticeKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.nearLimitNoticeKey) }
    }

    func updateCloudUsage(activeLinks: Int?, linkLimit: Int?) {
        guard var account = cloudAccount else { return }
        if let activeLinks { account.activeLinks = activeLinks }
        if let linkLimit, linkLimit > 0 { account.linkLimit = linkLimit }
        cloudAccount = account
        if !CloudLimits.isNearLimit(account) { cloudNearLimitNoticeShown = false }
    }

    func disconnectCloud() {
        cloudToken = ""
        cloudAccount = nil
        cloudNearLimitNoticeShown = false
    }
}

enum Keychain {
    static let service = Bundle.main.bundleIdentifier ?? "com.djalma.amazshot"

    private static func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
    }

    static func get(account: String) -> String? {
        var q = query(account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func set(_ value: String, account: String) {
        let data = Data(value.utf8)
        let status = SecItemUpdate(query(account) as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var q = query(account)
            q[kSecValueData as String] = data
            SecItemAdd(q as CFDictionary, nil)
        }
    }

    static func delete(account: String) {
        SecItemDelete(query(account) as CFDictionary)
    }
}
