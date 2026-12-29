import PhotosUI
import SwiftUI
import UIKit

struct ChatView: View {
    @EnvironmentObject var store: ChatStore
    @State private var inputText = ""
    @State private var showSessions = false
    @State private var showModelPicker = false
    @State private var showSettings = false
    @State private var showVoiceCall = false
    @State private var selectedPhotoItems: [PhotosPickerItem] = []
    @FocusState private var inputFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            topHeader

            Divider().overlay(AppTheme.borderSubtle)

            if let session = store.activeSession, !session.messages.isEmpty {
                messageScrollList(messages: session.messages)
            } else {
                welcomeView
            }

            Divider().overlay(AppTheme.borderSubtle)

            inputBar
        }
        .background(AppTheme.bgCanvas.ignoresSafeArea())
        .sheet(isPresented: $showSessions) {
            SessionListView()
                .environmentObject(store)
        }
        .sheet(isPresented: $showModelPicker) {
            ModelPickerView()
                .environmentObject(store)
        }
        .sheet(isPresented: $showSettings) {
            NodeSettingsView()
                .environmentObject(store)
        }
        .fullScreenCover(isPresented: $showVoiceCall) {
            VoiceCallView()
                .environmentObject(store)
        }
        .onChange(of: selectedPhotoItems) { _, newItems in
            guard !newItems.isEmpty else { return }
            Task {
                for item in newItems {
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let img = UIImage(data: data) {
                        await MainActor.run {
                            store.addImageAttachment(img)
                        }
                    }
                }
                await MainActor.run {
                    selectedPhotoItems.removeAll()
                }
            }
        }
    }

    // MARK: - Top Header

    private var topHeader: some View {
        HStack(spacing: 10) {
            Button {
                showSessions = true
            } label: {
                Image(systemName: "line.3.horizontal")
                    .font(.title3)
                    .foregroundStyle(AppTheme.textPrimary)
                    .frame(width: 36, height: 36)
            }

            Button {
                showModelPicker = true
            } label: {
                HStack(spacing: 6) {
                    Circle()
                        .fill(store.activeModelId.isEmpty ? AppTheme.accentAmber : AppTheme.accentEmerald)
                        .frame(width: 8, height: 8)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(store.activeModelId.isEmpty ? "未同步模型 · 点设置" : shortName(store.activeModelId))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppTheme.textPrimary)
                            .lineLimit(1)
                        Text(store.activeNode?.name ?? "未配置节点")
                            .font(.caption2)
                            .foregroundStyle(AppTheme.textSecondary)
                            .lineLimit(1)
                    }
                    Image(systemName: "chevron.down")
                        .font(.caption2)
                        .foregroundStyle(AppTheme.textMuted)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(AppTheme.bgElevated)
                .clipShape(Capsule())
                .overlay(Capsule().stroke(AppTheme.borderSubtle, lineWidth: 1))
            }

            Spacer()

            Button {
                store.createNewSession()
            } label: {
                Image(systemName: "square.and.pencil")
                    .font(.title3)
                    .foregroundStyle(AppTheme.textPrimary)
                    .frame(width: 34, height: 34)
            }

            Button {
                showSettings = true
            } label: {
                Image(systemName: "gearshape")
                    .font(.title3)
                    .foregroundStyle(AppTheme.textPrimary)
                    .frame(width: 34, height: 34)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(AppTheme.bgSurface)
    }

    // MARK: - Welcome Empty State

    private var welcomeView: some View {
        ScrollView {
            VStack(spacing: 20) {
                Spacer(minLength: 40)

                ZStack {
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [AppTheme.accentBlue.opacity(0.35), AppTheme.accentEmerald.opacity(0.08), .clear],
                                center: .center,
                                startRadius: 10,
                                endRadius: 65
                            )
                        )
                        .frame(width: 120, height: 120)
                    Image(systemName: "cpu.fill")
                        .font(.system(size: 44))
                        .foregroundStyle(AppTheme.accentBlue)
                }

                VStack(spacing: 8) {
                    Text("自建AI对话")
                        .font(.title.bold())
                        .foregroundStyle(AppTheme.textPrimary)
                    Text("100% 零第三方 · 直连您的私有本地大模型与离线语音网关")
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 28)
                }

                Button {
                    showVoiceCall = true
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "waveform.circle.fill")
                            .font(.title2)
                        Text("立即进入零第三方私密语音通话")
                            .font(.headline)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 22)
                    .padding(.vertical, 14)
                    .background(
                        LinearGradient(
                            colors: [Color(hex: 0x059669), Color(hex: 0x2563EB)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .clipShape(Capsule())
                    .shadow(color: AppTheme.accentEmerald.opacity(0.25), radius: 12, y: 6)
                }

                if store.activeModelId.isEmpty {
                    Button {
                        showSettings = true
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "server.rack")
                            Text("配置私有节点（如 192.168.x.x）并同步模型")
                                .font(.subheadline.weight(.medium))
                        }
                        .foregroundStyle(AppTheme.accentAmber)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(AppTheme.accentAmber.opacity(0.12))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                } else {
                    VStack(spacing: 10) {
                        quickPromptChip("帮我梳理一下今天的工作重点")
                        quickPromptChip("用通俗的话解释 Vulkan 统一显存的原理")
                        quickPromptChip("写一段简洁的 Python 异步请求示例")
                    }
                    .padding(.top, 8)
                }

                Spacer(minLength: 30)
            }
            .frame(maxWidth: .infinity)
        }
        .onTapGesture { inputFocused = false }
    }

    private func quickPromptChip(_ text: String) -> some View {
        Button {
            store.sendTextMessage(text)
        } label: {
            Text(text)
                .font(.subheadline)
                .foregroundStyle(AppTheme.textSecondary)
                .frame(maxWidth: 320, alignment: .leading)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(AppTheme.bgSurface)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(AppTheme.borderSubtle, lineWidth: 1)
                )
        }
    }

    // MARK: - Message List

    private func messageScrollList(messages: [ChatMessage]) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 14) {
                    ForEach(messages) { msg in
                        MessageBubbleRow(message: msg)
                            .id(msg.id)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 14)
            }
            .onTapGesture { inputFocused = false }
            .onChange(of: messages.last?.content) { _, _ in
                if let lastId = messages.last?.id {
                    withAnimation(.easeOut(duration: 0.12)) {
                        proxy.scrollTo(lastId, anchor: .bottom)
                    }
                }
            }
            .onChange(of: messages.count) { _, _ in
                if let lastId = messages.last?.id {
                    withAnimation(.easeOut(duration: 0.15)) {
                        proxy.scrollTo(lastId, anchor: .bottom)
                    }
                }
            }
        }
    }

    // MARK: - Input Bar

    private var inputBar: some View {
        VStack(spacing: 8) {
            // Pending vision image thumbnails
            if !store.pendingImages.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(store.pendingImages) { att in
                            ZStack(alignment: .topTrailing) {
                                if let data = Data(base64Encoded: att.jpegBase64),
                                   let uiImg = UIImage(data: data) {
                                    Image(uiImage: uiImg)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 64, height: 64)
                                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                }
                                Button {
                                    store.removeAttachment(att.id)
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.caption)
                                        .foregroundStyle(.white, AppTheme.accentRose)
                                        .offset(x: 4, y: -4)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 6)
                }
            }

            HStack(alignment: .bottom, spacing: 8) {
                PhotosPicker(selection: $selectedPhotoItems, maxSelectionCount: 4, matching: .images) {
                    Image(systemName: "photo.badge.plus")
                        .font(.title3)
                        .foregroundStyle(AppTheme.textSecondary)
                        .frame(width: 36, height: 36)
                }

                TextField("输入消息（支持拍照识图）…", text: $inputText, axis: .vertical)
                    .lineLimit(1...5)
                    .font(.system(size: 15.5))
                    .foregroundStyle(AppTheme.textPrimary)
                    .focused($inputFocused)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(AppTheme.bgInput)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(inputFocused ? AppTheme.borderAccent : AppTheme.borderSubtle, lineWidth: 1)
                    )

                if store.isStreaming {
                    Button {
                        store.stopStreaming()
                    } label: {
                        Image(systemName: "stop.fill")
                            .font(.subheadline)
                            .foregroundStyle(.white)
                            .frame(width: 36, height: 36)
                            .background(AppTheme.accentRose)
                            .clipShape(Circle())
                    }
                } else if inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && store.pendingImages.isEmpty {
                    Button {
                        inputFocused = false
                        showVoiceCall = true
                    } label: {
                        Image(systemName: "mic.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: 36, height: 36)
                            .background(AppTheme.accentEmerald)
                            .clipShape(Circle())
                    }
                } else {
                    Button {
                        let toSend = inputText
                        inputText = ""
                        store.sendTextMessage(toSend)
                    } label: {
                        Image(systemName: "arrow.up")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.white)
                            .frame(width: 36, height: 36)
                            .background(AppTheme.bgBubbleUser)
                            .clipShape(Circle())
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .background(AppTheme.bgSurface)
    }

    private func shortName(_ id: String) -> String {
        if let idx = id.lastIndex(of: "/") {
            return String(id[id.index(after: idx)...])
        }
        return id
    }
}

private struct MessageBubbleRow: View {
    @EnvironmentObject var store: ChatStore
    let message: ChatMessage
    @State private var copied = false

    var body: some View {
        if message.role == .user {
            HStack {
                Spacer(minLength: 48)
                VStack(alignment: .trailing, spacing: 6) {
                    if !message.attachments.isEmpty {
                        HStack(spacing: 6) {
                            ForEach(message.attachments) { att in
                                if let data = Data(base64Encoded: att.jpegBase64),
                                   let uiImg = UIImage(data: data) {
                                    Image(uiImage: uiImg)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 110, height: 110)
                                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                }
                            }
                        }
                    }
                    Text(message.content)
                        .font(.system(size: 15.5))
                        .foregroundStyle(.white)
                        .textSelection(.enabled)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(AppTheme.bgBubbleUser)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                // Header metadata
                HStack(spacing: 6) {
                    Text(shortModelName(message.modelId))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.accentBlue)
                    if !message.statusText.isEmpty {
                        Text("· \(message.statusText)")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(message.isStreaming ? AppTheme.accentEmerald : AppTheme.textMuted)
                    }
                    Spacer()
                    if !message.content.isEmpty && !message.isStreaming {
                        Button {
                            UIPasteboard.general.string = message.content
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            copied = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
                        } label: {
                            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                                .font(.caption)
                                .foregroundStyle(copied ? AppTheme.accentEmerald : AppTheme.textMuted)
                        }
                    }
                }

                // Collapsible <think> block
                if !message.thinking.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Button {
                            store.toggleThinkingExpanded(messageId: message.id)
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "brain.head.profile")
                                    .font(.caption)
                                Text(message.isStreaming && message.content.isEmpty ? "深度思考中…" : "深度思考过程 (\(message.thinking.count) 字)")
                                    .font(.caption.weight(.medium))
                                Spacer()
                                Image(systemName: message.thinkingExpanded ? "chevron.up" : "chevron.down")
                                    .font(.caption2)
                            }
                            .foregroundStyle(AppTheme.accentViolet)
                        }

                        if message.thinkingExpanded {
                            Text(message.thinking)
                                .font(.system(size: 13))
                                .foregroundStyle(AppTheme.textThinking)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(10)
                    .background(AppTheme.bgThinking)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(AppTheme.accentViolet.opacity(0.25), lineWidth: 1)
                    )
                }

                if let err = message.error {
                    Text(err)
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.accentRose)
                } else if !message.content.isEmpty {
                    MarkdownMessageView(text: message.content)
                } else if message.isStreaming {
                    HStack(spacing: 8) {
                        ProgressView()
                            .tint(AppTheme.accentBlue)
                            .scaleEffect(0.8)
                        Text(message.statusText.isEmpty ? "模型响应中…" : message.statusText)
                            .font(.caption)
                            .foregroundStyle(AppTheme.textSecondary)
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppTheme.bgBubbleAssistant)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(AppTheme.borderSubtle, lineWidth: 1)
            )
        }
    }

    private func shortModelName(_ id: String) -> String {
        if id.isEmpty { return "AI" }
        if let idx = id.lastIndex(of: "/") {
            return String(id[id.index(after: idx)...])
        }
        return id
    }
}
