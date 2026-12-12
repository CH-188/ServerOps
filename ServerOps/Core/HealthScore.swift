import Foundation

/// 健康分：100 分起扣，规则可解释，方便在 UI 上讲清楚为什么扣分。
enum HealthScore {
    struct Item: Identifiable {
        var id: String { name }
        var name: String
        var deduction: Int
        var reason: String
    }

    static func breakdown(_ s: MetricSample, failed: Int) -> [Item] {
        var items: [Item] = []
        if s.cpu > 60 {
            let d = Int(((s.cpu - 60) / 40 * 30).rounded())
            items.append(Item(name: "CPU", deduction: min(30, d), reason: String(format: "CPU %.0f%%", s.cpu)))
        }
        if s.memory > 70 {
            let d = Int(((s.memory - 70) / 30 * 30).rounded())
            items.append(Item(name: "内存", deduction: min(30, d), reason: String(format: "内存 %.0f%%", s.memory)))
        }
        if s.disk > 75 {
            let d = Int(((s.disk - 75) / 25 * 25).rounded())
            items.append(Item(name: "磁盘", deduction: min(25, d), reason: String(format: "磁盘 %.0f%%", s.disk)))
        }
        if s.cores > 0, s.load1 > Double(s.cores) {
            items.append(Item(name: "负载", deduction: 10, reason: String(format: "1 分钟负载 %.2f > %d 核", s.load1, s.cores)))
        }
        if failed > 0 {
            items.append(Item(name: "服务", deduction: min(20, failed * 5), reason: "\(failed) 个服务失败"))
        }
        return items
    }

    static func value(_ s: MetricSample, failed: Int) -> Int {
        let used = breakdown(s, failed: failed).map(\.deduction).reduce(0, +)
        return max(0, min(100, 100 - used))
    }

    static func grade(_ v: Int) -> String {
        switch v {
        case 90...: return "优"
        case 75..<90: return "良"
        case 60..<75: return "一般"
        default: return "差"
        }
    }
}
