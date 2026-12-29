import Foundation

struct ServerNode: Identifiable, Codable, Hashable {
    var id: String = UUID().uuidString
    var name: String
    var baseUrl: String
    var apiKey: String = ""
    var note: String = ""
    var models: [String] = []
    var lastLatencyMs: Int = -1
    var enabled: Bool = true
}

struct ModelRef: Identifiable, Hashable {
    var id: String { "\(nodeId)::\(modelId)" }
    let nodeId: String
    let nodeName: String
    let modelId: String

    var shortName: String {
        if let idx = modelId.lastIndex(of: "/") {
            return String(modelId[modelId.index(after: idx)...])
        }
        return modelId
    }

    var schoolTag: String {
        if let idx = modelId.firstIndex(of: "/") {
            return String(modelId[..<idx])
        }
        return ""
    }

    var isWebEnabled: Bool {
        modelId.lowercased().hasSuffix("-web")
    }
}

enum MessageRole: String, Codable {
    case user
    case assistant
}

struct ChatAttachment: Identifiable, Codable, Hashable {
    var id: String = UUID().uuidString
    var jpegBase64: String
}

struct ChatMessage: Identifiable, Codable, Hashable {
    var id: String = UUID().uuidString
    var role: MessageRole
    var content: String = ""
    var thinking: String = ""
    var modelId: String = ""
    var nodeName: String = ""
    var timestamp: TimeInterval = Date().timeIntervalSince1970
    var isStreaming: Bool = false
    var statusText: String = ""
    var tokensPerSec: Double = 0.0
    var tokenCount: Int = 0
    var elapsedMs: Int = 0
    var error: String? = nil
    var thinkingExpanded: Bool = false
    var attachments: [ChatAttachment] = []
}

struct ChatSession: Identifiable, Codable, Hashable {
    var id: String = UUID().uuidString
    var title: String = "新对话"
    var updatedAt: TimeInterval = Date().timeIntervalSince1970
    var selectedNodeId: String = ""
    var selectedModelId: String = ""
    var messages: [ChatMessage] = []
}

struct VoiceOption: Identifiable, Codable, Hashable {
    var id: String
    var label: String
    var lang: String = "zh"
}

struct AppSettings: Codable, Hashable {
    var systemPrompt: String = ""
    var temperature: Double = 0.7
    var maxTokens: Int = 3072
    var contextTurns: Int = 12
    var enableThinking: Bool = true
    var lastNodeId: String = ""
    var lastModelId: String = ""
    var voiceSpeaker: String = "zf_001"
    var voiceSpeed: Double = 1.05
    var voiceAutoMode: Bool = true
    var voiceSpokenPrompt: Bool = true
    var voiceThinkInCall: Bool = false
    var voiceVolumeBoost: Double = 1.35
}

struct PersistedState: Codable {
    var nodes: [ServerNode]
    var sessions: [ChatSession]
    var settings: AppSettings
}
