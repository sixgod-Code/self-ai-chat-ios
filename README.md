# 自建AI对话 iOS (Self AI Chat for iOS)

**100% 零第三方私密自建 AI 文字 + 视觉识图 + 实时语音通话原生 SwiftUI iOS 客户端**

专为 iPhone（iOS 17+ / arm64）打造的原生 SwiftUI 客户端，与 Android 版 [self-ai-chat](https://github.com/sixgod-Code/self-ai-chat) 共享同一套私有服务端（`llama.cpp` / `llama-swap` / `Ollama` + 本地离线 `voice_gateway.py` SenseVoice STT & Kokoro TTS）。

---

## 核心特性

1. **100% 零第三方隐私直连**
   - 直接连接您局域网或私有 VPS 的 OpenAI 兼容端点（同时支持明文内网 HTTP 与公网 HTTPS）。
   - 所有会话记录仅保存在 iPhone 本地 Documents 目录，零云端同步、零第三方埋点。
2. **原生 `AVAudioEngine` 私密离线实时语音通话**
   - 启用 iPhone 硬件级回声消除（AEC，`.voiceChat` 模式）与 16kHz 单声道 PCM 精准采样。
   - **自动连续对话（自适应底噪校准 + 360ms 预录防吞字 + 1.25s 静音自动发送）** 与 **按住说话** 双模式一键切换。
   - 流式分句并发预合成 Kokoro 24kHz 神经语音，跳过 `<think>` 与代码块，**60fps 动态声纹光球，轻触随时打断**。
   - 通话记录自动沉淀回文字会话。
3. **完整桌面级文字与多模态识图**
   - `URLSession.bytes` 真实逐字 SSE 流式输出、实时 `tok/s` 测速、可折叠 `<think>` / `reasoning_content` 思考链、Markdown 与代码块一键复制。
   - 原生 `PhotosUI` 选图压缩并按 OpenAI `image_url` 发送给本地视觉模型（如 Qwen/Gemma `mmproj`）。
   - 支持多节点管理、一键同步 `/v1/models`、识别 `-web` 联网模型别名、Markdown 一键导出。

---

## 安装方式（免 Mac · GitHub Actions 云构建 `.ipa`）

1. 从本仓库 **Releases** 或 **Actions → Build iOS IPA → Artifacts** 下载最新 `SelfAiChat-iOS-v1.0.0.ipa`。
2. 使用以下任一方式安装到 iPhone：
   - **SideStore（推荐，免费 Apple ID 无线自动续签）**：Windows 首次连线安装 SideStore 后，直接在手机上导入 `.ipa` 安装，之后连自家 Wi-Fi 即可无线续签。
   - **Sideloadly / AltStore**（Windows / macOS 电脑侧载）。
   - **付费开发者账号 / 自有个人证书**：使用 Feather / ESign / Xcode 直接签名安装（1 年有效）。
3. 打开 **自建AI对话** → 点右上角 **⚙ 设置** → 编辑节点填入您的私有地址（例如 `http://192.168.x.x/v1`）与 API Key → 点 **「测试连接并同步模型」** 即可开聊！

---

## 许可协议

MIT License
