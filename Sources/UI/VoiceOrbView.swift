import SwiftUI

struct VoiceOrbView: View {
    let state: VoiceCallState
    let level: Float

    var body: some View {
        TimelineView(.animation) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, size in
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let baseR = min(size.width, size.height) * 0.29
                let amp = CGFloat(min(1.0, max(0.0, level)))
                let breathe = CGFloat(sin(t * 2.2)) * 5.0
                let radius = baseR + breathe + amp * 26.0

                let colors = palette(for: state)

                // Outer halo rings
                for ring in 0..<3 {
                    let phase = (t * 0.8 + Double(ring) * 0.33).truncatingRemainder(dividingBy: 1.0)
                    let ringR = radius + CGFloat(phase) * (54.0 + amp * 30.0)
                    let alpha = (1.0 - phase) * (0.28 + Double(amp) * 0.32)
                    let rect = CGRect(x: center.x - ringR, y: center.y - ringR, width: ringR * 2, height: ringR * 2)
                    context.stroke(
                        Path(ellipseIn: rect),
                        with: .color(colors.primary.opacity(alpha)),
                        lineWidth: 2.0
                    )
                }

                // Soft glow backdrop
                let glowR = radius * 1.45
                let glowRect = CGRect(x: center.x - glowR, y: center.y - glowR, width: glowR * 2, height: glowR * 2)
                context.fill(
                    Path(ellipseIn: glowRect),
                    with: .radialGradient(
                        Gradient(colors: [colors.primary.opacity(0.45), colors.secondary.opacity(0.12), .clear]),
                        center: center,
                        startRadius: radius * 0.2,
                        endRadius: glowR
                    )
                )

                // Core sphere
                let coreRect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
                let highlightCenter = CGPoint(x: center.x - radius * 0.25, y: center.y - radius * 0.25)
                context.fill(
                    Path(ellipseIn: coreRect),
                    with: .radialGradient(
                        Gradient(colors: [Color.white.opacity(0.85), colors.primary, colors.secondary]),
                        center: highlightCenter,
                        startRadius: radius * 0.05,
                        endRadius: radius * 1.15
                    )
                )

                // Inner orbiting wave arc
                var arc = Path()
                let angle = t * (state == .thinking ? 3.5 : 1.8)
                arc.addArc(
                    center: center,
                    radius: radius * 0.78,
                    startAngle: .radians(angle),
                    endAngle: .radians(angle + .pi * 0.85),
                    clockwise: false
                )
                context.stroke(
                    arc,
                    with: .color(Color.white.opacity(0.45)),
                    style: StrokeStyle(lineWidth: 3.0, lineCap: .round)
                )
            }
        }
    }

    private func palette(for state: VoiceCallState) -> (primary: Color, secondary: Color) {
        switch state {
        case .idle:
            return (AppTheme.accentBlue, AppTheme.accentIndigo)
        case .listening:
            return (AppTheme.accentEmerald, AppTheme.accentBlue)
        case .recordingSpeech:
            return (Color(hex: 0x10B981), AppTheme.accentEmerald)
        case .transcribing:
            return (AppTheme.accentAmber, Color(hex: 0xF97316))
        case .thinking:
            return (AppTheme.accentViolet, AppTheme.accentIndigo)
        case .speaking:
            return (AppTheme.accentBlue, Color(hex: 0x2563EB))
        case .error:
            return (AppTheme.accentRose, Color(hex: 0xDC2626))
        }
    }
}
