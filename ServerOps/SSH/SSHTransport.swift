import Foundation

struct CommandResult {
    var stdout: String
    var stderr: String
    var exitCode: Int
}

enum SSHError: LocalizedError {
    case notConnected
    case timeout
    case badCredential
    case serverRejected(String)

    var errorDescription: String? {
        switch self {
        case .notConnected: return "SSH 未连接"
        case .timeout: return "命令超时"
        case .badCredential: return "凭证无效"
        case .serverRejected(let m): return m
        }
    }
}

protocol SSHSession: AnyObject {
    var profileID: UUID { get }
    var isConnected: Bool { get }
    func connect(timeout: TimeInterval) async throws
    func run(_ command: String, timeout: TimeInterval) async throws -> CommandResult
    func close() async
}

enum SessionFactory {
    static func make(_ profile: ServerProfile) -> SSHSession {
        if profile.isDemo { return DemoSession(profile: profile) }
        let secret = Keychain.load("server.\(profile.id.uuidString)") ?? Data()
        return CitadelSession(profile: profile, secret: secret)
    }
}

extension String {
    /// 单引号安全转义，所有拼进远端命令的参数都走这里。
    var shellQuoted: String {
        "'" + replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
