import SwiftUI

extension Color {
    static let ink = Color(red: 0.027, green: 0.067, blue: 0.129)
    static let midnight = Color(red: 0.063, green: 0.118, blue: 0.224)
    nonisolated static let brass = Color(red: 0.96, green: 0.75, blue: 0.37)
    static let cream = Color(red: 1, green: 0.95, blue: 0.83)
    static let lagoon = Color(red: 0.40, green: 0.88, blue: 0.89)
    static let coral = Color(red: 1, green: 0.53, blue: 0.42)
}

extension Font {
    static func engraved(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .serif)
    }
}

struct TrailPressStyle: PrimitiveButtonStyle {
    var silent = false

    func makeBody(configuration: Configuration) -> some View {
        Button(role: configuration.role) {
            if !silent { TrailFeedback.play(.tap) }
            configuration.trigger()
        } label: {
            configuration.label
        }
        .buttonStyle(TrailPressAppearance())
    }
}

private struct TrailPressAppearance: ButtonStyle {

    @Environment(\.accessibilityReduceMotion) private var quiet
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed && enabled
        configuration.label
            .contentShape(Rectangle())
            .scaleEffect(pressed && !quiet ? 0.964 : 1)
            .brightness(pressed ? 0.14 : 0)
            .opacity(enabled ? 1 : 0.48)
            .animation(
                quiet ? .easeOut(duration: 0.14)
                    : (pressed ? .easeOut(duration: 0.07) : .spring(duration: 0.21, bounce: 0.18)),
                value: pressed
            )
            .animation(.easeInOut(duration: 0.16), value: enabled)
    }
}

struct TrailButton: View {
    private let title: String
    private let icon: String?
    private let action: () -> Void
    private let silent: Bool

    init(_ title: String, icon: String? = nil, silent: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.action = action
        self.silent = silent
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Text(title)
                    .font(.system(.title3, design: .serif, weight: .semibold))
                    .foregroundStyle(Color.cream)
                    .lineLimit(2)
                    .minimumScaleFactor(0.82)
                    .multilineTextAlignment(.center)
                    .shadow(color: .black, radius: 2, y: 1)
                if let icon {
                    Image(icon)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 32, height: 32)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 11)
            .frame(minHeight: 55)
            .frame(maxWidth: .infinity)
            .background { EnamelPlate() }
        }
        .buttonStyle(TrailPressStyle(silent: silent))
    }
}

struct EnamelPlate: View {
    var body: some View {
        Image("hytPlaque")
            .resizable()
            .scaleEffect(x: 1.10, y: 1.48)
            .shadow(color: .black.opacity(0.55), radius: 6, y: 3)
            .accessibilityHidden(true)
            .allowsHitTesting(false)
    }
}

struct RimButton: View {
    let symbol: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.cream)
                .frame(width: 44, height: 44)
                .background(Color.ink.opacity(0.86), in: Circle())
                .overlay {
                    Circle().strokeBorder(
                        LinearGradient(
                            colors: [.cream, .brass, .brass.opacity(0.45)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 1
                    )
                }
        }
        .accessibilityLabel(label)
    }
}

struct MidnightPanel: ViewModifier {
    var radius: CGFloat
    @Environment(\.accessibilityReduceTransparency) private var opaque

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background {
                shape.fill(
                    LinearGradient(
                        colors: [
                            Color.midnight.opacity(opaque ? 1 : 0.97),
                            Color.ink.opacity(opaque ? 1 : 0.98)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay {
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [Color.cream.opacity(0.75), .brass.opacity(0.3), .brass.opacity(0.58)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
                }
                .shadow(color: .black.opacity(0.42), radius: 14, y: 6)
            }
    }
}

extension View {
    func nightPanel(_ radius: CGFloat = 22) -> some View {
        modifier(MidnightPanel(radius: radius))
    }
}

struct ChapterAccent {
    static func tint(_ id: String) -> Color {
        switch id {
        case "C1": Color(red: 0.88, green: 0.22, blue: 0.15)
        case "C2": .lagoon
        case "C3": .brass
        case "C4": Color(red: 0.18, green: 0.63, blue: 0.42)
        case "C5": Color(red: 0.73, green: 0.60, blue: 1)
        default: Color(red: 0.96, green: 0.52, blue: 0.27)
        }
    }

    static func introduction(_ id: String) -> String {
        switch id {
        case "C1": "Two little tracks lead into the orchard."
        case "C2": "The creek is quiet. Can you hear them?"
        case "C3": "Watch when the flowers open."
        case "C4": "Listen for the second call."
        case "C5": "Light a way through the mist."
        default: "Two more voices before sunrise."
        }
    }
}
