import SwiftUI
import UIKit

struct MarkdownMessageView: View {
    let text: String

    private enum Block: Identifiable {
        case prose(Int, String)
        case code(Int, String, String)

        var id: Int {
            switch self {
            case .prose(let i, _): return i
            case .code(let i, _, _): return i
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(parseBlocks(text)) { block in
                switch block {
                case .prose(_, let content):
                    if let attr = try? AttributedString(
                        markdown: content,
                        options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
                    ) {
                        Text(attr)
                            .font(.system(size: 15.5))
                            .foregroundStyle(AppTheme.textPrimary)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text(content)
                            .font(.system(size: 15.5))
                            .foregroundStyle(AppTheme.textPrimary)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                case .code(_, let lang, let code):
                    CodeBlockCard(language: lang, code: code)
                }
            }
        }
    }

    private func parseBlocks(_ input: String) -> [Block] {
        var result: [Block] = []
        var idx = 0
        let lines = input.components(separatedBy: "\n")
        var inCode = false
        var codeLang = ""
        var buffer: [String] = []

        func flushProse() {
            let joined = buffer.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !joined.isEmpty {
                result.append(.prose(idx, joined))
                idx += 1
            }
            buffer.removeAll()
        }

        func flushCode() {
            let joined = buffer.joined(separator: "\n")
            result.append(.code(idx, codeLang, joined))
            idx += 1
            buffer.removeAll()
            codeLang = ""
        }

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                if !inCode {
                    flushProse()
                    inCode = true
                    codeLang = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                } else {
                    flushCode()
                    inCode = false
                }
            } else {
                buffer.append(line)
            }
        }

        if inCode {
            flushCode()
        } else {
            flushProse()
        }

        return result
    }
}

private struct CodeBlockCard: View {
    let language: String
    let code: String
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(language.isEmpty ? "code" : language)
                    .font(.caption.monospaced())
                    .foregroundStyle(AppTheme.accentBlue)
                Spacer()
                Button {
                    UIPasteboard.general.string = code
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        Text(copied ? "已复制" : "复制")
                    }
                    .font(.caption)
                    .foregroundStyle(copied ? AppTheme.accentEmerald : AppTheme.textSecondary)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(AppTheme.bgElevated)

            ScrollView(.horizontal, showsIndicators: false) {
                Text(code)
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundStyle(AppTheme.codeText)
                    .textSelection(.enabled)
                    .padding(12)
            }
            .background(AppTheme.codeBg)
        }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(AppTheme.borderSubtle, lineWidth: 1)
        )
    }
}
