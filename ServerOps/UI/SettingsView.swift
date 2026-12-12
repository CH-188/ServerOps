import SwiftUI
import UIKit

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var editing: ServerProfile?
    @State private var confirmClear = false

    var body: some View {
        List {
            Section {
                ForEach(model.servers) { server in
                    Button {
                        editing = server
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: server.isDemo ? "sparkles" : "server.rack")
                                .foregroundStyle(.blue)
                                .frame(width: 24)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(server.name).font(.subheadline.weight(.medium)).foregroundStyle(.primary)
                                Text("\(server.username)@\(server.host):\(server.port)")
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if server.id == model.selectedID {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(.blue)
                            }
                        }
                    }
                    .swipeActions {
                        Button(role: .destructive) { model.delete(server) } label: { Label("删除", systemImage: "trash") }
                    }
                }

                Button {
                    editing = ServerProfile(name: "", host: "", username: "root")
                } label: {
                    Label("添加服务器", systemImage: "plus.circle.fill")
                }
            } header: {
                Text("服务器")
            } footer: {
                Text("凭证保存在钥匙串，只在连接时使用。")
            }

            Section {
                LabeledContent("后台刷新", value: "约 15 分钟")
                Text("iOS 的后台唤醒由系统调度，实际间隔可能更长。锁屏后不再执行任何前台轮询。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } header: {
                Text("提醒")
            }

            Section {
                Button("清除全部历史采样", role: .destructive) { confirmClear = true }
            } header: {
                Text("数据")
            }

            Section {
                LabeledContent("版本", value: "1.0.0")
                Text("纯 SSH 直连：不装 Agent、不接第三方云，指标与日志只在你的手机和服务器之间传输，不做任何上传、埋点或统计。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Link("隐私政策", destination: URL(string: "https://example.com/privacy")!)
            } header: {
                Text("关于")
            }
        }
        .navigationTitle("设置")
        .sheet(item: $editing) { profile in
            ServerEditorView(original: profile)
        }
        .confirmationDialog("清除所有历史采样？", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("清除", role: .destructive) {
                for server in model.servers { model.clearHistory(server.id) }
            }
        }
    }
}

struct ServerEditorView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var profile: ServerProfile
    @State private var secret = ""
    @State private var keepSecret = true
    @State private var generatedPublicKey = ""
    private let isNew: Bool

    init(original: ServerProfile) {
        _profile = State(initialValue: original)
        isNew = original.host.isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("基本信息") {
                    TextField("名称，如 web-01", text: $profile.name)
                    TextField("主机名或 IP", text: $profile.host)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                    TextField("端口", value: $profile.port, format: .number)
                        .keyboardType(.numberPad)
                    TextField("用户名", text: $profile.username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }

                Section {
                    Picker("认证方式", selection: $profile.auth) {
                        ForEach(AuthKind.allCases) { kind in
                            Text(kind.label).tag(kind)
                        }
                    }
                    .pickerStyle(.segmented)

                    if profile.auth == .password {
                        SecureField(isNew ? "登录密码" : "留空则不修改", text: $secret)
                    } else {
                        TextEditor(text: $secret)
                            .frame(minHeight: 120)
                            .font(.caption.monospaced())
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Text("粘贴 Ed25519 私钥（-----BEGIN OPENSSH PRIVATE KEY----- 开头）")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Button {
                            let pair = SSHKeyGenerator.generate()
                            secret = pair.privateKeyPEM
                            generatedPublicKey = pair.publicKeyLine
                        } label: {
                            Label("在手机上生成新密钥", systemImage: "key.fill")
                        }
                        if !generatedPublicKey.isEmpty {
                            Text(generatedPublicKey)
                                .font(.caption2.monospaced())
                                .textSelection(.enabled)
                            Button {
                                UIPasteboard.general.string = generatedPublicKey
                            } label: {
                                Label("复制公钥", systemImage: "doc.on.doc")
                            }
                            Text("私钥已填入上方，点保存后只存本机钥匙串。把公钥发给小智加到服务器（如 Uppcoder）就能连；私钥不要发给任何人。")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("凭证")
                } footer: {
                    Text("只写入本机钥匙串，不参与 iCloud 备份。")
                }

                Section("告警阈值") {
                    Toggle("开启提醒", isOn: $profile.alerts.enabled)
                    threshold("CPU", value: $profile.alerts.cpu, range: 50...99)
                    threshold("内存", value: $profile.alerts.memory, range: 50...99)
                    threshold("磁盘", value: $profile.alerts.disk, range: 50...99)
                    Toggle("服务失败时提醒", isOn: $profile.alerts.failedServices)
                }

                if !isNew {
                    Section {
                        Button("删除这台服务器", role: .destructive) {
                            model.delete(profile)
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle(isNew ? "添加服务器" : "编辑服务器")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }
                        .disabled(profile.host.isEmpty || profile.username.isEmpty)
                }
            }
        }
    }

    private func threshold(_ title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                Spacer()
                Text("\(Int(value.wrappedValue))%").foregroundStyle(.secondary).monospacedDigit()
            }
            Slider(value: value, in: range, step: 1)
        }
    }

    private func save() {
        if !secret.isEmpty {
            Keychain.save(Data(secret.utf8), for: "server.\(profile.id.uuidString)")
        }
        if profile.name.trimmingCharacters(in: .whitespaces).isEmpty {
            profile.name = profile.host
        }
        model.save(profile)
        dismiss()
    }
}
