import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct FilesView: View {
    @Environment(AppModel.self) private var model
    @State private var path = "/root"
    @State private var entries: [RemoteEntry] = []
    @State private var error: String?
    @State private var loading = false
    @State private var busy: String?
    @State private var shareItem: ShareItem?
    @State private var importing = false
    @State private var creatingFolder = false
    @State private var newFolderName = ""
    @State private var renaming: RemoteEntry?
    @State private var renameText = ""

    var body: some View {
        List {
            Section {
                Text(path)
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
            }

            if let busy {
                Section { HStack { ProgressView(); Text(busy).font(.footnote) } }
            }

            Section {
                Button {
                    Task { await open("..") }
                } label: {
                    Label("上级目录", systemImage: "arrow.up.left")
                        .font(.subheadline)
                }

                ForEach(entries) { entry in
                    Button {
                        Task { await open(entry.name) }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: entry.isDirectory ? "folder.fill" : "doc.text")
                                .foregroundStyle(entry.isDirectory ? Color.blue : .secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.name).font(.subheadline).lineLimit(1)
                                Text(entry.isDirectory ? "目录" : ByteCountFormatter.string(fromByteCount: entry.size, countStyle: .file) + " · " + entry.modified)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                    }
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            Task { await delete(entry) }
                        } label: { Label("删除", systemImage: "trash") }

                        Button {
                            renameText = entry.name
                            renaming = entry
                        } label: { Label("重命名", systemImage: "pencil") }
                        .tint(.orange)
                    }
                }
            } header: {
                Text("\(entries.count) 项")
            }
        }
        .overlay {
            if loading && entries.isEmpty { ProgressView() }
            else if let error, entries.isEmpty {
                ContentUnavailableView("打不开这个目录", systemImage: "folder.badge.questionmark", description: Text(error))
            }
        }
        .navigationTitle("文件")
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { importing = true } label: { Image(systemName: "square.and.arrow.up") }
                Button { creatingFolder = true } label: { Image(systemName: "folder.badge.plus") }
                Button { Task { await load() } } label: { Image(systemName: "arrow.clockwise") }
            }
        }
        .task { await load() }
        .refreshable { await load() }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.data], allowsMultipleSelection: false) { result in
            Task { await upload(result) }
        }
        .alert("新建文件夹", isPresented: $creatingFolder) {
            TextField("名称", text: $newFolderName)
            Button("取消", role: .cancel) { newFolderName = "" }
            Button("创建") { Task { await makeDirectory() } }
        }
        .alert("重命名", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("新名称", text: $renameText)
            Button("取消", role: .cancel) { renaming = nil }
            Button("确定") { Task { await rename() } }
        }
        .sheet(item: $shareItem) { item in
            ShareSheet(url: item.url)
        }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            let session = try await model.activeSession()
            entries = try await FileBrowser.list(session, path: path)
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func open(_ name: String) async {
        if name == ".." {
            let components = path.split(separator: "/").dropLast()
            path = "/" + components.joined(separator: "/")
            if path.isEmpty { path = "/" }
            await load()
            return
        }
        guard let entry = entries.first(where: { $0.name == name }) else { return }
        let target = (path as NSString).appendingPathComponent(name)
        if entry.isDirectory {
            path = target
            await load()
        } else {
            await download(target, name: name)
        }
    }

    private func download(_ remotePath: String, name: String) async {
        busy = "下载 \(name)…"
        defer { busy = nil }
        do {
            let session = try await model.activeSession()
            let data = try await FileBrowser.read(session, path: remotePath)
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
            try data.write(to: url, options: .atomic)
            shareItem = ShareItem(url: url)
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func upload(_ result: Result<[URL], Error>) async {
        guard case .success(let urls) = result, let url = urls.first else { return }
        busy = "上传 \(url.lastPathComponent)…"
        defer { busy = nil }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            let session = try await model.activeSession()
            let target = (path as NSString).appendingPathComponent(url.lastPathComponent)
            try await FileBrowser.write(session, path: target, data: data)
            await load()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func delete(_ entry: RemoteEntry) async {
        busy = "删除 \(entry.name)…"
        defer { busy = nil }
        do {
            let session = try await model.activeSession()
            let target = (path as NSString).appendingPathComponent(entry.name)
            try await FileBrowser.remove(session, path: target)
            await load()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func makeDirectory() async {
        let name = newFolderName.trimmingCharacters(in: .whitespaces)
        newFolderName = ""
        guard !name.isEmpty else { return }
        do {
            let session = try await model.activeSession()
            let target = (path as NSString).appendingPathComponent(name)
            try await FileBrowser.makeDirectory(session, path: target)
            await load()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func rename() async {
        guard let entry = renaming else { return }
        let name = renameText.trimmingCharacters(in: .whitespaces)
        renaming = nil
        guard !name.isEmpty, name != entry.name else { return }
        do {
            let session = try await model.activeSession()
            let from = (path as NSString).appendingPathComponent(entry.name)
            let to = (path as NSString).appendingPathComponent(name)
            try await FileBrowser.rename(session, from: from, to: to)
            await load()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

struct ShareItem: Identifiable {
    let id = UUID()
    let url: URL
}

struct ShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
