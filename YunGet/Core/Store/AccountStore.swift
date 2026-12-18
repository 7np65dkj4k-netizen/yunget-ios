import Foundation

struct StoredAccount: Codable, Equatable {
    var platform: String
    var cookie: String
    var nickname: String?
    var updatedAt: Date
}

/// 网盘登录态仓库：Cookie 存在 Keychain，支持 .yunget JSON 导入导出。
final class AccountStore: ObservableObject {
    static let shared = AccountStore()

    @Published private(set) var accounts: [String: StoredAccount] = [:]

    private let keychain = KeychainStore(service: "com.yunget.ios.accounts")
    private let storageKey = "accounts.v1"

    private init() {
        load()
    }

    func cookie(for platform: SharePlatform) -> String? {
        accounts[platform.rawValue]?.cookie.trimmedOrNil
    }

    func account(for platform: SharePlatform) -> StoredAccount? {
        accounts[platform.rawValue]
    }

    func isLoggedIn(_ platform: SharePlatform) -> Bool {
        cookie(for: platform) != nil
    }

    func setCookie(_ cookie: String, for platform: SharePlatform, nickname: String? = nil) {
        let cleaned = cookie.trimmed
        guard !cleaned.isEmpty else {
            remove(platform)
            return
        }
        let item = StoredAccount(platform: platform.rawValue, cookie: cleaned, nickname: nickname ?? accounts[platform.rawValue]?.nickname, updatedAt: Date())
        accounts[platform.rawValue] = item
        persist()
    }

    func setNickname(_ nickname: String, for platform: SharePlatform) {
        guard var item = accounts[platform.rawValue] else { return }
        item.nickname = nickname
        accounts[platform.rawValue] = item
        persist()
    }

    func remove(_ platform: SharePlatform) {
        accounts.removeValue(forKey: platform.rawValue)
        persist()
    }

    private func load() {
        guard let data = keychain.get(account: storageKey) else { return }
        if let decoded = try? JSONDecoder().decode([String: StoredAccount].self, from: data) {
            accounts = decoded
        }
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(accounts) else { return }
        keychain.set(data, account: storageKey)
    }

    // MARK: - 备份导入导出

    struct BackupFile: Codable {
        var format: String = "yunget-accounts"
        var version: Int = 1
        var exportedAt: Date = Date()
        var accounts: [StoredAccount]
    }

    func exportBackupData() -> Data? {
        let file = BackupFile(accounts: Array(accounts.values).sorted { $0.platform < $1.platform })
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try? encoder.encode(file)
    }

    func importBackupData(_ data: Data) throws -> Int {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let file = try decoder.decode(BackupFile.self, from: data)
        var count = 0
        for item in file.accounts {
            guard let platform = SharePlatform(rawValue: item.platform), !item.cookie.trimmed.isEmpty else { continue }
            accounts[item.platform] = item
            count += 1
            _ = platform
        }
        if count > 0 { persist() }
        return count
    }
}
