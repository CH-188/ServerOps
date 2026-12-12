import Foundation
import UserNotifications

/// 阈值判断 + 本地通知。全部在设备上算，不经过任何推送服务器。
enum AlertEvaluator {
    private static let cooldown: TimeInterval = 30 * 60

    static func evaluate(sample: MetricSample, services: [ServiceItem], profile: ServerProfile) {
        guard profile.alerts.enabled else { return }
        let rules = profile.alerts

        if sample.cpu >= rules.cpu {
            notify(key: "\(profile.id)-cpu",
                   title: "\(profile.name) CPU 偏高",
                   body: String(format: "当前 %.0f%%，阈值 %.0f%%", sample.cpu, rules.cpu))
        }
        if sample.memory >= rules.memory {
            notify(key: "\(profile.id)-mem",
                   title: "\(profile.name) 内存偏高",
                   body: String(format: "当前 %.0f%%，阈值 %.0f%%", sample.memory, rules.memory))
        }
        if sample.disk >= rules.disk {
            notify(key: "\(profile.id)-disk",
                   title: "\(profile.name) 磁盘将满",
                   body: String(format: "根分区已用 %.0f%%，阈值 %.0f%%", sample.disk, rules.disk))
        }
        if rules.failedServices {
            let failed = services.filter { $0.state == .failed }
            if !failed.isEmpty {
                let names = failed.prefix(3).map(\.name).joined(separator: "、")
                notify(key: "\(profile.id)-svc",
                       title: "\(profile.name) 有 \(failed.count) 个服务失败",
                       body: names)
            }
        }
    }

    private static func notify(key: String, title: String, body: String) {
        let storageKey = "alert.last.\(key)"
        let now = Date()
        if let last = UserDefaults.standard.object(forKey: storageKey) as? Date,
           now.timeIntervalSince(last) < cooldown { return }
        UserDefaults.standard.set(now, forKey: storageKey)

        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
}
