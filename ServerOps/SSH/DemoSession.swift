import Foundation

/// 演示会话：不连任何服务器，返回一组稳定的假数据。
/// 用途只有一个——App Store 审核员没有你的服务器，必须能在「演示服务器」里走通全部页面。
final class DemoSession: SSHSession {
    let profileID: UUID
    private(set) var isConnected = false
    private static let started = Date()

    init(profile: ServerProfile) {
        self.profileID = profile.id
    }

    func connect(timeout: TimeInterval) async throws {
        try await Task.sleep(nanoseconds: 200_000_000)
        isConnected = true
    }

    func close() async { isConnected = false }

    func run(_ command: String, timeout: TimeInterval) async throws -> CommandResult {
        try await Task.sleep(nanoseconds: 250_000_000)
        let out: String
        if command.contains("/proc/stat") { out = Self.metricsScript }
        else if command.contains("systemctl list-units") { out = Self.servicesScript }
        else if command.contains("ps -eo") { out = Self.processText }
        else if command.contains("ss -tulpn") || command.contains("netstat -tulpn") { out = Self.portText }
        else if command.contains("nginx -v") { out = Self.nginxText }
        else if command.contains("journalctl") { out = Self.logText }
        else if command.contains("ls -la") { out = Self.fileText }
        else { out = "" }
        return CommandResult(stdout: out, stderr: "", exitCode: 0)
    }

    // MARK: 假数据

    private static var metricsScript: String {
        let t = Date().timeIntervalSince1970
        let cpu = 0.35 + 0.25 * abs(sin(t / 180))
        let user = Int(cpu * 800)
        let system = Int(cpu * 200)
        let idle = Int((8000 - user - system))
        let load = 1.2 + 0.9 * abs(sin(t / 240))
        return """
        @@cpu1
        cpu  \(user) 0 \(system) \(idle) 120 0 0 0 0 0
        @@cpu2
        cpu  \(user + 90) 0 \(system + 30) \(idle + 780) 120 0 0 0 0 0
        @@mem
        MemTotal:       16384000 kB
        MemFree:         1200000 kB
        MemAvailable:    5100000 kB
        Buffers:          320000 kB
        @@load
        \(String(format: "%.2f %.2f %.2f", load, load * 0.9, load * 0.8)) 2/486 90211
        @@cores
        8
        @@disk
        /dev/vda1 102400000 59231200 43168700 58% /
        @@uptime
        \(Int(Date().timeIntervalSince(started)) + 86400 * 37)
        """
    }

    private static var servicesScript: String {
        // 目标：82 个服务、44 个运行中、3 个失败——和商店截图上的数字一致。
        var names: [String] = ["nginx", "docker", "ssh", "cron", "redis-server", "postgresql", "php8.2-fpm",
                               "mysql", "fail2ban", "ufw", "systemd-journald", "logrotate", "certbot", "supervisor",
                               "node-app", "gunicorn", "celery", "rabbitmq-server", "elasticsearch", "filebeat",
                               "node-exporter", "prometheus", "grafana-server", "backup-daily", "webhook-worker"]
        while names.count < 70 { names.append("worker@\(names.count - 24)") }

        var lines: [String] = []
        for (index, name) in names.enumerated() {
            let state: String
            if index == 5 || index == 23 || index == 51 { state = "failed" }
            else if index % 2 == 0 { state = "active" }
            else { state = "inactive" }
            let sub = state == "active" ? "running" : (state == "failed" ? "failed" : "dead")
            lines.append("\(name).service loaded \(state) \(sub) \(name) daemon")
        }

        let docker = (1...12).map { i -> String in
            let services = ["web", "api", "db", "cache", "queue", "proxy", "metrics", "worker", "cron", "s3", "search", "log"]
            let name = "app-\(services[i - 1])"
            let running = i <= 9
            return "\(name)\t\(running ? "running" : "exited")\t\(running ? "Up 3 days" : "Exited (0) 2 days ago")\tghcr.io/acme/\(services[i - 1]):1.4"
        }.joined(separator: "\n")

        return "@@systemd\n" + lines.joined(separator: "\n") + "\n@@docker\n" + docker
    }

    private static var processText: String {
        """
            PID USER     %CPU %MEM COMMAND
           2211 www-data 23.4  6.1 php-fpm
           1042 mysql    18.7 21.4 mysqld
            889 root      9.2  1.1 dockerd
           3320 redis     6.4  0.6 redis-server
           1180 root      4.1  0.9 nginx
           4410 deploy    3.2  2.2 node
           5512 root      2.8  0.4 sshd
           6601 www-data  1.9  1.8 php-fpm
           7720 root      1.1  0.2 cron
        """
    }

    private static var portText: String {
        """
        tcp   LISTEN 0 4096   0.0.0.0:22     0.0.0.0:*  users:(("sshd",pid=551,fd=3))
        tcp   LISTEN 0 511    0.0.0.0:80     0.0.0.0:*  users:(("nginx",pid=1180,fd=6))
        tcp   LISTEN 0 511    0.0.0.0:443    0.0.0.0:*  users:(("nginx",pid=1180,fd=7))
        tcp   LISTEN 0 128    127.0.0.1:3306 0.0.0.0:*  users:(("mysqld",pid=1042,fd=21))
        tcp   LISTEN 0 128    0.0.0.0:6379   0.0.0.0:*  users:(("redis-server",pid=3320,fd=6))
        tcp   LISTEN 0 128    0.0.0.0:3000   0.0.0.0:*  users:(("node",pid=4410,fd=20))
        udp   UNCONN 0 0      0.0.0.0:53     0.0.0.0:*  users:(("systemd-resolve",pid=721,fd=12))
        """
    }

    private static var nginxText: String {
        """
        @@v
        nginx version: nginx/1.24.0 (Ubuntu)
        @@a
        active
        @@t
        nginx: the configuration file /etc/nginx/nginx.conf syntax is ok
        nginx: configuration file /etc/nginx/nginx.conf test is successful
        @@s
        api.example.com
        www.example.com
        status.example.com
        """
    }

    private static var logText: String {
        """
        2026-12-11T09:12:03+0800 sshd[5512]: Failed password for root from 45.9.20.11 port 51234 ssh2
        2026-12-11T09:12:41+0800 sshd[5513]: Invalid user admin from 45.9.20.11 port 51300
        2026-12-11T09:13:02+0800 kernel: [12345.6] TCP: request_sock_TCP: Possible SYN flooding on port 80
        2026-12-11T09:14:20+0800 nginx[1180]: 2026/12/11 09:14:20 [error] 1180#1180: upstream timed out
        2026-12-11T09:15:55+0800 systemd[1]: redis-server.service: Failed with result 'exit-code'.
        """
    }

    private static var fileText: String {
        """
        drwxr-xr-x  5 root root     4096 2026-12-10 22:14 app
        drwxr-xr-x  2 root root     4096 2026-12-11 08:00 backup
        -rw-r--r--  1 root root     1204 2026-12-09 11:20 nginx.conf
        -rw-r--r--  1 root root  8421002 2026-12-08 03:02 access.log
        -rw-------  1 root root     2048 2026-12-11 09:01 .env
        """
    }
}
