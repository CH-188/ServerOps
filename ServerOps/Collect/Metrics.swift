import Foundation

enum MetricCollector {
    /// 一次 SSH 往返拿全量指标：CPU 用两次 /proc/stat 求差，其余直接读。
    static let script = """
    export LC_ALL=C
    echo '@@cpu1'
    grep '^cpu ' /proc/stat
    sleep 1
    echo '@@cpu2'
    grep '^cpu ' /proc/stat
    echo '@@mem'
    head -5 /proc/meminfo
    echo '@@load'
    cat /proc/loadavg
    echo '@@cores'
    nproc
    echo '@@disk'
    df -kP / | tail -1
    echo '@@uptime'
    cut -d' ' -f1 /proc/uptime
    """

    static func collect(_ session: SSHSession) async throws -> MetricSample {
        let result = try await session.run(script, timeout: 20)
        return parse(result.stdout)
    }

    static func parse(_ text: String) -> MetricSample {
        var sample = MetricSample()
        let sections = split(text)

        if let first = sections["cpu1"]?.first, let second = sections["cpu2"]?.first,
           let usage = deltaCPU(first, second) {
            sample.cpu = usage
        }
        if let memory = sections["mem"] {
            let total = memory.first { $0.hasPrefix("MemTotal:") }.flatMap(kilobytes) ?? 0
            let available = memory.first { $0.hasPrefix("MemAvailable:") }.flatMap(kilobytes) ?? 0
            if total > 0 { sample.memory = max(0, min(100, (1 - available / total) * 100)) }
        }
        if let load = sections["load"]?.first {
            let values = load.split(separator: " ").compactMap { Double($0) }
            if values.count >= 3 {
                sample.load1 = values[0]
                sample.load5 = values[1]
                sample.load15 = values[2]
            }
        }
        if let cores = sections["cores"]?.first {
            sample.cores = max(1, Int(cores.trimmingCharacters(in: .whitespaces)) ?? 1)
        }
        if let disk = sections["disk"]?.first,
           let percentField = disk.split(separator: " ").first(where: { $0.hasSuffix("%") }) {
            sample.disk = Double(percentField.dropLast()) ?? 0
        }
        if let uptime = sections["uptime"]?.first {
            sample.uptime = Double(uptime.trimmingCharacters(in: .whitespaces)) ?? 0
        }
        return sample
    }

    // MARK: 解析细节

    static func split(_ text: String) -> [String: [String]] {
        var result: [String: [String]] = [:]
        var current = ""
        for raw in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(raw)
            if line.hasPrefix("@@") {
                current = String(line.dropFirst(2))
                result[current] = []
            } else if !current.isEmpty {
                result[current, default: []].append(line)
            }
        }
        return result
    }

    private static func cpuCounters(_ line: String) -> (idle: Double, total: Double)? {
        let values = line.split(separator: " ").dropFirst().compactMap { Double($0) }
        guard values.count >= 4 else { return nil }
        let idle = values[3] + (values.count > 4 ? values[4] : 0)
        return (idle, values.reduce(0, +))
    }

    private static func deltaCPU(_ a: String, _ b: String) -> Double? {
        guard let first = cpuCounters(a), let second = cpuCounters(b) else { return nil }
        let total = second.total - first.total
        let idle = second.idle - first.idle
        guard total > 0 else { return nil }
        return max(0, min(100, (1 - idle / total) * 100))
    }

    private static func kilobytes(_ line: String) -> Double? {
        let parts = line.split(separator: " ")
        guard parts.count >= 2 else { return nil }
        return Double(parts[1])
    }
}

enum ServiceCollector {
    static let script = """
    export LC_ALL=C
    echo '@@systemd'
    systemctl list-units --type=service --all --no-legend --no-pager --plain 2>/dev/null | head -400
    echo '@@docker'
    docker ps -a --format '{{.Names}}\t{{.State}}\t{{.Status}}\t{{.Image}}' 2>/dev/null || sudo -n docker ps -a --format '{{.Names}}\t{{.State}}\t{{.Status}}\t{{.Image}}' 2>/dev/null
    """

    static func collect(_ session: SSHSession) async throws -> [ServiceItem] {
        let result = try await session.run(script, timeout: 25)
        return parse(result.stdout)
    }

    static func parse(_ text: String) -> [ServiceItem] {
        var items: [ServiceItem] = []
        var section = ""
        for raw in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(raw)
            if line.hasPrefix("@@") {
                section = String(line.dropFirst(2))
                continue
            }
            if section == "systemd" {
                guard !line.hasPrefix("●"), !line.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
                let fields = line.split(separator: " ", maxSplits: 4, omittingEmptySubsequences: true).map(String.init)
                guard fields.count >= 4, fields[0].hasSuffix(".service") else { continue }
                let active = fields[2]
                let sub = fields[3]
                let state: ServiceState = (active == "failed" || sub == "failed")
                    ? .failed
                    : (active == "active" ? .running : .stopped)
                items.append(ServiceItem(
                    kind: .systemd,
                    name: String(fields[0].dropLast(".service".count)),
                    state: state,
                    detail: fields.count > 4 ? fields[4] : ""
                ))
            } else if section == "docker" {
                let fields = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
                guard fields.count >= 3 else { continue }
                let state: ServiceState = fields[1] == "running"
                    ? .running
                    : (fields[1] == "restarting" ? .failed : .stopped)
                items.append(ServiceItem(kind: .docker, name: fields[0], state: state, detail: fields[2]))
            }
        }
        return items.sorted { lhs, rhs in
            if lhs.kind != rhs.kind { return lhs.kind.rawValue < rhs.kind.rawValue }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }
}
