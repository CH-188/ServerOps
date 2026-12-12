import Foundation
import Crypto

/// 在手机本地生成 Ed25519 密钥对：私钥只进钥匙串，公钥可以发给别人加到服务器。
enum SSHKeyGenerator {
    struct KeyPair {
        let privateKeyPEM: String
        let publicKeyLine: String
    }

    static func generate(comment: String = "serverops@iphone") -> KeyPair {
        let key = Curve25519.Signing.PrivateKey()
        let seed = key.rawRepresentation
        let publicKey = key.publicKey.rawRepresentation

        let publicBlob = sshString("ssh-ed25519") + sshData(publicKey)

        var privateSection = Data()
        let check = UInt32.random(in: .min ... .max)
        privateSection += sshUInt32(check)
        privateSection += sshUInt32(check)
        privateSection += sshString("ssh-ed25519")
        privateSection += sshData(publicKey)
        privateSection += sshData(seed + publicKey)
        privateSection += sshString(comment)
        // 补齐到 8 字节倍数，填充字节从 1 开始递增（OpenSSH 格式要求）
        var pad: UInt8 = 1
        while privateSection.count % 8 != 0 {
            privateSection.append(pad)
            pad += 1
        }

        var blob = Data("openssh-key-v1\0".utf8)
        blob += sshString("none")
        blob += sshString("none")
        blob += sshData(Data())
        blob += sshUInt32(1)
        blob += sshData(publicBlob)
        blob += sshData(privateSection)

        let base64 = blob.base64EncodedString()
        var lines: [String] = []
        var index = base64.startIndex
        while index < base64.endIndex {
            let next = base64.index(index, offsetBy: 70, limitedBy: base64.endIndex) ?? base64.endIndex
            lines.append(String(base64[index..<next]))
            index = next
        }
        let pem = (["-----BEGIN OPENSSH PRIVATE KEY-----"] + lines + ["-----END OPENSSH PRIVATE KEY-----"])
            .joined(separator: "\n")

        let publicLine = "ssh-ed25519 \(publicBlob.base64EncodedString()) \(comment)"
        return KeyPair(privateKeyPEM: pem, publicKeyLine: publicLine)
    }

    private static func sshUInt32(_ value: UInt32) -> Data {
        var bigEndian = value.bigEndian
        return Data(bytes: &bigEndian, count: 4)
    }

    private static func sshData(_ data: Data) -> Data {
        sshUInt32(UInt32(data.count)) + data
    }

    private static func sshString(_ string: String) -> Data {
        sshData(Data(string.utf8))
    }
}
