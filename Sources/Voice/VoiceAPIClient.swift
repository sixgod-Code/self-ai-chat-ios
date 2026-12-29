import Foundation

final class VoiceAPIClient {
    private let session: URLSession

    static let defaultVoices: [VoiceOption] = [
        VoiceOption(id: "zf_001", label: "温柔女声 (zf_001)", lang: "zh"),
        VoiceOption(id: "zf_002", label: "清亮女声 (zf_002)", lang: "zh"),
        VoiceOption(id: "zf_004", label: "知性女声 (zf_004)", lang: "zh"),
        VoiceOption(id: "zf_008", label: "甜美女声 (zf_008)", lang: "zh"),
        VoiceOption(id: "zm_009", label: "温润男声 (zm_009)", lang: "zh"),
        VoiceOption(id: "zm_010", label: "沉稳男声 (zm_010)", lang: "zh"),
        VoiceOption(id: "zm_014", label: "磁性男声 (zm_014)", lang: "zh"),
        VoiceOption(id: "af_maple", label: "English Female (af_maple)", lang: "en")
    ]

    init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 60
        cfg.timeoutIntervalForResource = 90
        self.session = URLSession(configuration: cfg)
    }

    func fetchVoices(node: ServerNode) async -> [VoiceOption] {
        let base = OpenAIClient.normalizeBaseUrl(node.baseUrl)
        guard let url = URL(string: "\(base)/audio/voices") else { return Self.defaultVoices }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = 10
        let key = node.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !key.isEmpty {
            req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }
        do {
            let (data, response) = try await session.data(for: req)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                return Self.defaultVoices
            }
            struct VoicesResp: Decodable { let voices: [VoiceOption] }
            let decoded = try JSONDecoder().decode(VoicesResp.self, from: data)
            return decoded.voices.isEmpty ? Self.defaultVoices : decoded.voices
        } catch {
            return Self.defaultVoices
        }
    }

    func transcribe(node: ServerNode, wavData: Data) async -> Result<String, Error> {
        let base = OpenAIClient.normalizeBaseUrl(node.baseUrl)
        guard let url = URL(string: "\(base)/audio/transcriptions") else {
            return .failure(NSError(domain: "VoiceAPI", code: -1, userInfo: [NSLocalizedDescriptionKey: "无效节点地址"]))
        }

        let boundary = "Boundary-\(UUID().uuidString)"
        var body = Data()

        func appendField(name: String, value: String) {
            body.append("--\(boundary)\r\n".data(using: .utf8)!)
            body.append("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".data(using: .utf8)!)
            body.append("\(value)\r\n".data(using: .utf8)!)
        }

        appendField(name: "model", value: "sensevoice-small")
        appendField(name: "language", value: "auto")
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"file\"; filename=\"speech.wav\"\r\n".data(using: .utf8)!)
        body.append("Content-Type: audio/wav\r\n\r\n".data(using: .utf8)!)
        body.append(wavData)
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.httpBody = body
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        let key = node.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !key.isEmpty {
            req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }

        do {
            let (data, response) = try await session.data(for: req)
            guard let http = response as? HTTPURLResponse else {
                return .failure(NSError(domain: "VoiceAPI", code: -2, userInfo: [NSLocalizedDescriptionKey: "非 HTTP 响应"]))
            }
            if !(200...299).contains(http.statusCode) {
                let msg = String(data: data.prefix(180), encoding: .utf8) ?? ""
                return .failure(NSError(domain: "VoiceAPI", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "STT HTTP \(http.statusCode): \(msg)"]))
            }
            if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let text = obj["text"] as? String {
                return .success(text.trimmingCharacters(in: .whitespacesAndNewlines))
            }
            let fallback = (String(data: data, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return .success(fallback)
        } catch {
            return .failure(error)
        }
    }

    func synthesize(node: ServerNode, text: String, voice: String, speed: Double) async -> Result<Data, Error> {
        let base = OpenAIClient.normalizeBaseUrl(node.baseUrl)
        guard let url = URL(string: "\(base)/audio/speech") else {
            return .failure(NSError(domain: "VoiceAPI", code: -1, userInfo: [NSLocalizedDescriptionKey: "无效节点地址"]))
        }

        let clampedSpeed = min(1.45, max(0.75, speed))
        let payload: [String: Any] = [
            "model": "kokoro-v1.1",
            "input": text,
            "voice": voice.isEmpty ? "zf_001" : voice,
            "speed": clampedSpeed,
            "response_format": "wav"
        ]
        guard let bodyData = try? JSONSerialization.data(withJSONObject: payload) else {
            return .failure(NSError(domain: "VoiceAPI", code: -3, userInfo: [NSLocalizedDescriptionKey: "构造 TTS 请求失败"]))
        }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.httpBody = bodyData
        req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        let key = node.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !key.isEmpty {
            req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }

        do {
            let (data, response) = try await session.data(for: req)
            guard let http = response as? HTTPURLResponse else {
                return .failure(NSError(domain: "VoiceAPI", code: -2, userInfo: [NSLocalizedDescriptionKey: "非 HTTP 响应"]))
            }
            if !(200...299).contains(http.statusCode) {
                let msg = String(data: data.prefix(180), encoding: .utf8) ?? ""
                return .failure(NSError(domain: "VoiceAPI", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "TTS HTTP \(http.statusCode): \(msg)"]))
            }
            if data.count < 44 {
                return .failure(NSError(domain: "VoiceAPI", code: -4, userInfo: [NSLocalizedDescriptionKey: "TTS 返回音频为空"]))
            }
            return .success(data)
        } catch {
            return .failure(error)
        }
    }
}
