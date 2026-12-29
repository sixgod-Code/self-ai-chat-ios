import SwiftUI

struct ModelPickerView: View {
    @EnvironmentObject var store: ChatStore
    @Environment(\.dismiss) private var dismiss
    @State private var searchText = ""

    var body: some View {
        NavigationStack {
            List {
                let enabledNodes = store.nodes.filter { $0.enabled }
                if enabledNodes.allSatisfy({ $0.models.isEmpty }) {
                    ContentUnavailableView(
                        "尚未同步模型",
                        systemImage: "server.rack",
                        description: Text("请先在「设置」中点击「测试连接并同步模型」。")
                    )
                } else {
                    ForEach(enabledNodes) { node in
                        let filtered = node.models.filter {
                            searchText.isEmpty || $0.localizedCaseInsensitiveContains(searchText)
                        }
                        if !filtered.isEmpty {
                            Section {
                                ForEach(filtered, id: \.self) { modelId in
                                    let ref = ModelRef(nodeId: node.id, nodeName: node.name, modelId: modelId)
                                    let isSelected = (store.activeNode?.id == node.id && store.activeModelId == modelId)
                                    Button {
                                        store.selectModel(ref)
                                        dismiss()
                                    } label: {
                                        HStack(spacing: 10) {
                                            VStack(alignment: .leading, spacing: 3) {
                                                HStack(spacing: 6) {
                                                    Text(ref.shortName)
                                                        .font(.body.weight(.medium))
                                                        .foregroundStyle(AppTheme.textPrimary)
                                                    if ref.isWebEnabled {
                                                        Text("联网")
                                                            .font(.caption2.bold())
                                                            .foregroundStyle(AppTheme.accentEmerald)
                                                            .padding(.horizontal, 6)
                                                            .padding(.vertical, 2)
                                                            .background(AppTheme.accentEmerald.opacity(0.16))
                                                            .clipShape(Capsule())
                                                    }
                                                }
                                                if !ref.schoolTag.isEmpty {
                                                    Text(ref.modelId)
                                                        .font(.caption)
                                                        .foregroundStyle(AppTheme.textMuted)
                                                }
                                            }
                                            Spacer()
                                            if isSelected {
                                                Image(systemName: "checkmark.circle.fill")
                                                    .foregroundStyle(AppTheme.accentBlue)
                                            }
                                        }
                                    }
                                }
                            } header: {
                                HStack {
                                    Text(node.name)
                                    if node.lastLatencyMs >= 0 {
                                        Text("(\(node.lastLatencyMs)ms)")
                                            .foregroundStyle(AppTheme.accentEmerald)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .searchable(text: $searchText, prompt: "搜索模型名称或 -web")
            .navigationTitle("选择本地模型")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }
}
