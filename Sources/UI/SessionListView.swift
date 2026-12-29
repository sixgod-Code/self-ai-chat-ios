import SwiftUI

struct SessionListView: View {
    @EnvironmentObject var store: ChatStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        store.createNewSession()
                        dismiss()
                    } label: {
                        Label("新建对话", systemImage: "plus.bubble.fill")
                            .foregroundStyle(AppTheme.accentBlue)
                    }

                    if let sess = store.activeSession, !sess.messages.isEmpty {
                        ShareLink(item: store.exportActiveSessionMarkdown()) {
                            Label("导出当前会话 (Markdown)", systemImage: "square.and.arrow.up")
                                .foregroundStyle(AppTheme.accentEmerald)
                        }
                    }
                }

                Section("本地会话记录（仅存本机）") {
                    ForEach(store.sessions) { sess in
                        Button {
                            store.selectSession(sess.id)
                            dismiss()
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(sess.title)
                                        .font(.body.weight(sess.id == store.activeSessionId ? .semibold : .regular))
                                        .foregroundStyle(AppTheme.textPrimary)
                                        .lineLimit(1)
                                    Text("\(sess.messages.count) 条消息 · \(formattedDate(sess.updatedAt))")
                                        .font(.caption)
                                        .foregroundStyle(AppTheme.textMuted)
                                }
                                Spacer()
                                if sess.id == store.activeSessionId {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(AppTheme.accentBlue)
                                }
                            }
                        }
                    }
                    .onDelete { offsets in
                        for idx in offsets {
                            store.deleteSession(store.sessions[idx].id)
                        }
                    }
                }
            }
            .navigationTitle("对话历史")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }

    private func formattedDate(_ ts: TimeInterval) -> String {
        let df = DateFormatter()
        df.dateFormat = "MM-dd HH:mm"
        return df.string(from: Date(timeIntervalSince1970: ts))
    }
}
