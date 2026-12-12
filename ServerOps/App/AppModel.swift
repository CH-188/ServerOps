import Foundation
import Observation
import UserNotifications

@Observable
@MainActor
final class AppModel {
    var servers: [ServerProfile] = []
    var selectedID: UUID?
    var latest: [UUID: MetricSample] = [:]
    var services: [UUID: [ServiceItem]] = [:]
    var history: [UUID: [MetricSample]] = [:]
    var isRefreshing = false
    var lastError: String?
    var lastRefresh: Date?

    private var live: SSHSession?

    init() {
        servers = ProfileStore.load()
        selectedID = servers.first?.id
    }

    var selected: ServerProfile? { servers.first { $0.id == selectedID } }
    var sample: MetricSample? { selectedID.flatMap { latest[$0] } }
    var currentServices: [ServiceItem] { selectedID.flatMap { services[$0] } ?? [] }
    var currentHistory: [MetricSample] { selectedID.flatMap { history[$0] } ?? [] }

    var runningCount: Int { currentServices.filter { $0.state == .running }.count }
    var failedServices: [ServiceItem] { currentServices.filter { $0.state == .failed } }

    var health: Int {
        guard let sample else { return 100 }
        return HealthScore.value(sample, failed: failedServices.count)
    }

    func bootstrap() async {
        if servers.isEmpty {
            servers = [.demo]
            ProfileStore.save(servers)
            selectedID = servers[0].id
            await seedDemoHistory()
        }
        for profile in servers {
            history[profile.id] = await SampleStore.shared.load(profile.id)
        }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
        await refreshAll()
    }

    func select(_ id: UUID) {
        guard id != selectedID else { return }
        selectedID = id
        Task { await refreshAll() }
    }

    func refreshAll() async {
        guard !isRefreshing, !servers.isEmpty else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        var firstError: String?
        for profile in servers {
            do {
                try await refresh(profile: profile)
            } catch {
                if firstError == nil { firstError = "\(profile.name)：\(error.localizedDescription)" }
            }
        }
        lastError = firstError
        lastRefresh = Date()
    }

    func refresh(profile: ServerProfile) async throws {
        let session = try await session(for: profile)
        let sample = try await MetricCollector.collect(session)
        let items = try await ServiceCollector.collect(session)

        latest[profile.id] = sample
        services[profile.id] = items
        var list = history[profile.id] ?? []
        list.append(sample)
        if list.count > 672 { list = Array(list.suffix(672)) }
        history[profile.id] = list
        await SampleStore.shared.append(sample, for: profile.id)
        AlertEvaluator.evaluate(sample: sample, services: items, profile: profile)
    }

    /// 供「运维」各页面复用同一条连接。
    func activeSession() async throws -> SSHSession {
        guard let profile = selected else { throw SSHError.notConnected }
        return try await session(for: profile)
    }

    private func session(for profile: ServerProfile) async throws -> SSHSession {
        if let live, live.profileID == profile.id, live.isConnected { return live }
        await live?.close()
        let created = SessionFactory.make(profile)
        try await created.connect(timeout: 15)
        live = created
        return created
    }

    func disconnect() async {
        await live?.close()
        live = nil
    }

    // MARK: 服务器增删改

    func save(_ profile: ServerProfile) {
        if let index = servers.firstIndex(where: { $0.id == profile.id }) {
            servers[index] = profile
        } else {
            servers.append(profile)
            selectedID = profile.id
        }
        ProfileStore.save(servers)
    }

    func delete(_ profile: ServerProfile) {
        servers.removeAll { $0.id == profile.id }
        Keychain.delete("server.\(profile.id.uuidString)")
        latest[profile.id] = nil
        services[profile.id] = nil
        history[profile.id] = nil
        if selectedID == profile.id { selectedID = servers.first?.id }
        ProfileStore.save(servers)
    }

    func clearHistory(_ id: UUID) {
        history[id] = []
        Task { await SampleStore.shared.clear(id) }
    }

    // MARK: 演示数据

    private func seedDemoHistory() async {
        guard let demo = servers.first else { return }
        var list: [MetricSample] = []
        for index in 0..<96 {
            var sample = MetricSample()
            sample.date = Date().addingTimeInterval(Double(index - 96) * 900)
            let wave = sin(Double(index) / 9.0)
            sample.cpu = 38 + wave * 22 + Double.random(in: -4...4)
            sample.memory = 61 + sin(Double(index) / 14.0) * 8
            sample.disk = 58
            sample.cores = 8
            sample.load1 = 1.2 + wave * 0.9
            sample.load5 = 1.1
            sample.load15 = 0.9
            list.append(sample)
        }
        history[demo.id] = list
        for sample in list { await SampleStore.shared.append(sample, for: demo.id) }
    }
}
