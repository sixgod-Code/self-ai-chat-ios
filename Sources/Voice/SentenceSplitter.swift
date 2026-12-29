import Foundation

/// Incremental streaming sentence splitter & speech sanitizer for low-latency Chinese/English TTS.
final class SentenceSplitter {
    private var consumedCount = 0
    private var insideCodeFence = false
    private var emittedCodeNotice = false

    func reset() {
        consumedCount = 0
        insideCodeFence = false
        emittedCodeNotice = false
    }

    func feed(_ fullContent: String) -> [String] {
        let chars = Array(fullContent)
        guard chars.count > consumedCount else { return [] }
        var results: [String] = []
        var cursor = consumedCount

        while cursor < chars.count {
            let remaining = String(chars[cursor...])
            let fenceRange = remaining.range(of: "```")
            let fenceOffset = fenceRange.map { remaining.distance(from: remaining.startIndex, to: $0.lowerBound) }

            if insideCodeFence {
                if let fOff = fenceOffset {
                    insideCodeFence = false
                    cursor += fOff + 3
                    while cursor < chars.count && chars[cursor] != "\n" { cursor += 1 }
                    if cursor < chars.count { cursor += 1 }
                    consumedCount = cursor
                    continue
                } else {
                    consumedCount = chars.count
                    break
                }
            } else if let fOff = fenceOffset, fOff == 0 {
                insideCodeFence = true
                if !emittedCodeNotice {
                    emittedCodeNotice = true
                    results.append("代码片段已保存到聊天记录中。")
                }
                cursor += 3
                while cursor < chars.count && chars[cursor] != "\n" { cursor += 1 }
                if cursor < chars.count { cursor += 1 }
                consumedCount = cursor
                continue
            }

            let endBound = fenceOffset.map { cursor + $0 } ?? chars.count
            let sliceChars = Array(chars[cursor..<endBound])
            let splitPos = findSplitIndex(sliceChars)

            if splitPos < 0 {
                if let fOff = fenceOffset, fOff > 0 {
                    let cleaned = Self.cleanForSpeech(String(sliceChars))
                    if !cleaned.isEmpty { results.append(cleaned) }
                    cursor = endBound
                    consumedCount = cursor
                    continue
                }
                break
            }

            let rawSentence = String(sliceChars[0...splitPos])
            cursor += splitPos + 1
            consumedCount = cursor
            let cleaned = Self.cleanForSpeech(rawSentence)
            if !cleaned.isEmpty {
                results.append(cleaned)
            }
        }
        return results
    }

    func flush(_ fullContent: String) -> [String] {
        let chars = Array(fullContent)
        guard !insideCodeFence, chars.count > consumedCount else { return [] }
        let rest = String(chars[consumedCount...])
        consumedCount = chars.count
        let cleaned = Self.cleanForSpeech(rest)
        return cleaned.isEmpty ? [] : [cleaned]
    }

    private func findSplitIndex(_ s: [Character]) -> Int {
        for i in s.indices {
            let ch = s[i]
            if ch == "。" || ch == "！" || ch == "？" || ch == "\n" {
                if i >= 2 || ch == "\n" { return i }
            }
            if (ch == "!" || ch == "?" || ch == ".") && i >= 6 {
                let prevDigit = i > 0 && s[i - 1].isNumber
                let nextDigit = i + 1 < s.count && s[i + 1].isNumber
                if !(ch == "." && (prevDigit || nextDigit)) {
                    return i
                }
            }
            if i >= 34 && (ch == "，" || ch == "；" || ch == "," || ch == ";" || ch == "：") {
                return i
            }
        }
        if s.count >= 90 { return 89 }
        return -1
    }

    static func cleanForSpeech(_ raw: String) -> String {
        var t = raw
        t = t.replacingOccurrences(of: "```[\\s\\S]*?```", with: " ", options: .regularExpression)
        t = t.replacingOccurrences(of: "\\[([^\\]]+)\\]\\(([^)]+)\\)", with: "$1", options: .regularExpression)
        t = t.replacingOccurrences(of: "https?://\\S+", with: "链接", options: .regularExpression)
        t = t.replacingOccurrences(of: "`([^`]+)`", with: "$1", options: .regularExpression)
        t = t.replacingOccurrences(of: "(?m)^\\s*([-•]|\\d+\\.)\\s+", with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: "[*_#~>|]+", with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let hasMeaningful = t.range(of: "[\\p{L}\\p{N}\\u4E00-\\u9FFF]", options: .regularExpression) != nil
        return hasMeaningful ? t : ""
    }
}
