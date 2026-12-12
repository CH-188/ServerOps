import Foundation
import Citadel
import Crypto

/// 纯 SSH 直连：所有数据都走这条 TCP 连接，不经过任何第三方服务。
/// 如果 Citadel 版本升级导致 API 变化，只需要改这一个文件。
final class CitadelSession: SSHSession {
    let profileID: UUID
    private let profile: ServerProfile
    private let secret: Data
    private var client: SSHClient?
    private let lock = NSLock()

    init(profile: ServerProfile, secret: Data) {
        self.profileID = profile.id
        self.profile = profile
        self.secret = secret
    }

    var isConnected: Bool {
        lock.lock()
        defer { lock.unlock() }
        return client != nil
    }

    func connect(timeout: TimeInterval) async throws {
        if isConnected { return }
        guard !profile.host.isEmpty, !profile.username.isEmpty else { throw SSHError.badCredential }

        let auth: SSHAuthenticationMethod
        switch profile.auth {
        case .password:
            let password = String(data: secret, encoding: .utf8) ?? ""
            guard !password.isEmpty else { throw SSHError.badCredential }
            auth = .passwordBased(username: profile.username, password: password)
        case .privateKey:
            let pem = String(data: secret, encoding: .utf8) ?? ""
            guard !pem.isEmpty else { throw SSHError.badCredential }
            let key = try Curve25519.Signing.PrivateKey(sshEd25519: pem)
            auth = .ed25519(username: profile.username, privateKey: key)
        }

        let connected = try await SSHClient.connect(
            host: profile.host,
            port: profile.port,
            authenticationMethod: auth,
            hostKeyValidator: .acceptAnything(),
            reconnect: .never
        )
        lock.lock()
        client = connected
        lock.unlock()
    }

    func run(_ command: String, timeout: TimeInterval) async throws -> CommandResult {
        guard let client else { throw SSHError.notConnected }
        return try await withThrowingTaskGroup(of: CommandResult.self) { group in
            group.addTask {
                let output = try await client.executeCommand(command)
                return CommandResult(
                    stdout: String(decoding: output.stdout.readableBytesView, as: UTF8.self),
                    stderr: String(decoding: output.stderr.readableBytesView, as: UTF8.self),
                    exitCode: Int(output.exitCode)
                )
            }
            group.addTask { () -> CommandResult in
                try await Task.sleep(nanoseconds: UInt64(max(1, timeout) * 1_000_000_000))
                throw SSHError.timeout
            }
            guard let result = try await group.next() else { throw SSHError.timeout }
            group.cancelAll()
            return result
        }
    }

    func close() async {
        lock.lock()
        let current = client
        client = nil
        lock.unlock()
        try? await current?.close()
    }
}
