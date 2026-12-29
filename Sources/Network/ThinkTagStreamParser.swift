import Foundation

/// Stateful parser for inline `<think>...</think>` blocks split across arbitrary SSE chunks.
final class ThinkTagStreamParser {
    private var contentBuf = ""
    private var thinkingBuf = ""
    private var tagBuffer = ""
    private var insideThinkTag = false

    func appendReasoning(_ text: String) {
        guard !text.isEmpty else { return }
        thinkingBuf.append(text)
    }

    func appendContent(_ deltaText: String) {
        guard !deltaText.isEmpty else { return }
        tagBuffer.append(deltaText)

        while !tagBuffer.isEmpty {
            if !insideThinkTag {
                if let range = tagBuffer.range(of: "<think>") {
                    let prefix = String(tagBuffer[..<range.lowerBound])
                    if !prefix.isEmpty { contentBuf.append(prefix) }
                    tagBuffer.removeSubrange(..<range.upperBound)
                    insideThinkTag = true
                } else {
                    let keep = Self.trailingPartialTagLen(tagBuffer, tag: "<think>")
                    let flushCount = tagBuffer.count - keep
                    if flushCount > 0 {
                        let cutIdx = tagBuffer.index(tagBuffer.startIndex, offsetBy: flushCount)
                        contentBuf.append(String(tagBuffer[..<cutIdx]))
                        tagBuffer.removeSubrange(..<cutIdx)
                    }
                    break
                }
            } else {
                if let range = tagBuffer.range(of: "</think>") {
                    let prefix = String(tagBuffer[..<range.lowerBound])
                    if !prefix.isEmpty { thinkingBuf.append(prefix) }
                    tagBuffer.removeSubrange(..<range.upperBound)
                    insideThinkTag = false
                } else {
                    let keep = Self.trailingPartialTagLen(tagBuffer, tag: "</think>")
                    let flushCount = tagBuffer.count - keep
                    if flushCount > 0 {
                        let cutIdx = tagBuffer.index(tagBuffer.startIndex, offsetBy: flushCount)
                        thinkingBuf.append(String(tagBuffer[..<cutIdx]))
                        tagBuffer.removeSubrange(..<cutIdx)
                    }
                    break
                }
            }
        }
    }

    func flush() {
        guard !tagBuffer.isEmpty else { return }
        if insideThinkTag {
            thinkingBuf.append(tagBuffer)
        } else {
            contentBuf.append(tagBuffer)
        }
        tagBuffer.removeAll()
    }

    var currentContent: String { contentBuf }
    var currentThinking: String { thinkingBuf }

    static func trailingPartialTagLen(_ buf: String, tag: String) -> Int {
        let maxCheck = min(buf.count, tag.count - 1)
        guard maxCheck > 0 else { return 0 }
        for len in stride(from: maxCheck, through: 1, by: -1) {
            if buf.hasSuffix(String(tag.prefix(len))) {
                return len
            }
        }
        return 0
    }
}
