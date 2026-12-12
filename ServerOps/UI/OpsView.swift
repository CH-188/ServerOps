import SwiftUI

struct OpsView: View {
    var body: some View {
        List {
            Section("查看") {
                NavigationLink { ProcessListView() } label: {
                    OpsRow(icon: "list.bullet.rectangle", color: .blue, title: "进程", subtitle: "按 CPU 排序，前 40 个")
                }
                NavigationLink { PortListView() } label: {
                    OpsRow(icon: "network", color: .teal, title: "监听端口", subtitle: "ss / netstat 实时结果")
                }
                NavigationLink { NginxView() } label: {
                    OpsRow(icon: "globe", color: .green, title: "Nginx", subtitle: "版本、配置检查、站点")
                }
                NavigationLink { LogView() } label: {
                    OpsRow(icon: "doc.text.magnifyingglass", color: .orange, title: "日志", subtitle: "系统错误日志，最近 120 条")
                }
            }
            Section("操作") {
                NavigationLink { ConsoleView() } label: {
                    OpsRow(icon: "terminal", color: .indigo, title: "SSH 终端", subtitle: "逐条执行命令，支持 cd 与管道")
                }
                NavigationLink { FilesView() } label: {
                    OpsRow(icon: "folder", color: .brown, title: "文件管理", subtitle: "浏览、下载、上传、删除")
                }
            }
            Section {
                Text("所有操作都走同一条 SSH 连接，不经过任何中转服务器。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("运维")
    }
}

struct OpsRow: View {
    var icon: String
    var color: Color
    var title: String
    var subtitle: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(color, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.medium))
                Text(subtitle).font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}

// MARK: - 进程

struct ProcessListView: View {
    @Environment(AppModel.self) private var model
    @State private var items: [ProcessItem] = []
    @State private var error: String?
    @State private var loading = false

    var body: some View {
        List {
            ForEach(items) { item in
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.command).font(.subheadline.weight(.medium)).lineLimit(1)
                        Text("PID \(item.id) · \(item.user)").font(.caption2).foregroundStyle(.secondary)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(String(format: "%.1f%%", item.cpu)).font(.caption.weight(.semibold)).foregroundStyle(.orange)
                        Text(String(format: "%.1f%%", item.memory)).font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .overlay { stateOverlay }
        .navigationTitle("进程")
        .task { await load() }
        .refreshable { await load() }
    }

    @ViewBuilder private var stateOverlay: some View {
        if loading && items.isEmpty { ProgressView() }
        else if let error, items.isEmpty { ContentUnavailableView("读取失败", systemImage: "exclamationmark.triangle", description: Text(error)) }
        else if items.isEmpty { ContentUnavailableView("暂无数据", systemImage: "list.bullet") }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            let session = try await model.activeSession()
            items = try await OpsCollector.processes(session)
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}

// MARK: - 端口

struct PortListView: View {
    @Environment(AppModel.self) private var model
    @State private var items: [PortItem] = []
    @State private var error: String?
    @State private var loading = false

    var body: some View {
        List {
            ForEach(items) { item in
                HStack(spacing: 12) {
                    Text(item.proto.uppercased())
                        .font(.system(size: 10, weight: .bold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(Color.blue.opacity(0.12), in: Capsule())
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.address).font(.subheadline.monospaced()).lineLimit(1)
                        Text(item.process).font(.caption2).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
            }
        }
        .overlay { stateOverlay }
        .navigationTitle("监听端口")
        .task { await load() }
        .refreshable { await load() }
    }

    @ViewBuilder private var stateOverlay: some View {
        if loading && items.isEmpty { ProgressView() }
        else if let error, items.isEmpty { ContentUnavailableView("读取失败", systemImage: "exclamationmark.triangle", description: Text(error)) }
        else if items.isEmpty { ContentUnavailableView("没有监听的端口", systemImage: "network.slash") }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            let session = try await model.activeSession()
            items = try await OpsCollector.ports(session)
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}

// MARK: - Nginx

struct NginxView: View {
    @Environment(AppModel.self) private var model
    @State private var info: NginxInfo?
    @State private var error: String?
    @State private var loading = false

    var body: some View {
        List {
            if let info {
                Section("状态") {
                    LabeledContent("安装", value: info.installed ? info.version : "未检测到")
                    LabeledContent("服务", value: info.active ? "运行中" : "未运行")
                    LabeledContent("配置检查", value: info.testOK ? "通过" : "有错误")
                }
                if !info.testMessage.isEmpty {
                    Section("nginx -t") {
                        Text(info.testMessage)
                            .font(.footnote.monospaced())
                            .textSelection(.enabled)
                    }
                }
                Section("已启用站点") {
                    if info.sites.isEmpty {
                        Text("没有读到 /etc/nginx/sites-enabled").font(.footnote).foregroundStyle(.secondary)
                    } else {
                        ForEach(info.sites, id: \.self) { site in
                            Text(site).font(.subheadline.monospaced())
                        }
                    }
                }
            }
        }
        .overlay {
            if loading && info == nil { ProgressView() }
            else if let error, info == nil { ContentUnavailableView("读取失败", systemImage: "exclamationmark.triangle", description: Text(error)) }
        }
        .navigationTitle("Nginx")
        .task { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            let session = try await model.activeSession()
            info = try await OpsCollector.nginx(session)
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}

// MARK: - 日志

struct LogView: View {
    @Environment(AppModel.self) private var model
    @State private var items: [LogEntry] = []
    @State private var error: String?
    @State private var loading = false

    var body: some View {
        List {
            ForEach(items) { entry in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(entry.level.uppercased())
                            .font(.system(size: 10, weight: .bold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(entry.level == "error" ? Color.red.opacity(0.15) : Color.gray.opacity(0.15), in: Capsule())
                            .foregroundStyle(entry.level == "error" ? .red : .secondary)
                        Text(entry.time).font(.caption2.monospaced()).foregroundStyle(.secondary)
                        Spacer()
                    }
                    Text(entry.message)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                }
                .padding(.vertical, 2)
            }
        }
        .overlay {
            if loading && items.isEmpty { ProgressView() }
            else if let error, items.isEmpty { ContentUnavailableView("读取失败", systemImage: "exclamationmark.triangle", description: Text(error)) }
            else if items.isEmpty { ContentUnavailableView("没有日志", systemImage: "doc.text") }
        }
        .navigationTitle("日志")
        .task { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            let session = try await model.activeSession()
            items = try await OpsCollector.logs(session)
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}
