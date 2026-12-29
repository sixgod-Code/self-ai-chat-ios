import Foundation

final class StorageRepository {
    private let fileURL: URL

    init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        self.fileURL = docs.appendingPathComponent("self_ai_chat_state.json")
    }

    func load() -> PersistedState {
        guard let data = try? Data(contentsOf: fileURL) else {
            return defaultState()
        }
        do {
            var state = try JSONDecoder().decode(PersistedState.self, from: data)
            // Clear any interrupted streaming flags from a previous crash/kill
            for sIdx in state.sessions.indices {
                for mIdx in state.sessions[sIdx].messages.indices {
                    if state.sessions[sIdx].messages[mIdx].isStreaming {
                        state.sessions[sIdx].messages[mIdx].isStreaming = false
                        if state.sessions[sIdx].messages[mIdx].statusText.isEmpty {
                            state.sessions[sIdx].messages[mIdx].statusText = "已中断"
                        }
                    }
                }
            }
            if state.sessions.isEmpty {
                state.sessions = [ChatSession()]
            }
            return state
        } catch {
            return defaultState()
        }
    }

    func save(_ state: PersistedState) {
        DispatchQueue.global(qos: .utility).async { [fileURL] in
            do {
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted]
                let data = try encoder.encode(state)
                try data.write(to: fileURL, options: [.atomic])
            } catch {
                // Non-fatal persistence error
            }
        }
    }

    private func defaultState() -> PersistedState {
        let initialNode = ServerNode(
            name: "本地私有 AI (LAN)",
            baseUrl: "http://192.168.1.100/v1",
            apiKey: "",
            note: "请在设置中填写 API Key 并点击「测试连接并同步模型」",
            models: [],
            lastLatencyMs: -1,
            enabled: true
        )
        let session = ChatSession(
            title: "新对话",
            selectedNodeId: initialNode.id
        )
        return PersistedState(
            nodes: [initialNode],
            sessions: [session],
            settings: AppSettings(lastNodeId: initialNode.id)
        )
    }
}
