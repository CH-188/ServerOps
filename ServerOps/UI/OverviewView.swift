import Charts
import SwiftUI

struct OverviewView: View {
    @Environment(AppModel.self) private var model
    @State private var metric: MetricKind = .cpu

    private enum MetricKind: String, CaseIterable, Identifiable {
        case cpu = "CPU"
        case memory = "内存"
        var id: String { rawValue }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                serverPicker
                healthCard
                metricGrid
                chartCard
                footer
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("概览")
        .refreshable { await model.refreshAll() }
        .overlay {
            if model.servers.isEmpty {
                ContentUnavailableView("还没有服务器", systemImage: "server.rack", description: Text("到「设置」里添加一台，或先用演示服务器看看"))
            }
        }
    }

    private var serverPicker: some View {
        HStack {
            Menu {
                ForEach(model.servers) { server in
                    Button {
                        model.select(server.id)
                    } label: {
                        if server.id == model.selectedID {
                            Label(server.name, systemImage: "checkmark")
                        } else {
                            Text(server.name)
                        }
                    }
                }
            } label: {
                HStack(spacing: 8) {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 8, height: 8)
                    Text(model.selected?.name ?? "选择服务器")
                        .font(.headline)
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            if model.isRefreshing {
                ProgressView()
            } else {
                Button {
                    Task { await model.refreshAll() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
            }
        }
        .padding(.top, 8)
    }

    private var statusColor: Color {
        if model.lastError != nil { return .red }
        guard model.sample != nil else { return .gray }
        return .green
    }

    private var healthCard: some View {
        HStack(spacing: 20) {
            ZStack {
                Circle()
                    .stroke(Color.secondary.opacity(0.15), lineWidth: 12)
                Circle()
                    .trim(from: 0, to: CGFloat(model.health) / 100)
                    .stroke(healthColor, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                VStack(spacing: 0) {
                    Text("\(model.health)")
                        .font(.system(size: 34, weight: .bold, design: .rounded))
                    Text(HealthScore.grade(model.health))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 110, height: 110)
            .padding(.vertical, 6)

            VStack(alignment: .leading, spacing: 8) {
                Text("健康分")
                    .font(.subheadline.weight(.semibold))
                Text(summary)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let error = model.lastError {
                    Text(error)
                        .font(.caption2)
                        .foregroundStyle(.red)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        .background(.background, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var summary: String {
        guard let sample = model.sample else { return "下拉刷新，或点右上角重新采集" }
        let failed = model.failedServices.count
        let up = format(uptime: sample.uptime)
        if failed > 0 { return "\(failed) 个服务失败 · 已运行 \(up)" }
        return "指标正常 · 已运行 \(up)"
    }

    private var healthColor: Color {
        switch model.health {
        case 90...: return .green
        case 75..<90: return .blue
        case 60..<75: return .orange
        default: return .red
        }
    }

    private var metricGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            MetricCard(title: "CPU", value: model.sample.map { String(format: "%.0f%%", $0.cpu) } ?? "--",
                       detail: "\(model.sample?.cores ?? 0) 核", progress: (model.sample?.cpu ?? 0) / 100, tint: .orange)
            MetricCard(title: "内存", value: model.sample.map { String(format: "%.0f%%", $0.memory) } ?? "--",
                       detail: "物理内存占用", progress: (model.sample?.memory ?? 0) / 100, tint: .purple)
            MetricCard(title: "负载", value: model.sample.map { String(format: "%.2f", $0.load1) } ?? "--",
                       detail: loadDetail, progress: loadProgress, tint: .teal)
            MetricCard(title: "磁盘", value: model.sample.map { String(format: "%.0f%%", $0.disk) } ?? "--",
                       detail: "根分区 /", progress: (model.sample?.disk ?? 0) / 100, tint: .blue)
        }
    }

    private var loadDetail: String {
        guard let sample = model.sample else { return "1 分钟" }
        return String(format: "5 分钟 %.2f · 15 分钟 %.2f", sample.load5, sample.load15)
    }

    private var loadProgress: Double {
        guard let sample = model.sample, sample.cores > 0 else { return 0 }
        return min(1, sample.load1 / Double(sample.cores))
    }

    private var chartCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("历史采样")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Picker("指标", selection: $metric) {
                    ForEach(MetricKind.allCases) { kind in
                        Text(kind.rawValue).tag(kind)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 140)
            }

            if model.currentHistory.isEmpty {
                Text("还没有采样数据")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 120)
            } else {
                Chart(model.currentHistory) { sample in
                    AreaMark(
                        x: .value("时间", sample.date),
                        y: .value(metric.rawValue, metric == .cpu ? sample.cpu : sample.memory)
                    )
                    .foregroundStyle(
                        LinearGradient(colors: [(metric == .cpu ? Color.orange : Color.purple).opacity(0.35), .clear],
                                       startPoint: .top, endPoint: .bottom)
                    )
                    LineMark(
                        x: .value("时间", sample.date),
                        y: .value(metric.rawValue, metric == .cpu ? sample.cpu : sample.memory)
                    )
                    .foregroundStyle(metric == .cpu ? Color.orange : Color.purple)
                    .interpolationMethod(.catmullRom)
                }
                .chartYScale(domain: 0.0...100.0)
                .frame(height: 160)
            }

            Text("本地保留最近 672 条（15 分钟一条约 7 天），不上传任何数据")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .background(.background, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var footer: some View {
        HStack {
            Text(lastRefreshText)
            Spacer()
            Text("\(model.currentHistory.count) 个采样点")
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
    }

    private var lastRefreshText: String {
        guard let date = model.lastRefresh else { return "尚未刷新" }
        return "上次刷新 " + date.formatted(date: .omitted, time: .shortened)
    }

    private func format(uptime: TimeInterval) -> String {
        let days = Int(uptime) / 86400
        let hours = (Int(uptime) % 86400) / 3600
        if days > 0 { return "\(days) 天 \(hours) 小时" }
        return "\(hours) 小时"
    }
}

struct MetricCard: View {
    var title: String
    var value: String
    var detail: String
    var progress: Double
    var tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 28, weight: .semibold, design: .rounded))
                .monospacedDigit()
            Text(detail)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(tint.opacity(0.15))
                    Capsule().fill(tint).frame(width: geo.size.width * min(1, max(0, progress)))
                }
            }
            .frame(height: 6)
        }
        .padding(14)
        .background(.background, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}
