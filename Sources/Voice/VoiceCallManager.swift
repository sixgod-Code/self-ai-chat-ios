import Foundation
import SwiftUI
import UIKit

enum VoiceCallState: Equatable {
    case idle
    case listening
    case recordingSpeech
    case transcribing
    case thinking
    case speaking
    case error(String)

    var title: String {
        switch self {
        case .idle: return "按住光球说话"
        case .listening: return "正在聆听…直接说话即可"
        case .recordingSpeech: return "正在收音…"
        case .transcribing: return "本地 SenseVoice 识别中…"
        case .thinking: return "本地大模型思考中…"
        case .speaking: return "Kokoro 播报中（轻触光球可打断）"
        case .error(let msg): return msg
        }
    }
}

@MainActor
final class VoiceCallManager: ObservableObject {
    @Published var state: VoiceCallState = .idle
    @Published var audioLevel: Float = 0.0
    @Published var lastUserText: String = ""
    @Published var liveAssistantText: String = ""
    @Published var voices: [VoiceOption] = VoiceAPIClient.defaultVoices
    @Published var statusBadge: String = "100% 离线私密语音"

    private let audioEngine = VoiceAudioEngine()
    private var pipelineTask: Task<Void, Never>?
    private var ttsQueueTask: Task<Void, Never>?
    private var ttsStreamContinuation: AsyncStream<Task<Result<Data, Error>, Never>>.Continuation?
    private weak var store: ChatStore?
    private var isActive = false

    func attach(store: ChatStore) {
        self.store = store
        audioEngine.onLevelUpdate = { [weak self] lvl in
            self?.audioLevel = lvl
        }
        audioEngine.onSpeechStarted = { [weak self] in
            guard let self = self, self.isActive else { return }
            self.state = .recordingSpeech
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
        audioEngine.onSpeechAutoCaptured = { [weak self] wav in
            guard let self = self, self.isActive else { return }
            self.handleCapturedWav(wav)
        }
    }

    func startSession() async {
        guard let store = store else { return }
        isActive = true

        guard let node = store.activeNode else {
            state = .error("请先在设置中配置私有 AI 节点")
            return
        }
        guard !store.activeModelId.isEmpty else {
            state = .error("请先在设置中同步模型列表")
            return
        }

        let granted = await audioEngine.requestMicPermission()
        if !granted {
            state = .error("请在 iOS 设置中允许麦克风权限")
            return
        }

        Task { [weak self] in
            let fetched = await store.voiceAPIClient.fetchVoices(node: node)
            await MainActor.run {
                self?.voices = fetched
            }
        }

        if store.settings.voiceAutoMode {
            beginListening(autoVAD: true)
        } else {
            state = .idle
        }
    }

    func endSession() {
        isActive = false
        cancelCurrentTurn()
        audioEngine.deactivateAudioSession()
        state = .idle
    }

    func beginListening(autoVAD: Bool) {
        guard isActive else { return }
        cancelCurrentTurn()
        do {
            try audioEngine.startRecording(autoVAD: autoVAD)
            state = autoVAD ? .listening : .recordingSpeech
        } catch {
            state = .error("麦克风启动失败: \(error.localizedDescription)")
        }
    }

    func finishPushToTalk() {
        guard isActive else { return }
        if let wav = audioEngine.stopRecordingAndGetWav() {
            handleCapturedWav(wav)
        } else {
            state = .idle
        }
    }

    func interruptAndListen() {
        guard isActive, let store = store else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        cancelCurrentTurn()
        if store.settings.voiceAutoMode {
            beginListening(autoVAD: true)
        } else {
            state = .idle
        }
    }

    private func cancelCurrentTurn() {
        pipelineTask?.cancel()
        pipelineTask = nil
        ttsStreamContinuation?.finish()
        ttsStreamContinuation = nil
        ttsQueueTask?.cancel()
        ttsQueueTask = nil
        audioEngine.cancelRecording()
        audioEngine.stopPlayback()
    }

    private func handleCapturedWav(_ wavData: Data) {
        guard let store = store, let node = store.activeNode else { return }
        let modelId = store.activeModelId
        guard !modelId.isEmpty else {
            state = .error("未选择模型")
            return
        }

        cancelCurrentTurn()
        state = .transcribing
        liveAssistantText = ""

        pipelineTask = Task { [weak self] in
            guard let self = self else { return }

            let sttStart = CFAbsoluteTimeGetCurrent()
            let sttResult = await store.voiceAPIClient.transcribe(node: node, wavData: wavData)
            if Task.isCancelled || !self.isActive { return }

            let sttMs = Int((CFAbsoluteTimeGetCurrent() - sttStart) * 1000)
            let recognizedText: String
            switch sttResult {
            case .success(let txt):
                recognizedText = txt.trimmingCharacters(in: .whitespacesAndNewlines)
            case .failure(let err):
                self.state = .error("语音识别失败: \(err.localizedDescription)")
                return
            }

            if recognizedText.isEmpty {
                if store.settings.voiceAutoMode {
                    self.beginListening(autoVAD: true)
                } else {
                    self.state = .idle
                }
                return
            }

            self.lastUserText = recognizedText
            self.statusBadge = "STT \(sttMs)ms · 本地识别"
            self.state = .thinking

            // Pipelined concurrent TTS synthesis + ordered sequential playback
            let (ttsStream, ttsCont) = AsyncStream<Task<Result<Data, Error>, Never>>.makeStream()
            self.ttsStreamContinuation = ttsCont

            let voiceId = store.settings.voiceSpeaker
            let speed = store.settings.voiceSpeed
            let volumeBoost = store.settings.voiceVolumeBoost

            let playbackJob = Task { [weak self] in
                guard let self = self else { return }
                for await synthTask in ttsStream {
                    if Task.isCancelled {
                        synthTask.cancel()
                        break
                    }
                    let res = await synthTask.value
                    if Task.isCancelled { break }
                    if case .success(let wav) = res {
                        await MainActor.run {
                            if self.state != .speaking {
                                self.state = .speaking
                            }
                        }
                        await self.audioEngine.playWav(data: wav, volumeBoost: volumeBoost)
                    }
                }
            }
            self.ttsQueueTask = playbackJob

            func enqueueSentence(_ sentence: String) {
                let synthTask = Task {
                    await store.voiceAPIClient.synthesize(
                        node: node,
                        text: sentence,
                        voice: voiceId,
                        speed: speed
                    )
                }
                ttsCont.yield(synthTask)
            }

            guard let sIdx = store.activeSessionIndex else {
                ttsCont.finish()
                return
            }
            var history = store.buildApiHistory(
                sessionIndex: sIdx,
                spokenHint: store.settings.voiceSpokenPrompt
            )
            history.append(ApiChatMessage(role: "user", content: recognizedText))

            var callSettings = store.settings
            callSettings.enableThinking = store.settings.voiceThinkInCall
            let splitter = SentenceSplitter()

            var finalContent = ""
            var finalThinking = ""
            var finalTps = 0.0
            var hadError = false

            await store.openAIClient.streamChat(
                node: node,
                modelId: modelId,
                history: history,
                settings: callSettings,
                onProgress: { progress in
                    self.liveAssistantText = progress.content
                    let sentences = splitter.feed(progress.content)
                    for s in sentences { enqueueSentence(s) }
                },
                onComplete: { progress in
                    finalContent = progress.content
                    finalThinking = progress.thinking
                    finalTps = progress.tokensPerSec
                    self.liveAssistantText = progress.content
                    let tail = splitter.flush(progress.content)
                    for s in tail { enqueueSentence(s) }
                    ttsCont.finish()
                },
                onError: { err in
                    hadError = true
                    ttsCont.finish()
                    self.state = .error("模型错误: \(err)")
                }
            )

            if !hadError && !finalContent.isEmpty {
                store.appendVoiceTurnToActiveSession(
                    userText: recognizedText,
                    assistantText: finalContent,
                    thinking: finalThinking,
                    modelId: modelId,
                    nodeName: node.name,
                    tps: finalTps
                )
            }

            await playbackJob.value

            if !Task.isCancelled && self.isActive && !hadError {
                if store.settings.voiceAutoMode {
                    self.beginListening(autoVAD: true)
                } else {
                    self.state = .idle
                }
            }
        }
    }
}
