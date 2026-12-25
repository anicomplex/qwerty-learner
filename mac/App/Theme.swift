import SwiftUI

struct Theme: Identifiable {
    let id, name: String
    let isDark: Bool
    let bg, bg2, surface, text, sub, accent, wrong: Color
    /// The window lets the colors behind it through, as Mica does on Windows 11, instead of having one of its own.
    var isGlass = false

    static let all: [Theme] = String(decoding: Resources.data("themes.tsv"), as: UTF8.self).pieces("\n").filter { !$0.isEmpty }.map { l in
        let f = l.pieces("\t")
        func c(_ i: Int) -> Color {
            let n = Int(f[i].prefix(6), radix: 16) ?? 0
            return Color(.sRGB, red: Double(n >> 16 & 255) / 255, green: Double(n >> 8 & 255) / 255, blue: Double(n & 255) / 255, opacity: 1)
        }
        return Theme(id: f[0], name: f[1], isDark: f[2] == "1", bg: c(3), bg2: c(4), surface: c(5), text: c(6), sub: c(7), accent: c(8), wrong: c(9))
    }

    /// "auto" and "mica" follow the system.
    static func find(_ id: String, isSystemDark: Bool) -> Theme {
        let wanted = id == "auto" || id == "mica" ? (isSystemDark ? "ink" : "paper") : id
        var theme = all.first { $0.id == wanted } ?? all[0]
        theme.isGlass = id == "mica"
        return theme
    }

    /// What pages and cards are painted with.
    var back: Color { isGlass ? .clear : bg }
    var card: Color { isGlass ? Color.white.opacity(isDark ? 0.06 : 0.65) : surface }
    var line: Color { text.opacity(0.12) }
    var hover: Color { text.opacity(0.06) }
    var soft: Color { accent.opacity(0.14) }
    var onAccent: Color { isDark ? bg : .white }
}

private struct ThemeKey: EnvironmentKey { static let defaultValue = Theme.all[0] }
extension EnvironmentValues { var theme: Theme { get { self[ThemeKey.self] } set { self[ThemeKey.self] = newValue } } }

enum Resources {
    static func data(_ name: String) -> Data {
        guard let url = Bundle.main.resourceURL?.appendingPathComponent(name), let d = try? Data(contentsOf: url) else { fatalError("\(name) is missing from the app") }
        return d
    }
}

/// The system blurs what is behind the window. With "Reduce transparency" it draws a plain color itself.
struct Glass: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .underWindowBackground; v.blendingMode = .behindWindow; v.state = .followsWindowActiveState
        return v
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

// MARK: Small parts

struct CardButton: ButtonStyle {
    @Environment(\.theme) private var theme
    var isOn = false
    var isSoft = false
    @State private var isHovered = false
    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return configuration.label
            .contentShape(shape)
            .background(shape.fill(isSoft ? theme.soft : theme.card))
            .background(shape.fill(isHovered ? theme.hover : Color.clear))
            .overlay(shape.strokeBorder(isOn ? theme.accent : isHovered ? theme.sub.opacity(0.5) : theme.line, lineWidth: 1))
            .opacity(configuration.isPressed ? 0.7 : 1)
            .onHover { isHovered = $0 }
    }
}

struct MainButton: ButtonStyle {
    @Environment(\.theme) private var theme
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 14, weight: .medium)).padding(.horizontal, 18).padding(.vertical, 8)
            .foregroundColor(theme.onAccent)
            .background(Capsule().fill(theme.accent))
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

struct Chip: View {
    @Environment(\.theme) private var theme
    let title: String
    let isOn: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title).font(.system(size: 12)).padding(.horizontal, 11).padding(.vertical, 5)
                .foregroundColor(isOn ? theme.accent : theme.text)
                .background(Capsule().fill(isOn ? theme.soft : Color.clear))
                .overlay(Capsule().strokeBorder(isOn ? theme.accent : theme.line, lineWidth: 1))
                .contentShape(Capsule())
        }.buttonStyle(.plain).accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Puts its views in lines, like words.
struct Flow: Layout {
    var spacing: CGFloat = 6

    private func places(_ width: CGFloat, _ subviews: Subviews) -> (points: [CGPoint], size: CGSize) {
        var points: [CGPoint] = [], x: CGFloat = 0, y: CGFloat = 0, height: CGFloat = 0, widest: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > width { x = 0; y += height + spacing; height = 0 }
            points.append(CGPoint(x: x, y: y))
            x += s.width + spacing; height = max(height, s.height); widest = max(widest, x - spacing)
        }
        return (points, CGSize(width: widest, height: y + height))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { places(proposal.width ?? .infinity, subviews).size }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let p = places(bounds.width, subviews).points
        for (i, v) in subviews.enumerated() { v.place(at: CGPoint(x: bounds.minX + p[i].x, y: bounds.minY + p[i].y), anchor: .topLeading, proposal: .unspecified) }
    }
}
