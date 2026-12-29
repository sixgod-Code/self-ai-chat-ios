import SwiftUI
import UIKit

struct VoiceCallView: View {
    @EnvironmentObject var store: ChatStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var manager = VoiceCallManager()
    @State private var showModelPicker = false
    @State private var showVoiceSheet = false
    @State private var isPressingPTT = false

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [AppTheme.bgCanvas, Color(hex: 0x0D1424), AppTheme.bgCanvas],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 16) {
                topBar

                // Privacy & latency pill
                HStack(spacing: 6) {
                    Circle()
                        .fill(AppTheme.accentEmerald)
                        .frame(width: 7, height: 7)
                    Text(manager.statusBadge)
                        .font(.caption)
                        .foregroundStyle(AppTheme.accentEmerald)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(AppTheme.accentEmerald.opacity(0.12))
                .clipShape(Capsule())

                Spacer(minLength: 8)

                // Reactive 60fps Orb
                ZStack {
                    VoiceOrbView(state: manager.state, level: manager.audioLevel)
                        .frame(width: 260, height: 260)

                    Image(systemName: orbIcon)
                        .font(.system(size: 36, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.92))
                }
                .contentShape(Circle())
                .onTapGesture {
                    if store.settings.voiceAutoMode {
                        manager.interruptAndListen()
                    } else if manager.state == .speaking || manager.state == .thinking {
                        manager.interruptAndListen()
                    }
                }
                .simultaneousGesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { _ in
                            if !store.settings.voiceAutoMode && !isPressingPTT {
                                isPressingPTT = true
                                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                manager.beginListening(autoVAD: false)
                            }
                        }
                        .onEnded { _ in
                            if !store.settings.voiceAutoMode && isPressingPTT {
                                isPressingPTT = false
                                manager.finishPushToTalk()
                            }
                        }
                )

                Text(manager.state.title)
                    .font(.headline)
                    .foregroundStyle(AppTheme.textPrimary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)

                // Live transcript panel
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        if !manager.lastUserText.isEmpty {
                            HStack(alignment: .top, spacing: 8) {
                                Text("我")
                                    .font(.caption.bold())
                                    .foregroundStyle(AppTheme.accentEmerald)
                                    .padding(.top, 2)
                                Text(manager.lastUserText)
                                    .font(.subheadline)
                                    .foregroundStyle(AppTheme.textSecondary)
                            }
                        }
                        if !manager.liveAssistantText.isEmpty {
                            HStack(alignment: .top, spacing: 8) {
                                Text("AI")
                                    .font(.caption.bold())
                                    .foregroundStyle(AppTheme.accentBlue)
                                    .padding(.top, 2)
                                Text(manager.liveAssistantText)
                                    .font(.subheadline)
                                    .foregroundStyle(AppTheme.textPrimary)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                }
                .frame(maxHeight: 150)
                .background(AppTheme.bgSurface.opacity(0.8))
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(AppTheme.borderSubtle, lineWidth: 1)
                )
                .padding(.horizontal, 20)

                Spacer(minLength: 8)

                // Bottom controls
                HStack(spacing: 28) {
                    // Auto vs Push-to-talk toggle
                    Button {
                        store.settings.voiceAutoMode.toggle()
                        store.persist()
                        manager.interruptAndListen()
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: store.settings.voiceAutoMode ? "waveform.circle.fill" : "hand.tap.fill")
                                .font(.title2)
                                .frame(width: 54, height: 54)
                                .background(AppTheme.bgElevated)
                                .clipShape(Circle())
                            Text(store.settings.voiceAutoMode ? "自动连麦" : "按住说话")
                                .font(.caption)
                                .foregroundStyle(AppTheme.textSecondary)
                        }
                    }
                    .foregroundStyle(AppTheme.accentBlue)

                    // Hangup button
                    Button {
                        manager.endSession()
                        dismiss()
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: "phone.down.fill")
                                .font(.title2)
                                .frame(width: 68, height: 68)
                                .background(AppTheme.accentRose)
                                .clipShape(Circle())
                            Text("结束通话")
                                .font(.caption)
                                .foregroundStyle(AppTheme.textSecondary)
                        }
                    }
                    .foregroundStyle(.white)

                    // Voice & speed settings
                    Button {
                        showVoiceSheet = true
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: "slider.horizontal.3")
                                .font(.title2)
                                .frame(width: 54, height: 54)
                                .background(AppTheme.bgElevated)
                                .clipShape(Circle())
                            Text("音色参数")
                                .font(.caption)
                                .foregroundStyle(AppTheme.textSecondary)
                        }
                    }
                    .foregroundStyle(AppTheme.accentViolet)
                }
                .padding(.bottom, 20)
            }
        }
        .task {
            manager.attach(store: store)
            await manager.startSession()
        }
        .onDisappear {
            manager.endSession()
        }
        .sheet(isPresented: $showModelPicker) {
            ModelPickerView()
                .environmentObject(store)
        }
        .sheet(isPresented: $showVoiceSheet) {
            voiceSettingsSheet
        }
    }

    private var topBar: some View {
        HStack {
            Button {
                showModelPicker = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "cpu")
                        .font(.caption)
                    Text(store.activeModelId.isEmpty ? "选择模型" : shortModelName(store.activeModelId))
                        .font(.subheadline.weight(.medium))
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.caption2)
                }
                .foregroundStyle(AppTheme.textPrimary)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(AppTheme.bgElevated)
                .clipShape(Capsule())
            }

            Spacer()

            Button {
                store.settings.voiceThinkInCall.toggle()
                store.persist()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "brain")
                    Text(store.settings.voiceThinkInCall ? "思考开" : "极速直答")
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(store.settings.voiceThinkInCall ? AppTheme.accentViolet : AppTheme.accentEmerald)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(AppTheme.bgElevated)
                .clipShape(Capsule())
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
    }

    private var orbIcon: String {
        switch manager.state {
        case .idle: return "mic.fill"
        case .listening: return "waveform"
        case .recordingSpeech: return "mic.fill"
        case .transcribing: return "ear.and.waveform"
        case .thinking: return "sparkles"
        case .speaking: return "speaker.wave.2.fill"
        case .error: return "exclamationmark.triangle.fill"
        }
    }

    private func shortModelName(_ id: String) -> String {
        if let idx = id.lastIndex(of: "/") {
            return String(id[id.index(after: idx)...])
        }
        return id
    }

    private var voiceSettingsSheet: some View {
        NavigationStack {
            Form {
                Section("Kokoro 离线音色") {
                    Picker("音色", selection: $store.settings.voiceSpeaker) {
                        ForEach(manager.voices) { v in
                            Text(v.label).tag(v.id)
                        }
                    }
                    .pickerStyle(.inline)
                }

                Section("语速与响度增益") {
                    VStack(alignment: .leading) {
                        HStack {
                            Text("播报语速")
                            Spacer()
                            Text(String(format: "%.2fx", store.settings.voiceSpeed))
                                .foregroundStyle(AppTheme.accentBlue)
                        }
                        Slider(value: $store.settings.voiceSpeed, in: 0.85...1.30, step: 0.05)
                    }

                    VStack(alignment: .leading) {
                        HStack {
                            Text("外放响度增益")
                            Spacer()
                            Text("\(Int(store.settings.voiceVolumeBoost * 100))%")
                                .foregroundStyle(AppTheme.accentEmerald)
                        }
                        Slider(value: $store.settings.voiceVolumeBoost, in: 1.0...2.2, step: 0.1)
                    }
                }

                Section("语音行为") {
                    Toggle("口语化精简提示词", isOn: $store.settings.voiceSpokenPrompt)
                    Toggle("语音通话开启深度思考", isOn: $store.settings.voiceThinkInCall)
                }
            }
            .navigationTitle("离线语音参数")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        store.persist()
                        showVoiceSheet = false
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
