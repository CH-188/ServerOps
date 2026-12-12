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
            let seed = try Self.ed25519Seed(fromOpenSSHPrivateKey: pem)
            let key = try Curve25519.Signing.PrivateKey(rawRepresentation: seed)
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
                var stdout = ""
                var stderr = ""
                do {
                    let stream = try await client.executeCommandStream(command)
                    for try await output in stream {
                        switch output {
                        case .stdout(let buffer):
                            stdout += String(buffer: buffer)
                        case .stderr(let buffer):
                            stderr += String(buffer: buffer)
                        }
                    }
                    return CommandResult(stdout: stdout, stderr: stderr, exitCode: 0)
                } catch let failed as SSHClient.CommandFailed {
                    return CommandResult(stdout: stdout, stderr: stderr, exitCode: failed.exitCode)
                }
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

    /// 从未加密的 OpenSSH 私钥（openssh-key-v1，cipher/kdf 为 none）中
    /// 解码出 ssh-ed25519 的 32 字节私钥种子。
    private static func ed25519Seed(fromOpenSSHPrivateKey pem: String) throws -> Data {
        let base64 = pem
            .components(separatedBy: .newlines)
            .filter { !$0.hasPrefix("-----") && !$0.isEmpty }
            .joined()
        guard let data = Data(base64Encoded: base64) else { throw SSHError.badCredential }

        var reader = SSHReader(data: data)
        let magic = try reader.readBytes(count: 15)
        guard magic == Data("openssh-key-v1\0".utf8) else { throw SSHError.badCredential }
        let cipher = try reader.readString()
        let kdf = try reader.readString()
        guard cipher == "none", kdf == "none" else { throw SSHError.badCredential }
        _ = try reader.readData() // kdf options
        let keyCount = try reader.readUInt32()
        guard keyCount == 1 else { throw SSHError.badCredential }
        _ = try reader.readData() // public key blob
        let privateSection = try reader.readData()

        var inner = SSHReader(data: privateSection)
        let check1 = try inner.readUInt32()
        let check2 = try inner.readUInt32()
        guard check1 == check2 else { throw SSHError.badCredential }
        let keyType = try inner.readString()
        guard keyType == "ssh-ed25519" else { throw SSHError.badCredential }
        _ = try inner.readData() // public key (32 bytes)
        let privateKey = try inner.readData() // seed (32) + public key (32)
        guard privateKey.count >= 32 else { throw SSHError.badCredential }
        return privateKey.prefix(32)
    }
}

/// SSH 二进制格式读取器：uint32 大端长度 + 内容。
private struct SSHReader {
    let data: Data
    var offset = 0

    mutating func readBytes(count: Int) throws -> Data {
        guard offset + count <= data.count else { throw SSHError.badCredential }
        defer { offset += count }
        return data.subdata(in: offset..<(offset + count))
    }

    mutating func readUInt32() throws -> UInt32 {
        let bytes = try readBytes(count: 4)
        return bytes.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
    }

    mutating func readData() throws -> Data {
        let length = try readUInt32()
        return try readBytes(count: Int(length))
    }

    mutating func readString() throws -> String {
        let bytes = try readData()
        guard let string = String(data: bytes, encoding: .utf8) else {
            throw SSHError.badCredential
        }
        return string
    }
}
