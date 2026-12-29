# 自建AI对话 iOS (Self AI Chat for iOS)

**100% 零第三方私密自建 AI 文字 + 视觉识图 + 实时语音通话原生 SwiftUI iOS 客户端**

专为 iPhone（iOS 17+ / arm64）打造的原生 SwiftUI 客户端，与 Android 版 [self-ai-chat](https://github.com/sixgod-Code/self-ai-chat) 共享同一套私有服务端（`llama.cpp` / `llama-swap` / `Ollama` + 本地离线 `voice_gateway.py` SenseVoice STT & Kokoro TTS）。

> 无需 Mac 电脑：源码通过本仓库 GitHub Actions（`macos-latest`）自动云编译 `.ipa`，在 Windows 电脑上用开源工具 **`iloader`** 直接装入 iPhone 即可使用。

---

## 核心特性

1. **100% 零第三方隐私直连**
   - 直接连接局域网或私有 VPS 的 OpenAI 兼容端点（同时支持明文内网 HTTP 与公网 HTTPS）。
   - 所有会话记录仅保存在 iPhone 本地 `Documents` 目录，零云端同步、零第三方埋点。
2. **原生 `AVAudioEngine` 私密离线实时语音通话**
   - 启用 iPhone 硬件级回声消除（AEC，`.voiceChat` 模式）与 16kHz 单声道 PCM 精准采样。
   - **自动连续对话（自适应底噪校准 + 360ms 预录防吞字 + 1.25s 静音自动发送）** 与 **按住说话** 双模式一键切换。
   - 流式分句并发预合成 Kokoro 24kHz 神经语音，跳过 `<think>` 与代码块，**60fps 动态声纹光球，轻触随时打断**。
   - 通话记录自动沉淀回文字会话。
3. **完整桌面级文字与多模态识图**
   - `URLSession.bytes` 真实逐字 SSE 流式输出、实时 `tok/s` 测速、可折叠 `<think>` / `reasoning_content` 思考链、Markdown 与代码块一键复制。
   - 原生 `PhotosUI` 选图压缩（1280px JPEG）并按 OpenAI `image_url` 发送给本地视觉模型（如 Qwen / Gemma `mmproj`）。
   - 支持多节点管理、一键同步 `/v1/models`、识别 `-web` 联网模型别名、Markdown 一键导出。

---

## Windows + iPhone 安装指南（实测可用 · 免 Mac）

> **为什么直接用 `iloader` 安装，而不用 SideStore / AltStore / StosVPN？**
> - `StosVPN` / `LocalDevVPN` 均已从 App Store 下架；
> - 截至 2026 年 12 月底，苹果修改认证接口导致 SideStore / AltStore 全版本登录失效（`HTTP 401` / `503` / `-20970`，见 `SideStore/SideStore#1882`），WireGuard + EMProxy 也存在兼容性问题；
> - 实测开源工具 **`iloader`**（底层基于 Rust `isideload`）已适配最新苹果接口，无需安装庞大 iTunes 主程序，直接连线安装与续签最稳、最省心。

### 第 1 步：下载最新 `.ipa` 安装包

从本仓库 **[Releases](https://github.com/sixgod-Code/self-ai-chat-ios/releases)** 下载最新 `SelfAiChat-iOS-*.ipa` 到电脑本地。

### 第 2 步：准备 Windows 侧载环境（仅首次需要）

在 Windows PowerShell 中直接运行本仓库提供的一键安装脚本：

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\setup-windows-sideload.ps1
```

脚本会自动完成两件事（全官方源，不装多余软件）：
1. 从苹果官方桌面版安装包中**仅提取并安装**精简驱动 **`AppleMobileDeviceSupport64.msi`**（不装完整的 iTunes，也不会装微软商店版）；
2. 自动下载并安装最新版开源侧载工具 **[iloader](https://github.com/nab138/iloader/releases)**（实测 `v2.4.8+`），并校验 `Apple Mobile Device Service` 已正常启动。

> 若您电脑已安装官方桌面版 iTunes（非 Microsoft Store 版），脚本会自动跳过驱动安装，仅安装 `iloader`。

### 第 3 步：安装到 iPhone

1. 用数据线将 iPhone 连接到 Windows 电脑，解锁手机并在弹窗中点 **「信任此电脑」**。
2. 打开 **`iloader`** → 登录您的免费 Apple ID（通过苹果官方 2FA 双重验证）。
3. 在 `iloader` 中选择下载好的 **`SelfAiChat-iOS-v1.0.0.ipa`**，点击安装，约 10 秒即可出现在 iPhone 桌面。

### 第 4 步：iPhone 首次打开授权（仅首次需要）

1. **信任开发者证书**：`设置 → 通用 → VPN 与设备管理` → 点您的 Apple ID 证书 → **信任**。
2. **开启开发者模式**（iOS 16+ 必须）：`设置 → 隐私与安全性 → 开发者模式` → 打开并按提示**重启手机**，重启后点「打开」。

### 第 5 步：连接您的自建 AI 服务端

打开桌面的 **自建AI对话** → 点右上角 **⚙ 设置** → 新增或编辑节点：
- **接口地址**：填写您的 OpenAI 兼容端点，例如：
  - 局域网本地节点：`http://192.168.x.x/v1`
  - 公网私有 HTTPS 节点：`https://your-domain.example/v1`
- **API Key**：填写您自建服务端的访问密钥
- 点 **「测试连接并同步模型」**，出现模型列表后即可开始文字聊天、发图识图和实时语音通话。

---

## 7 天到期无损续签（仅需 10 秒）

使用免费 Apple ID 侧载的 App 有效期为 **7 天**。到期前（或刚过期打不开时）：

1. **切勿删除手机上的「自建AI对话」**；
2. 手机数据线连接电脑，打开 **`iloader`**；
3. 重新选择同一个 `SelfAiChat-iOS-*.ipa` **直接覆盖安装**；
4. 10 秒完成续签，有效期重置为 7 天，**所有聊天记录、节点配置与偏好设置 100% 完整保留**。

> 如拥有苹果付费开发者账号（$99/年）或个人签名证书，直接签名安装后有效期为 1 年，无需每 7 天续签。

---

## 自行修改与云端构建

本仓库使用 [XcodeGen](https://github.com/yonaskolb/XcodeGen) 维护工程配置（`project.yml`），通过 `.github/workflows/build-ios.yml` 在 GitHub Actions `macos-latest` 上约 50 秒自动编译无签名 `.ipa`：

1. Fork 或克隆本仓库，修改 `Sources/` 下的 SwiftUI 代码；
2. 推送到 `main` 分支（或手动触发 `Build iOS IPA` Workflow）；
3. 在 **Actions → Artifacts** 下载新构建的 `SelfAiChat-iOS.ipa`，用 `iloader` 覆盖安装到 iPhone 即可。

---

## 目录结构

```text
├── .github/workflows/build-ios.yml   # GitHub Actions 免 Mac 自动编译 IPA
├── Resources/                        # Info.plist 与 1024x1024 应用图标
├── Sources/                          # 100% 原生 SwiftUI 源码（零第三方依赖）
│   ├── Models/                       # 会话、消息、节点模型
│   ├── Network/                      # SSE 流式客户端 & <think> 解析器
│   ├── Storage/                      # 本地 JSON 持久化与状态管理
│   ├── UI/                           # 聊天页、Markdown、声纹球、通话页、设置页
│   └── Voice/                        # AVAudioEngine AEC + VAD + 并发 TTS 管线
├── scripts/
│   └── setup-windows-sideload.ps1    # Windows 一键装 Apple USB 驱动 + iloader
└── project.yml                       # XcodeGen 项目定义
```

---

## 许可协议

MIT License
