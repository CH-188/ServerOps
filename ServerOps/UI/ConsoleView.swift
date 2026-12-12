import SwiftUI

struct ConsoleView: View {
    @Environment(AppModel.self) private var model
    @State private var output: [String] = ["连接到服务器后即可执行命令。", "试试：uptime、df -h、systemctl status nginx", ""]
    @State private var command = ""
    @State private var workingDirectory = "~"
    @State private var running = false

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(Array(output.enumerated()), id: \.offset) { index, line in
                            Text(line)
                                .font(.system(.caption, design: .monospaced))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .textSelection(.enabled)
                                .id(index)
                        }
                    }
                    .padding(12)
                }
                .onChange(of: output.count) { _, _ in
                    withAnimation { proxy.scrollTo(output.count - 1, anchor: .bottom) }
                }
            }
            .background(Color.black.opacity(0.92))
            .foregroundStyle(.green)

            HStack(spacing: 8) {
                Text(workingDirectory)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                TextField("输入命令", text: $command)
                    .font(.system(.body, design: .monospaced))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onSubmit { Task { await run() } }
                Button {
                    Task { await run() }
                } label: {
                    Image(systemName: running ? "hourglass" : "arrow.up.circle.fill")
                        .font(.title2)
                }
                .disabled(running || command.isEmpty)
            }
            .padding(12)
            .background(.bar)
        }
        .navigationTitle("终端")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var cdPrefix: String {
        workingDirectory == "~" ? "cd ~" : "cd \(workingDirectory.shellQuoted)"
    }

    private func run() async {
        let raw = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty, !running else { return }
        command = ""
        if raw == "clear" { output.removeAll(); return }
        append("$ " + raw)
        running = true
        defer { running = false }
        do {
            let session = try await model.activeSession()
            if raw == "cd" || raw.hasPrefix("cd ") {
                let target = raw == "cd" ? "~" : String(raw.dropFirst(3))
                let result = try await session.run("\(cdPrefix) && cd \(target) && pwd", timeout: 15)
                let newPath = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
                if result.exitCode == 0, !newPath.isEmpty { workingDirectory = newPath }
                else { append(result.stderr.isEmpty ? "cd 失败" : result.stderr) }
                return
            }
            let result = try await session.run(cdPrefix + " && " + raw, timeout: 60)
            let text = result.stdout + (result.stderr.isEmpty ? "" : "\n" + result.stderr)
            append(text.isEmpty ? "(无输出)" : text)
        } catch {
            append("错误：" + error.localizedDescription)
        }
    }

    private func append(_ text: String) {
        output.append(text)
        if output.count > 500 { output.removeFirst(output.count - 500) }
    }
}
