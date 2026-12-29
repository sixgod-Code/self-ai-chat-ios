import SwiftUI

enum AppTheme {
    static let bgCanvas = Color(hex: 0x0B0F17)
    static let bgSurface = Color(hex: 0x121826)
    static let bgElevated = Color(hex: 0x1A2234)
    static let bgBubbleUser = Color(hex: 0x2563EB)
    static let bgBubbleAssistant = Color(hex: 0x141C2B)
    static let bgThinking = Color(hex: 0x0F1623)
    static let bgInput = Color(hex: 0x161F30)
    static let borderSubtle = Color(hex: 0x263248)
    static let borderAccent = Color(hex: 0x3B82F6)

    static let textPrimary = Color(hex: 0xF1F5F9)
    static let textSecondary = Color(hex: 0x94A3B8)
    static let textMuted = Color(hex: 0x64748B)
    static let textThinking = Color(hex: 0x93A3B8)

    static let accentBlue = Color(hex: 0x38BDF8)
    static let accentIndigo = Color(hex: 0x6366F1)
    static let accentEmerald = Color(hex: 0x34D399)
    static let accentAmber = Color(hex: 0xFBBF24)
    static let accentViolet = Color(hex: 0xC084FC)
    static let accentRose = Color(hex: 0xFB7185)

    static let codeBg = Color(hex: 0x0A0E16)
    static let codeText = Color(hex: 0xE2E8F0)
}

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0,
            opacity: alpha
        )
    }
}
