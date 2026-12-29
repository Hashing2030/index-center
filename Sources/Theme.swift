import SwiftUI
import AppKit

enum Palette: String, Hashable {
    case blue
    case indigo
    case purple
    case pink
    case orange
    case yellow
    case green
    case teal
    case mint
    case cyan
    case brown
    case red
    case slate

    var color: Color {
        switch self {
        case .blue: Color(red: 0.20, green: 0.46, blue: 0.96)
        case .indigo: Color(red: 0.37, green: 0.36, blue: 0.91)
        case .purple: Color(red: 0.66, green: 0.31, blue: 0.86)
        case .pink: Color(red: 0.91, green: 0.29, blue: 0.55)
        case .orange: Color(red: 0.96, green: 0.49, blue: 0.18)
        case .yellow: Color(red: 0.86, green: 0.61, blue: 0.10)
        case .green: Color(red: 0.16, green: 0.66, blue: 0.33)
        case .teal: Color(red: 0.07, green: 0.62, blue: 0.62)
        case .mint: Color(red: 0.10, green: 0.69, blue: 0.58)
        case .cyan: Color(red: 0.13, green: 0.59, blue: 0.79)
        case .brown: Color(red: 0.65, green: 0.44, blue: 0.27)
        case .red: Color(red: 0.88, green: 0.24, blue: 0.25)
        case .slate: Color(red: 0.46, green: 0.51, blue: 0.59)
        }
    }
}

extension NSColor {
    static func adaptive(light: NSColor, dark: NSColor) -> NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return isDark ? dark : light
        }
    }
}

extension Color {
    static let canvasTop = Color(nsColor: .adaptive(
        light: NSColor(srgbRed: 0.965, green: 0.957, blue: 0.937, alpha: 1),
        dark: NSColor(srgbRed: 0.075, green: 0.080, blue: 0.095, alpha: 1)
    ))
    static let canvasBottom = Color(nsColor: .adaptive(
        light: NSColor(srgbRed: 0.922, green: 0.932, blue: 0.961, alpha: 1),
        dark: NSColor(srgbRed: 0.055, green: 0.060, blue: 0.074, alpha: 1)
    ))
    static let cardFill = Color(nsColor: .adaptive(
        light: NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.86),
        dark: NSColor(srgbRed: 0.135, green: 0.145, blue: 0.175, alpha: 0.92)
    ))
    static let cardStroke = Color(nsColor: .adaptive(
        light: NSColor(srgbRed: 0.10, green: 0.12, blue: 0.18, alpha: 0.075),
        dark: NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.10)
    ))
    static let panelFill = Color(nsColor: .adaptive(
        light: NSColor(srgbRed: 0.99, green: 0.985, blue: 0.972, alpha: 0.96),
        dark: NSColor(srgbRed: 0.115, green: 0.125, blue: 0.15, alpha: 0.97)
    ))
    static let subtleFill = Color(nsColor: .adaptive(
        light: NSColor(srgbRed: 0.10, green: 0.12, blue: 0.18, alpha: 0.045),
        dark: NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.065)
    ))
    static let previewBackground = Color(nsColor: .adaptive(
        light: NSColor(srgbRed: 0.96, green: 0.96, blue: 0.955, alpha: 1),
        dark: NSColor(srgbRed: 0.085, green: 0.09, blue: 0.108, alpha: 1)
    ))
    static let textPrimary = Color(nsColor: .labelColor)
    static let textSecondary = Color(nsColor: .secondaryLabelColor)
    static let textTertiary = Color(nsColor: .tertiaryLabelColor)
    static let accentSoft = Color(red: 0.20, green: 0.46, blue: 0.96).opacity(0.12)
}

struct PressableButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .opacity(configuration.isPressed ? 0.88 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct PlainHoverButtonStyle: ButtonStyle {
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(hovering ? Color.subtleFill : Color.clear)
            )
            .opacity(configuration.isPressed ? 0.7 : 1)
            .onHover { hovering = $0 }
    }
}

private struct SurfaceModifier: ViewModifier {
    var radius: CGFloat = 20
    var fill: Color = .cardFill
    var stroke: Color = .cardStroke
    var shadow: Bool = true

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(fill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .stroke(stroke, lineWidth: 1)
            )
            .shadow(color: shadow ? Color.black.opacity(0.055) : .clear, radius: 14, x: 0, y: 6)
    }
}

extension View {
    func surface(
        radius: CGFloat = 20,
        fill: Color = .cardFill,
        stroke: Color = .cardStroke,
        shadow: Bool = true
    ) -> some View {
        modifier(SurfaceModifier(radius: radius, fill: fill, stroke: stroke, shadow: shadow))
    }
}

enum Fmt {
    static func bytes(_ value: Int64) -> String {
        if value < 0 { return "—" }
        if value < 1024 { return "\(value) B" }
        let units = ["KB", "MB", "GB", "TB"]
        var number = Double(value) / 1024.0
        var index = 0
        while number >= 1024 && index < units.count - 1 {
            number /= 1024
            index += 1
        }
        if number >= 100 { return String(format: "%.0f %@", number, units[index]) }
        if number >= 10 { return String(format: "%.1f %@", number, units[index]) }
        return String(format: "%.2f %@", number, units[index])
    }

    static func modified(_ date: Date) -> String {
        let calendar = Calendar.current
        let now = Date()
        let time = date.formatted(.dateTime.hour().minute().locale(Locale(identifier: "zh_CN")))
        if calendar.isDate(date, inSameDayAs: now) { return "今天 \(time)" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday) {
            return "昨天 \(time)"
        }
        if calendar.component(.year, from: date) == calendar.component(.year, from: now) {
            return "\(calendar.component(.month, from: date))月\(calendar.component(.day, from: date))日 \(time)"
        }
        return "\(calendar.component(.year, from: date))/\(calendar.component(.month, from: date))/\(calendar.component(.day, from: date))"
    }

    static func shortDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy/M/d HH:mm"
        return formatter.string(from: date)
    }

    static func todayLine(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 · EEEE"
        return formatter.string(from: date)
    }

    static func countLine(files: Int, bytes: Int64, condensed: Bool = false) -> String {
        if condensed { return "已收起 · 未展开统计" }
        return "\(files) 个文件 · \(Fmt.bytes(bytes))"
    }
}

extension Binding where Value == String {
    var trimmed: String { wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines) }
}
