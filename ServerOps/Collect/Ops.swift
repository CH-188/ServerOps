import Foundation

enum OpsCollector {
    static func processes(_ session: SSHSession) async throws -> [ProcessItem] {
        let result = try await session.run("export LC_ALL=C; ps -eo pid,user,pcpu,pmem,comm --sort=-pcpu | head -40", timeout: 15)
        return parseProcesses(result.stdout)
    }

    static func ports(_ session: SSHSession) async throws -> [PortItem] {
        let command = "export LC_ALL=C; (ss -tulpnH 2>/dev/null || (ss -tulpn 2>/dev/null | tail -n +2) || (netstat -tulpn 2>/dev/null | tail -n +3))"
        let result = try await session.run(command, timeout: 15)
        return parsePorts(result.stdout)
    }

    static func nginx(_ session: SSHSession) async throws -> NginxInfo {
        let command = """
        echo '@@v'; nginx -v 2>&1
        echo '@@a'; systemctl is-active nginx 2>/dev/null
        echo '@@t'; nginx -t 2>&1
        echo '@@s'; ls /etc/nginx/sites-enabled 2>/dev/null; ls /etc/nginx/conf.d 2>/dev/null
        """
        let result = try await session.run(command, timeout: 15)
        return parseNginx(result.stdout)
    }

    static func logs(_ session: SSHSession, unit: String? = nil, lines: Int = 120) async throws -> [LogEntry] {
        let scope = unit.map { "-u \($0.shellQuoted)" } ?? "-p 3"
        let command = "export LC_ALL=C; journalctl \(scope) -n \(lines) --no-pager -o short-iso 2>/dev/null || tail -n \(lines) /var/log/messages 2>/dev/null"
        let result = try await session.run(command, timeout: 25)
        return parseLogs(result.stdout)
    }

    // MARK: 解析

    static func parseProcesses(_ text: String) -> [ProcessItem] {
        var items: [ProcessItem] = []
        for (index, raw) in text.split(separator: "\n").enumerated() {
            guard index > 0 else { continue }
            let fields = raw.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
            guard fields.count >= 5, let pid = Int(fields[0]) else { continue }
            items.append(ProcessItem(
                id: pid,
                user: fields[1],
                cpu: Double(fields[2]) ?? 0,
                memory: Double(fields[3]) ?? 0,
                command: fields[4...].joined(separator: " ")
            ))
        }
        return items
    }

    static func parsePorts(_ text: String) -> [PortItem] {
        var items: [PortItem] = []
        var seen = Set<String>()
        for raw in text.split(separator: "\n") {
            let line = String(raw).trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("Netid"), !line.hasPrefix("Active"), !line.hasPrefix("Proto") else { continue }
            let fields = line.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
            guard fields.count >= 5 else { continue }
            let proto = fields[0]
            guard proto == "tcp" || proto == "udp" || proto.hasPrefix("tcp") || proto.hasPrefix("udp") else { continue }

            let address = fields.first { $0.contains(":") && $0 != "*:*" } ?? fields[4]
            var process = ""
            if let userField = fields.first(where: { $0.contains("users:((") }) {
                process = processName(userField)
            } else if let last = fields.last, last.contains("/") {
                process = last.split(separator: "/").last.map(String.init) ?? ""
            }
            let item = PortItem(proto: proto, address: address, process: process.isEmpty ? "-" : process)
            if seen.insert(item.id).inserted { items.append(item) }
        }
        return items
    }

    private static func processName(_ raw: String) -> String {
        guard let open = raw.range(of: "((\""), let close = raw.range(of: "\"", range: open.upperBound..<raw.endIndex) else { return "" }
        return String(raw[open.upperBound..<close.lowerBound])
    }

    static func parseNginx(_ text: String) -> NginxInfo {
        var info = NginxInfo()
        let sections = MetricCollector.split(text)
        if let version = sections["v"]?.joined(separator: " "), version.contains("nginx version") {
            info.installed = true
            if let range = version.range(of: "nginx/") {
                info.version = String(version[range.upperBound...].prefix { $0 != " " && $0 != "," })
            }
        }
        info.active = (sections["a"]?.first?.trimmingCharacters(in: .whitespaces) ?? "") == "active"
        if let test = sections["t"]?.joined(separator: "\n"), !test.isEmpty {
            info.testOK = test.contains("test is successful") || test.contains("syntax is ok")
            info.testMessage = test
        }
        var sites: [String] = []
        for line in sections["s"] ?? [] {
            let name = line.trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty, !name.hasPrefix("total") else { continue }
            sites.append(name)
        }
        info.sites = Array(Set(sites)).sorted()
        return info
    }

    static func parseLogs(_ text: String) -> [LogEntry] {
        var items: [LogEntry] = []
        for raw in text.split(separator: "\n") {
            let line = String(raw)
            guard !line.hasPrefix("--"), !line.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
            let parts = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true).map(String.init)
            let time = parts.first ?? ""
            let rest = parts.count > 2 ? parts[2] : (parts.count > 1 ? parts[1] : line)
            let level = line.lowercased().contains("error") || line.lowercased().contains("failed")
                ? "error"
                : (line.lowercased().contains("warn") ? "warn" : "info")
            items.append(LogEntry(time: time, level: level, message: rest))
        }
        return items
    }
}

enum FileBrowser {
    static func list(_ session: SSHSession, path: String) async throws -> [RemoteEntry] {
        let command = "export LC_ALL=C; ls -la --time-style=long-iso \(path.shellQuoted) 2>&1"
        let result = try await session.run(command, timeout: 15)
        if result.stdout.contains("No such file") || result.stdout.contains("Permission denied") {
            throw SSHError.serverRejected(result.stdout.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return parse(result.stdout)
    }

    static func parse(_ text: String) -> [RemoteEntry] {
        var entries: [RemoteEntry] = []
        for raw in text.split(separator: "\n") {
            let line = String(raw)
            let first = line.first ?? " "
            guard "-dlcbsp".contains(first) else { continue }
            let fields = line.split(separator: " ", maxSplits: 7, omittingEmptySubsequences: true).map(String.init)
            guard fields.count >= 8 else { continue }
            let name = fields[7]
            guard name != "." , name != ".." else { continue }
            entries.append(RemoteEntry(
                name: name,
                isDirectory: first == "d",
                size: Int64(fields[4]) ?? 0,
                modified: "\(fields[5]) \(fields[6])",
                permissions: fields[0]
            ))
        }
        return entries.sorted {
            if $0.isDirectory != $1.isDirectory { return $0.isDirectory }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    static func read(_ session: SSHSession, path: String) async throws -> Data {
        let command = "base64 -w0 \(path.shellQuoted) 2>/dev/null || base64 \(path.shellQuoted)"
        let result = try await session.run(command, timeout: 60)
        let cleaned = result.stdout.replacingOccurrences(of: "\n", with: "").replacingOccurrences(of: "\r", with: "")
        return Data(base64Encoded: cleaned) ?? Data()
    }

    static func write(_ session: SSHSession, path: String, data: Data) async throws {
        let encoded = data.base64EncodedString()
        try await session.run(": > \(path.shellQuoted)", timeout: 10)
        var index = encoded.startIndex
        while index < encoded.endIndex {
            let end = encoded.index(index, offsetBy: min(60_000, encoded.distance(from: index, to: encoded.endIndex)))
            let chunk = String(encoded[index..<end])
            let command = "printf '%s' \(chunk.shellQuoted) | base64 -d >> \(path.shellQuoted)"
            let result = try await session.run(command, timeout: 30)
            if result.exitCode != 0 { throw SSHError.serverRejected(result.stderr) }
            index = end
        }
    }

    static func remove(_ session: SSHSession, path: String) async throws {
        _ = try await session.run("rm -rf \(path.shellQuoted)", timeout: 15)
    }

    static func rename(_ session: SSHSession, from: String, to: String) async throws {
        _ = try await session.run("mv \(from.shellQuoted) \(to.shellQuoted)", timeout: 15)
    }

    static func makeDirectory(_ session: SSHSession, path: String) async throws {
        _ = try await session.run("mkdir -p \(path.shellQuoted)", timeout: 15)
    }
}
