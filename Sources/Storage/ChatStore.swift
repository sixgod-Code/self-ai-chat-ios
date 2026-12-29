import Foundation
import SwiftUI
import UIKit

@MainActor
final class ChatStore: ObservableObject {
    @Published var nodes: [ServerNode] = []
    @Published var sessions: [ChatSession] = []
    @Published var activeSessionId: String = ""
    @Published var settings: AppSettings = AppSettings()
    @Published var isStreaming: Bool = false
    @Published var pendingImages: [ChatAttachment] = []

    let openAIClient = OpenAIClient()
    let voiceAPIClient = VoiceAPIClient()
    private let repository = StorageRepository()
    private var streamTask: Task<Void, Never>?

    init() {
        let state = repository.load()
        self.nodes = state.nodes
        self.sessions = state.sessions.sorted { $0.updatedAt > $1.updatedAt }
        self.settings = state.settings
        self.activeSessionId = self.sessions.first?.id ?? ""
        ensureActiveSelectionValid()
    }

    var activeSessionIndex: Int? {
        sessions.firstIndex { $0.id == activeSessionId }
    }

    var activeSession: ChatSession? {
        activeSessionIndex.map { sessions[$0] }
    }

    var activeNode: ServerNode? {
        guard let sess = activeSession else { return nodes.first(where: { $0.enabled }) ?? nodes.first }
        if let n = nodes.first(where: { $0.id == sess.selectedNodeId && $0.enabled }) {
            return n
        }
        if let n = nodes.first(where: { $0.id == settings.lastNodeId && $0.enabled }) {
            return n
        }
        return nodes.first(where: { $0.enabled }) ?? nodes.first
    }

    var activeModelId: String {
        if let sess = activeSession, !sess.selectedModelId.isEmpty {
            return sess.selectedModelId
        }
        if !settings.lastModelId.isEmpty {
            return settings.lastModelId
        }
        return activeNode?.models.first ?? ""
    }

    var allAvailableModels: [ModelRef] {
        var list: [ModelRef] = []
        for n in nodes where n.enabled {
            for m in n.models {
                list.append(ModelRef(nodeId: n.id, nodeName: n.name, modelId: m))
            }
        }
        return list
    }

    func persist() {
        repository.save(PersistedState(nodes: nodes, sessions: sessions, settings: settings))
    }

    private func ensureActiveSelectionValid() {
        guard let idx = activeSessionIndex else { return }
        if sessions[idx].selectedNodeId.isEmpty, let first = activeNode {
            sessions[idx].selectedNodeId = first.id
        }
        if sessions[idx].selectedModelId.isEmpty, let m = activeNode?.models.first {
            sessions[idx].selectedModelId = m
        }
    }

    // MARK: - Sessions

    func createNewSession() {
        stopStreaming()
        let newSess = ChatSession(
            title: "新对话",
            updatedAt: Date().timeIntervalSince1970,
            selectedNodeId: activeNode?.id ?? settings.lastNodeId,
            selectedModelId: activeModelId
        )
        sessions.insert(newSess, at: 0)
        activeSessionId = newSess.id
        pendingImages.removeAll()
        persist()
    }

    func selectSession(_ id: String) {
        stopStreaming()
        activeSessionId = id
        pendingImages.removeAll()
    }

    func deleteSession(_ id: String) {
        if activeSessionId == id { stopStreaming() }
        sessions.removeAll { $0.id == id }
        if sessions.isEmpty {
            createNewSession()
        } else if !sessions.contains(where: { $0.id == activeSessionId }) {
            activeSessionId = sessions[0].id
        }
        persist()
    }

    func clearActiveSessionMessages() {
        guard let idx = activeSessionIndex else { return }
        stopStreaming()
        sessions[idx].messages.removeAll()
        sessions[idx].title = "新对话"
        sessions[idx].updatedAt = Date().timeIntervalSince1970
        persist()
    }

    func exportActiveSessionMarkdown() -> String {
        guard let sess = activeSession else { return "" }
        var lines: [String] = ["# \(sess.title)", ""]
        for m in sess.messages {
            let roleTitle = m.role == .user ? "## 我" : "## AI (\(m.modelId))"
            lines.append(roleTitle)
            if !m.thinking.isEmpty {
                lines.append("<details><summary>思考过程</summary>\n\n\(m.thinking)\n\n</details>\n")
            }
            lines.append(m.content)
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }

    // MARK: - Nodes & Models

    func selectModel(_ ref: ModelRef) {
        guard let idx = activeSessionIndex else { return }
        sessions[idx].selectedNodeId = ref.nodeId
        sessions[idx].selectedModelId = ref.modelId
        settings.lastNodeId = ref.nodeId
        settings.lastModelId = ref.modelId
        persist()
    }

    func upsertNode(_ node: ServerNode) {
        if let idx = nodes.firstIndex(where: { $0.id == node.id }) {
            nodes[idx] = node
        } else {
            nodes.append(node)
        }
        if activeNode?.id == node.id, let sIdx = activeSessionIndex {
            if sessions[sIdx].selectedModelId.isEmpty, let firstM = node.models.first {
                sessions[sIdx].selectedModelId = firstM
                settings.lastModelId = firstM
            }
        }
        persist()
    }

    func deleteNode(_ id: String) {
        nodes.removeAll { $0.id == id }
        ensureActiveSelectionValid()
        persist()
    }

    func syncNodeModels(_ nodeId: String) async -> ModelsFetchResult {
        guard let idx = nodes.firstIndex(where: { $0.id == nodeId }) else {
            return ModelsFetchResult(models: [], latencyMs: 0, error: "节点不存在")
        }
        let res = await openAIClient.fetchModels(node: nodes[idx])
        if res.error == nil {
            nodes[idx].models = res.models
            nodes[idx].lastLatencyMs = res.latencyMs
            if let sIdx = activeSessionIndex {
                if sessions[sIdx].selectedNodeId.isEmpty || sessions[sIdx].selectedNodeId == nodeId {
                    sessions[sIdx].selectedNodeId = nodeId
                    if sessions[sIdx].selectedModelId.isEmpty || !res.models.contains(sessions[sIdx].selectedModelId) {
                        let preferred = res.models.first(where: { $0.contains("qwen") && !$0.hasSuffix("-web") }) ?? res.models.first ?? ""
                        sessions[sIdx].selectedModelId = preferred
                        settings.lastNodeId = nodeId
                        settings.lastModelId = preferred
                    }
                }
            }
            persist()
        }
        return res
    }

    // MARK: - Attachments

    func addImageAttachment(_ image: UIImage) {
        guard let resized = Self.resizeImage(image, maxDimension: 1280),
              let jpeg = resized.jpegData(compressionQuality: 0.78) else { return }
        pendingImages.append(ChatAttachment(jpegBase64: jpeg.base64EncodedString()))
    }

    func removeAttachment(_ id: String) {
        pendingImages.removeAll { $0.id == id }
    }

    private static func resizeImage(_ img: UIImage, maxDimension: CGFloat) -> UIImage? {
        let size = img.size
        let longest = max(size.width, size.height)
        if longest <= maxDimension { return img }
        let scale = maxDimension / longest
        let newSize = CGSize(width: size.width * scale, height: size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: newSize)
        return renderer.image { _ in
            img.draw(in: CGRect(origin: .zero, size: newSize))
        }
    }

    // MARK: - Messaging & Streaming

    func stopStreaming() {
        streamTask?.cancel()
        streamTask = nil
        isStreaming = false
    }

    func toggleThinkingExpanded(messageId: String) {
        guard let sIdx = activeSessionIndex,
              let mIdx = sessions[sIdx].messages.firstIndex(where: { $0.id == messageId }) else { return }
        sessions[sIdx].messages[mIdx].thinkingExpanded.toggle()
    }

    func sendTextMessage(_ rawText: String) {
        let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (!text.isEmpty || !pendingImages.isEmpty), !isStreaming else { return }
        guard let sIdx = activeSessionIndex else { return }
        guard let node = activeNode else {
            appendErrorBubble(in: sIdx, error: "请先在右上角「设置」中添加并测试您的私有 AI 节点。")
            return
        }
        let modelId = activeModelId
        guard !modelId.isEmpty else {
            appendErrorBubble(in: sIdx, error: "当前节点尚未同步模型，请点击设置中的「测试连接并同步模型」。")
            return
        }

        let images = pendingImages
        pendingImages.removeAll()

        let userMsg = ChatMessage(
            role: .user,
            content: text.isEmpty ? "请描述这张图片。" : text,
            attachments: images
        )
        sessions[sIdx].messages.append(userMsg)
        if sessions[sIdx].title == "新对话" {
            let preview = userMsg.content.replacingOccurrences(of: "\n", with: " ")
            sessions[sIdx].title = String(preview.prefix(18))
        }
        sessions[sIdx].updatedAt = Date().timeIntervalSince1970

        let assistantMsg = ChatMessage(
            role: .assistant,
            content: "",
            thinking: "",
            modelId: modelId,
            nodeName: node.name,
            isStreaming: true,
            statusText: "连接节点…"
        )
        let assistantId = assistantMsg.id
        sessions[sIdx].messages.append(assistantMsg)
        let targetSessionId = sessions[sIdx].id
        isStreaming = true
        persist()

        let history = buildApiHistory(sessionIndex: sIdx, excludingMessageId: assistantId)
        let curSettings = settings

        streamTask = Task { [weak self] in
            guard let self = self else { return }
            await self.openAIClient.streamChat(
                node: node,
                modelId: modelId,
                history: history,
                settings: curSettings,
                onProgress: { progress in
                    self.updateAssistantMessage(sessionId: targetSessionId, messageId: assistantId) { m in
                        m.content = progress.content
                        m.thinking = progress.thinking
                        m.statusText = progress.statusText
                        m.tokensPerSec = progress.tokensPerSec
                        m.tokenCount = progress.tokenCount
                        m.elapsedMs = progress.elapsedMs
                    }
                },
                onComplete: { progress in
                    self.updateAssistantMessage(sessionId: targetSessionId, messageId: assistantId) { m in
                        m.content = progress.content
                        m.thinking = progress.thinking
                        m.statusText = progress.statusText
                        m.tokensPerSec = progress.tokensPerSec
                        m.tokenCount = progress.tokenCount
                        m.elapsedMs = progress.elapsedMs
                        m.isStreaming = false
                    }
                    self.isStreaming = false
                    self.streamTask = nil
                    self.persist()
                },
                onError: { err in
                    self.updateAssistantMessage(sessionId: targetSessionId, messageId: assistantId) { m in
                        m.error = err
                        m.statusText = "失败"
                        m.isStreaming = false
                    }
                    self.isStreaming = false
                    self.streamTask = nil
                    self.persist()
                }
            )
        }
    }

    func buildApiHistory(sessionIndex: Int, excludingMessageId: String? = nil, spokenHint: Bool = false) -> [ApiChatMessage] {
        let msgs = sessions[sessionIndex].messages.filter { $0.id != excludingMessageId && $0.error == nil }
        let maxMessages = max(2, settings.contextTurns * 2)
        let slice = msgs.suffix(maxMessages)
        var result: [ApiChatMessage] = []
        if spokenHint {
            result.append(ApiChatMessage(
                role: "system",
                content: "当前处于实时语音通话模式。请使用自然、简明、口语化的中文回复，避免冗长列表、Markdown 符号或大段表情，直接说重点。"
            ))
        }
        for m in slice {
            if m.content.isEmpty && m.attachments.isEmpty { continue }
            result.append(ApiChatMessage(
                role: m.role == .user ? "user" : "assistant",
                content: m.content,
                imageBase64List: m.attachments.map { $0.jpegBase64 }
            ))
        }
        return result
    }

    func appendVoiceTurnToActiveSession(userText: String, assistantText: String, thinking: String, modelId: String, nodeName: String, tps: Double) {
        guard let idx = activeSessionIndex else { return }
        let u = ChatMessage(role: .user, content: userText)
        let a = ChatMessage(
            role: .assistant,
            content: assistantText,
            thinking: thinking,
            modelId: modelId,
            nodeName: nodeName,
            isStreaming: false,
            statusText: tps > 0 ? String(format: "%.1f tok/s · 语音", tps) : "语音",
            tokensPerSec: tps
        )
        sessions[idx].messages.append(u)
        sessions[idx].messages.append(a)
        if sessions[idx].title == "新对话" {
            sessions[idx].title = String(userText.prefix(18))
        }
        sessions[idx].updatedAt = Date().timeIntervalSince1970
        persist()
    }

    private func appendErrorBubble(in sessionIdx: Int, error: String) {
        let m = ChatMessage(role: .assistant, error: error)
        sessions[sessionIdx].messages.append(m)
    }

    private func updateAssistantMessage(sessionId: String, messageId: String, mutate: (inout ChatMessage) -> Void) {
        guard let sIdx = sessions.firstIndex(where: { $0.id == sessionId }),
              let mIdx = sessions[sIdx].messages.firstIndex(where: { $0.id == messageId }) else { return }
        mutate(&sessions[sIdx].messages[mIdx])
    }
}
