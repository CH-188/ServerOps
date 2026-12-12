import Foundation

// MARK: - 服务器配置

struct ServerProfile: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var name: String
    var host: String
    var port: Int = 22
    var username: String
    var auth: AuthKind = .password
    var useSudo: Bool = false
    var isDemo: Bool = false
    var alerts: AlertRules = AlertRules()
}

enum AuthKind: String, Codable, CaseIterable, Identifiable {
    case password
    case privateKey
    var id: String { rawValue }
    var label: String { self == .password ? "密码" : "私钥" }
}

struct AlertRules: Codable, Hashable {
    var enabled = true
    var cpu = 85.0
    var memory = 90.0
    var disk = 90.0
    var failedServices = true
}

// MARK: - 采样

struct MetricSample: Codable, Identifiable, Hashable {
    var id = UUID()
    var date = Date()
    var cpu = 0.0
    var memory = 0.0
    var swap = 0.0
    var load1 = 0.0
    var load5 = 0.0
    var load15 = 0.0
    var cores = 1
    var disk = 0.0
    var uptime: TimeInterval = 0
}

// MARK: - 服务

enum ServiceKind: String, Codable, CaseIterable {
    case systemd
    case docker
    var label: String { self == .systemd ? "systemd" : "Docker" }
}

enum ServiceState: String, Codable {
    case running
    case failed
    case stopped
    var label: String {
        switch self {
        case .running: return "运行中"
        case .failed: return "失败"
        case .stopped: return "已停止"
        }
    }
}

struct ServiceItem: Identifiable, Hashable {
    var kind: ServiceKind
    var name: String
    var state: ServiceState
    var detail: String = ""
    var id: String { "\(kind.rawValue):\(name)" }
}

// MARK: - 运维

struct ProcessItem: Identifiable, Hashable {
    var id: Int
    var user: String
    var cpu: Double
    var memory: Double
    var command: String
}

struct PortItem: Identifiable, Hashable {
    var proto: String
    var address: String
    var process: String
    var id: String { "\(proto)-\(address)-\(process)" }
}

struct NginxInfo: Hashable {
    var installed = false
    var active = false
    var version = ""
    var testOK = true
    var testMessage = ""
    var sites: [String] = []
}

struct LogEntry: Identifiable, Hashable {
    var id = UUID()
    var time: String
    var level: String
    var message: String
}

struct RemoteEntry: Identifiable, Hashable {
    var name: String
    var isDirectory: Bool
    var size: Int64
    var modified: String
    var permissions: String
    var id: String { name }
}

extension ServerProfile {
    static let demo = ServerProfile(
        name: "演示服务器",
        host: "demo.internal",
        username: "root",
        isDemo: true
    )
}
