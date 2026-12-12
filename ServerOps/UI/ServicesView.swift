import SwiftUI

struct ServicesView: View {
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var filter: Filter = .all

    enum Filter: String, CaseIterable, Identifiable {
        case all = "全部"
        case running = "运行中"
        case failed = "失败"
        case stopped = "已停止"
        var id: String { rawValue }

        var state: ServiceState? {
            switch self {
            case .all: return nil
            case .running: return .running
            case .failed: return .failed
            case .stopped: return .stopped
            }
        }
    }

    private var items: [ServiceItem] {
        model.currentServices
    }

    private var filtered: [ServiceItem] {
        items.filter { item in
            if let state = filter.state, item.state != state { return false }
            if query.trimmingCharacters(in: .whitespaces).isEmpty { return true }
            return item.name.localizedCaseInsensitiveContains(query)
        }
    }

    private var running: Int { items.filter { $0.state == .running }.count }
    private var failed: Int { items.filter { $0.state == .failed }.count }

    var body: some View {
        List {
            Section {
                summary
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                    .listRowBackground(Color.clear)
            }

            Section {
                Picker("筛选", selection: $filter) {
                    ForEach(Filter.allCases) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 8, trailing: 16))
                .listRowBackground(Color.clear)
            }

            if filtered.isEmpty {
                Section {
                    Text(items.isEmpty ? "下拉刷新获取服务列表" : "没有匹配的服务")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } else {
                Section {
                    ForEach(filtered) { item in
                        row(item)
                    }
                } header: {
                    Text("\(filtered.count) 个服务")
                }
            }
        }
        .listStyle(.insetGrouped)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "搜索服务名")
        .navigationTitle("应用")
        .refreshable { await model.refreshAll() }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(running)")
                    .font(.system(size: 40, weight: .bold, design: .rounded))
                    .monospacedDigit()
                Text("/ \(items.count) 运行中")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                Spacer()
                if failed > 0 {
                    Label("\(failed) 失败", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.red)
                }
            }
            ProgressView(value: items.isEmpty ? 0 : Double(running) / Double(items.count))
                .tint(.green)
            HStack(spacing: 14) {
                legend(color: .green, text: "运行中 \(running)")
                legend(color: .red, text: "失败 \(failed)")
                legend(color: .gray, text: "已停止 \(items.count - running - failed)")
            }
        }
        .padding(16)
        .background(.background, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func legend(color: Color, text: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(text).font(.caption2).foregroundStyle(.secondary)
        }
    }

    private func row(_ item: ServiceItem) -> some View {
        HStack(spacing: 12) {
            Circle()
                .fill(color(for: item.state))
                .frame(width: 9, height: 9)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                Text(item.detail.isEmpty ? item.kind.label : item.detail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Text(item.kind == .docker ? "Docker" : "systemd")
                .font(.system(size: 10, weight: .semibold))
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(Color.secondary.opacity(0.12), in: Capsule())
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }

    private func color(for state: ServiceState) -> Color {
        switch state {
        case .running: return .green
        case .failed: return .red
        case .stopped: return .gray
        }
    }
}
