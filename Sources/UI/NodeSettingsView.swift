import SwiftUI

struct NodeSettingsView: View {
    @EnvironmentObject var store: ChatStore
    @Environment(\.dismiss) private var dismiss
    @State private var editingNode: ServerNode?
    @State private var syncStatus: [String: String] = [:]
    @State private var syncingIds: Set<String> = []

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(store.nodes) { node in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(node.name)
                                        .font(.headline)
                                    Text(node.baseUrl)
                                        .font(.caption.monospaced())
                                        .foregroundStyle(AppTheme.textSecondary)
                                }
                                Spacer()
                                Button("编辑") {
                                    editingNode = node
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }

                            HStack(spacing: 10) {
                                Button {
                                    Task { await runSync(nodeId: node.id) }
                                } label: {
                                    HStack(spacing: 6) {
                                        if syncingIds.contains(node.id) {
                                            ProgressView().scaleEffect(0.75)
                                        } else {
                                            Image(systemName: "arrow.triangle.2.circlepath")
                                        }
                                        Text("测试连接并同步模型")
                                    }
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(AppTheme.accentBlue)
                                .controlSize(.small)
                                .disabled(syncingIds.contains(node.id))

                                if let msg = syncStatus[node.id] {
                                    Text(msg)
                                        .font(.caption)
                                        .foregroundStyle(msg.hasPrefix("✓") ? AppTheme.accentEmerald : AppTheme.accentRose)
                                        .lineLimit(2)
                                } else if !node.models.isEmpty {
                                    Text("已同步 \(node.models.count) 个模型")
                                        .font(.caption)
                                        .foregroundStyle(AppTheme.accentEmerald)
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .onDelete { offsets in
                        for idx in offsets {
                            store.deleteNode(store.nodes[idx].id)
                        }
                    }

                    Button {
                        editingNode = ServerNode(
                            name: "新私有节点",
                            baseUrl: "http://192.168.1.100/v1"
                        )
                    } label: {
                        Label("添加新节点", systemImage: "plus.circle.fill")
                    }
                } header: {
                    Text("私有 AI 节点（OpenAI 兼容 + 离线语音网关）")
                } footer: {
                    Text("填好局域网地址（如 http://192.168.x.x/v1）与 API Key 后点「测试连接并同步模型」即可直连使用。")
                }

                Section("推理参数") {
                    Toggle("文字对话开启深度思考 (<think>)", isOn: $store.settings.enableThinking)

                    VStack(alignment: .leading) {
                        HStack {
                            Text("Temperature")
                            Spacer()
                            Text(String(format: "%.2f", store.settings.temperature))
                                .foregroundStyle(AppTheme.accentBlue)
                        }
                        Slider(value: $store.settings.temperature, in: 0.0...1.5, step: 0.05)
                    }

                    Stepper("最大输出 Token: \(store.settings.maxTokens)", value: $store.settings.maxTokens, in: 512...8192, step: 512)
                    Stepper("携带上下文轮数: \(store.settings.contextTurns)", value: $store.settings.contextTurns, in: 2...30, step: 2)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("全局系统提示词（可选）")
                            .font(.caption)
                            .foregroundStyle(AppTheme.textSecondary)
                        TextField("留空使用模型默认行为", text: $store.settings.systemPrompt, axis: .vertical)
                            .lineLimit(2...5)
                    }
                }

                Section("离线语音通话默认设置") {
                    Toggle("默认开启自动连续对话 (VAD)", isOn: $store.settings.voiceAutoMode)
                    Toggle("语音模式附带口语化提示词", isOn: $store.settings.voiceSpokenPrompt)
                    Toggle("语音通话中开启深度思考", isOn: $store.settings.voiceThinkInCall)
                }
            }
            .navigationTitle("节点与参数设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        store.persist()
                        dismiss()
                    }
                }
            }
            .sheet(item: $editingNode) { node in
                NodeEditorSheet(node: node) { saved in
                    store.upsertNode(saved)
                    Task { await runSync(nodeId: saved.id) }
                }
            }
        }
    }

    private func runSync(nodeId: String) async {
        syncingIds.insert(nodeId)
        let res = await store.syncNodeModels(nodeId)
        syncingIds.remove(nodeId)
        if let err = res.error {
            syncStatus[nodeId] = "✗ \(err)"
        } else {
            syncStatus[nodeId] = "✓ \(res.models.count) 模型 · \(res.latencyMs)ms"
        }
    }
}

private struct NodeEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State var node: ServerNode
    let onSave: (ServerNode) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section("节点信息") {
                    TextField("节点名称（如 SER6 本地 AI）", text: $node.name)
                    TextField("Base URL（如 http://192.168.x.x/v1）", text: $node.baseUrl)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("API Key（Bearer Token，无则留空）", text: $node.apiKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("备注（可选）", text: $node.note)
                    Toggle("启用此节点", isOn: $node.enabled)
                }
            }
            .navigationTitle("编辑节点")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存并测试") {
                        onSave(node)
                        dismiss()
                    }
                    .disabled(node.name.trimmingCharacters(in: .whitespaces).isEmpty || node.baseUrl.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}
