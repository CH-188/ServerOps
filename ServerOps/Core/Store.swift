import Foundation
import Security

/// 凭证只进钥匙串：设备解锁后可用、不参与 iCloud 备份、不上传。
enum Keychain {
    private static let service = "com.happy.serverops"

    static func save(_ data: Data, for account: String) {
        delete(account)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        SecItemAdd(query as CFDictionary, nil)
    }

    static func load(_ account: String) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }

    static func delete(_ account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}

enum ProfileStore {
    private static let key = "servers.v1"

    static func load() -> [ServerProfile] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let list = try? JSONDecoder().decode([ServerProfile].self, from: data) else { return [] }
        return list
    }

    static func save(_ list: [ServerProfile]) {
        guard let data = try? JSONEncoder().encode(list) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }
}

/// 历史采样按服务器分文件存在本地沙盒，最多保留 672 条（15 分钟一条 ≈ 7 天）。
actor SampleStore {
    static let shared = SampleStore()
    private let limit = 672
    private var cache: [UUID: [MetricSample]] = [:]

    private var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("samples", isDirectory: true)
    }

    private func url(_ id: UUID) -> URL {
        directory.appendingPathComponent("\(id.uuidString).json")
    }

    func load(_ id: UUID) -> [MetricSample] {
        if let cached = cache[id] { return cached }
        guard let data = try? Data(contentsOf: url(id)),
              let list = try? JSONDecoder().decode([MetricSample].self, from: data) else {
            cache[id] = []
            return []
        }
        cache[id] = list
        return list
    }

    func append(_ sample: MetricSample, for id: UUID) {
        var list = load(id)
        list.append(sample)
        if list.count > limit { list = Array(list.suffix(limit)) }
        cache[id] = list
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(list) {
            try? data.write(to: url(id), options: .atomic)
        }
    }

    func clear(_ id: UUID) {
        cache[id] = []
        try? FileManager.default.removeItem(at: url(id))
    }
}
