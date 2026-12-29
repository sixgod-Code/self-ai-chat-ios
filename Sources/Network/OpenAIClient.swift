import Foundation

struct ModelsFetchResult {
    let models: [String]
    let latencyMs: Int
    let error: String?
}

struct StreamProgress {
    let content: String
    let thinking: String
    let statusText: String
    let tokensPerSec: Double
    let tokenCount: Int
    let elapsedMs: Int
}

struct ApiChatMessage {
    let role: String
    let content: String
    let imageBase64List: [String]

    init(role: String, content: String, imageBase64List: [String] = []) {
        self.role = role
        self.content = content
        self.imageBase64List = imageBase64List
    }
}

final class OpenAIClient {
    private let session: URLSession

    init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 240
        cfg.timeoutIntervalForResource = 600
        cfg.waitsForConnectivity = false
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        self.session = URLSession(configuration: cfg)
    }

    static func normalizeBaseUrl(_ raw: String) -> String {
        var u = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while u.hasSuffix("/") { u.removeLast() }
        let lower = u.lowercased()
        for suffix in ["/chat/completions", "/completions", "/models"] {
            if lower.hasSuffix(suffix) {
                u = String(u.dropLast(suffix.count))
                while u.hasSuffix("/") { u.removeLast() }
                break
            }
        }
        let normLower = u.lowercased()
        if normLower.hasSuffix("/v1") || normLower.hasSuffix("/v1beta") {
            return u
        }
        return "\(u)/v1"
    }

    func fetchModels(node: ServerNode) async -> ModelsFetchResult {
        let base = Self.normalizeBaseUrl(node.baseUrl)
        guard let url = URL(string: "\(base)/models") else {
            return ModelsFetchResult(models: [], latencyMs: 0, error: "无效的 Base URL")
        }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = 15
        let key = node.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !key.isEmpty {
            req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }

        let start = CFAbsoluteTimeGetCurrent()
        do {
            let (data, response) = try await session.data(for: req)
            let latency = Int((CFAbsoluteTimeGetCurrent() - start) * 1000)
            guard let http = response as? HTTPURLResponse else {
                return ModelsFetchResult(models: [], latencyMs: latency, error: "非 HTTP 响应")
            }
            if !(200...299).contains(http.statusCode) {
                let preview = String(data: data.prefix(200), encoding: .utf8) ?? ""
                return ModelsFetchResult(models: [], latencyMs: latency, error: "HTTP \(http.statusCode): \(preview)")
            }
            guard
                let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                let arr = obj["data"] as? [[String: Any]]
            else {
                return ModelsFetchResult(models: [], latencyMs: latency, error: "返回格式非标准 OpenAI /models")
            }
            let ids = Set(arr.compactMap { $0["id"] as? String }.filter { !$0.isEmpty }).sorted()
            return ModelsFetchResult(models: ids, latencyMs: latency, error: nil)
        } catch {
            let latency = Int((CFAbsoluteTimeGetCurrent() - start) * 1000)
            return ModelsFetchResult(models: [], latencyMs: latency, error: error.localizedDescription)
        }
    }

    func streamChat(
        node: ServerNode,
        modelId: String,
        history: [ApiChatMessage],
        settings: AppSettings,
        onProgress: @escaping @MainActor (StreamProgress) -> Void,
        onComplete: @escaping @MainActor (StreamProgress) -> Void,
        onError: @escaping @MainActor (String) -> Void
    ) async {
        let base = Self.normalizeBaseUrl(node.baseUrl)
        guard let url = URL(string: "\(base)/chat/completions") else {
            await onError("无效的节点地址")
            return
        }

        var messagesArr: [[String: Any]] = []
        let trimmedPrompt = settings.systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedPrompt.isEmpty {
            messagesArr.append(["role": "system", "content": trimmedPrompt])
        }
        for msg in history {
            if msg.imageBase64List.isEmpty {
                messagesArr.append(["role": msg.role, "content": msg.content])
            } else {
                var parts: [[String: Any]] = []
                if !msg.content.isEmpty {
                    parts.append(["type": "text", "text": msg.content])
                }
                for b64 in msg.imageBase64List {
                    parts.append([
                        "type": "image_url",
                        "image_url": ["url": "data:image/jpeg;base64,\(b64)"]
                    ])
                }
                messagesArr.append(["role": msg.role, "content": parts])
            }
        }

        var payload: [String: Any] = [
            "model": modelId,
            "messages": messagesArr,
            "stream": true,
            "temperature": settings.temperature,
            "max_tokens": settings.maxTokens
        ]
        if !settings.enableThinking {
            payload["chat_template_kwargs"] = ["enable_thinking": false]
        }

        guard let bodyData = try? JSONSerialization.data(withJSONObject: payload) else {
            await onError("构造请求 JSON 失败")
            return
        }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.httpBody = bodyData
        req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        req.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        req.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        let key = node.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !key.isEmpty {
            req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }

        let requestStart = CFAbsoluteTimeGetCurrent()
        var firstTokenAt: CFAbsoluteTime = 0
        var chunkCount = 0
        var serverTokPerSec = 0.0
        var serverTokenCount = 0
        var lastEmitAt: CFAbsoluteTime = 0
        let parser = ThinkTagStreamParser()

        func makeSnapshot(statusOverride: String? = nil) -> StreamProgress {
            let now = CFAbsoluteTimeGetCurrent()
            let elapsedMs = max(1, Int((now - requestStart) * 1000))
            let genSec = firstTokenAt > 0 ? max(0.1, now - firstTokenAt) : 0.0
            let liveTps: Double
            if serverTokPerSec > 0 {
                liveTps = serverTokPerSec
            } else if genSec > 0 && chunkCount > 1 {
                liveTps = Double(chunkCount) / genSec
            } else {
                liveTps = 0.0
            }
            let displayTokens = serverTokenCount > 0 ? serverTokenCount : chunkCount
            let curContent = parser.currentContent
            let curThinking = parser.currentThinking
            let status: String
            if let ov = statusOverride {
                status = ov
            } else if curContent.isEmpty && !curThinking.isEmpty {
                status = "思考中…"
            } else if liveTps > 0 {
                status = String(format: "%.1f tok/s", liveTps)
            } else {
                status = "生成中…"
            }
            return StreamProgress(
                content: curContent,
                thinking: curThinking,
                statusText: status,
                tokensPerSec: liveTps,
                tokenCount: displayTokens,
                elapsedMs: elapsedMs
            )
        }

        func ingestJSON(_ obj: [String: Any]) {
            if let timings = obj["timings"] as? [String: Any] {
                if let pps = timings["predicted_per_second"] as? Double, pps > 0 {
                    serverTokPerSec = pps
                }
                if let pn = timings["predicted_n"] as? Int, pn > 0 {
                    serverTokenCount = pn
                }
            }
            if let usage = obj["usage"] as? [String: Any],
               let ct = usage["completion_tokens"] as? Int, ct > 0 {
                serverTokenCount = ct
            }
            guard let choices = obj["choices"] as? [[String: Any]], let first = choices.first else {
                return
            }
            let delta = (first["delta"] as? [String: Any]) ?? (first["message"] as? [String: Any])
            guard let d = delta else { return }

            let reasoning = (d["reasoning_content"] as? String) ?? (d["reasoning"] as? String) ?? ""
            let text = (d["content"] as? String) ?? ""

            if !reasoning.isEmpty || !text.isEmpty {
                if firstTokenAt == 0 {
                    firstTokenAt = CFAbsoluteTimeGetCurrent()
                }
                chunkCount += 1
            }
            if !reasoning.isEmpty { parser.appendReasoning(reasoning) }
            if !text.isEmpty { parser.appendContent(text) }
        }

        await onProgress(makeSnapshot(statusOverride: "连接节点 / 模型加载中…"))

        do {
            let (bytes, response) = try await session.bytes(for: req)
            guard let http = response as? HTTPURLResponse else {
                await onError("非 HTTP 响应")
                return
            }
            if !(200...299).contains(http.statusCode) {
                var errBytes = Data()
                for try await b in bytes {
                    errBytes.append(b)
                    if errBytes.count >= 300 { break }
                }
                let errStr = String(data: errBytes, encoding: .utf8) ?? ""
                await onError("HTTP \(http.statusCode): \(errStr.isEmpty ? HTTPURLResponse.localizedString(forStatusCode: http.statusCode) : errStr)")
                return
            }

            let contentType = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
            if contentType.contains("application/json") && !contentType.contains("event-stream") {
                var fullData = Data()
                for try await b in bytes { fullData.append(b) }
                if let obj = try? JSONSerialization.jsonObject(with: fullData) as? [String: Any] {
                    ingestJSON(obj)
                }
            } else {
                for try await line in bytes.lines {
                    if Task.isCancelled { break }
                    let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                    if trimmed.isEmpty || trimmed.hasPrefix(":") { continue }
                    guard trimmed.hasPrefix("data:") else { continue }
                    let dataStr = String(trimmed.dropFirst(5)).trimmingCharacters(in: .whitespaces)
                    if dataStr == "[DONE]" { break }
                    guard
                        let jsonData = dataStr.data(using: .utf8),
                        let obj = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any]
                    else { continue }
                    ingestJSON(obj)
                    let now = CFAbsoluteTimeGetCurrent()
                    if now - lastEmitAt >= 0.055 {
                        lastEmitAt = now
                        await onProgress(makeSnapshot())
                    }
                }
            }

            parser.flush()
            let now = CFAbsoluteTimeGetCurrent()
            let totalMs = max(1, Int((now - requestStart) * 1000))
            let genSec = firstTokenAt > 0 ? max(0.1, now - firstTokenAt) : Double(totalMs) / 1000.0
            let finalTps = serverTokPerSec > 0 ? serverTokPerSec : (chunkCount > 0 ? Double(chunkCount) / genSec : 0.0)
            let finalTokens = serverTokenCount > 0 ? serverTokenCount : chunkCount
            let finalContent = parser.currentContent.drop(while: { $0 == "\n" })
            let finalStatus: String
            if Task.isCancelled {
                finalStatus = "已停止"
            } else if finalTps > 0 {
                finalStatus = String(format: "%.1f tok/s", finalTps)
            } else {
                finalStatus = "完成"
            }

            let done = StreamProgress(
                content: String(finalContent),
                thinking: parser.currentThinking.trimmingCharacters(in: .whitespacesAndNewlines),
                statusText: finalStatus,
                tokensPerSec: finalTps,
                tokenCount: finalTokens,
                elapsedMs: totalMs
            )
            await onComplete(done)
        } catch is CancellationError {
            parser.flush()
            let done = makeSnapshot(statusOverride: "已停止")
            await onComplete(done)
        } catch let urlErr as URLError where urlErr.code == .cancelled {
            parser.flush()
            let done = makeSnapshot(statusOverride: "已停止")
            await onComplete(done)
        } catch {
            await onError("网络错误: \(error.localizedDescription)")
        }
    }
}
