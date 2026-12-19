import SwiftUI

public enum AirEQTheme {
    public static let background = Color(red: 0.031, green: 0.039, blue: 0.063)       // #080A10 OLED Obsidian
    public static let surface = Color(red: 0.071, green: 0.086, blue: 0.129)          // #121621 Studio Panel
    public static let surfaceElevated = Color(red: 0.106, green: 0.129, blue: 0.192)  // #1B2131 Card
    public static let stroke = Color.white.opacity(0.09)
    public static let gridLine = Color.white.opacity(0.07)

    public static let accentCyan = Color(red: 0.0, green: 0.898, blue: 1.0)           // #00E5FF
    public static let accentIndigo = Color(red: 0.435, green: 0.408, blue: 1.0)       // #6F68FF
    public static let accentGreen = Color(red: 0.145, green: 0.831, blue: 0.486)      // #25D47C
    public static let accentAmber = Color(red: 1.0, green: 0.722, blue: 0.180)        // #FFB82E
    public static let accentRed = Color(red: 1.0, green: 0.294, blue: 0.424)          // #FF4B6C

    public static let textPrimary = Color.white
    public static let textSecondary = Color.white.opacity(0.62)
    public static let textMuted = Color.white.opacity(0.38)

    /// Distinct studio-grade node colors across the 10 EQ bands (warm sub -> cool air).
    public static func bandColor(_ index: Int) -> Color {
        let palette: [Color] = [
            Color(red: 1.00, green: 0.36, blue: 0.42), // 31 Hz
            Color(red: 1.00, green: 0.52, blue: 0.28), // 62 Hz
            Color(red: 1.00, green: 0.72, blue: 0.22), // 125 Hz
            Color(red: 0.85, green: 0.88, blue: 0.25), // 250 Hz
            Color(red: 0.30, green: 0.88, blue: 0.48), // 500 Hz
            Color(red: 0.12, green: 0.88, blue: 0.78), // 1 kHz
            Color(red: 0.05, green: 0.82, blue: 1.00), // 2 kHz
            Color(red: 0.30, green: 0.62, blue: 1.00), // 4 kHz
            Color(red: 0.56, green: 0.48, blue: 1.00), // 8 kHz
            Color(red: 0.82, green: 0.44, blue: 1.00)  // 16 kHz
        ]
        return palette[index % palette.count]
    }
}

public struct StudioCardModifier: ViewModifier {
    public var cornerRadius: CGFloat = 16
    public var padding: CGFloat = 12

    public func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(AirEQTheme.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .stroke(AirEQTheme.stroke, lineWidth: 1)
                    )
            )
    }
}

public extension View {
    func studioCard(cornerRadius: CGFloat = 16, padding: CGFloat = 12) -> some View {
        modifier(StudioCardModifier(cornerRadius: cornerRadius, padding: padding))
    }
}
