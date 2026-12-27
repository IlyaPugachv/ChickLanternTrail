import SwiftUI

struct YardBackdrop: View {
    let chapter: String
    @Environment(\.accessibilityReduceTransparency) private var opaque

    private var glow: Color {
        switch chapter {
        case "C2": .lagoon
        case "C3": .brass
        case "C4": Color(red: 0.37, green: 0.66, blue: 0.60)
        case "C5": Color(red: 0.54, green: 0.43, blue: 0.88)
        case "C6": Color(red: 1, green: 0.62, blue: 0.30)
        default: Color(red: 0.81, green: 0.33, blue: 0.22)
        }
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Color.ink
                if !opaque {
                    Image("hytFarm")
                        .resizable()
                        .scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
                        .opacity(0.39)
                    LinearGradient(
                        colors: [
                            Color.ink.opacity(0.94), Color.midnight.opacity(0.67),
                            Color.ink.opacity(0.32), Color.ink.opacity(0.90)
                        ],
                        startPoint: .top, endPoint: .bottom
                    )
                    RadialGradient(
                        colors: [glow.opacity(0.30), .clear],
                        center: .trailing, startRadius: 2, endRadius: proxy.size.width * 0.50
                    )
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Keep gestures on the square distinct from scrolling the edge of a
/// compact window. When height permits, the scroll view remains disabled.
struct YardComposition<Header: View, Ribbon: View, Surface: View, Footer: View>: View {
    let size: Int
    let expanded: Bool
    @ViewBuilder var header: (Bool) -> Header
    @ViewBuilder var ribbon: () -> Ribbon
    @ViewBuilder var board: () -> Surface
    @ViewBuilder var footer: () -> Footer
    @Environment(\.dynamicTypeSize) private var type
    @ScaledMetric(relativeTo: .body) private var line: CGFloat = 22

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let height = proxy.size.height
            let landscape = width >= 725 && width > height && height >= 320
            if landscape {
                horizontal(width: width, height: height)
            } else {
                vertical(width: width, height: height)
            }
        }
    }

    private func vertical(width: CGFloat, height: CGFloat) -> some View {
        let compact = height < 660 || type.isAccessibilitySize
        // The outermost 16 pt belong to the navigation edge gesture.
        let maxWidth = min(620, width - 32)
        let minimum = min(maxWidth, CGFloat(size) * 44)
        let smallBoardCap: CGFloat = size == 3 && width < 600 ? 330 : 620
        let reservedHeight = (compact ? 152 : 198) + line * (expanded ? 7 : 6)
        let boardSide = max(1, min(maxWidth, smallBoardCap, max(minimum, height - reservedHeight)))
        return ScrollView(.vertical) {
            VStack(spacing: compact ? 6 : 12) {
                header(compact)
                ribbon()
                Spacer(minLength: 0)
                board()
                    .frame(width: boardSide, height: boardSide)
                    .padding(.vertical, compact ? 5 : 10)
                Spacer(minLength: 0)
                footer()
            }
            .padding(.vertical, compact ? 5 : 10)
            .frame(width: max(1, maxWidth))
            .frame(minHeight: height)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.hidden)
    }

    private func horizontal(width: CGFloat, height: CGFloat) -> some View {
        let side = min(620, height - 48, width - 340)
        return HStack(spacing: 28) {
            board()
                .frame(width: side, height: side)
            ScrollView {
                VStack(spacing: 17) {
                    header(height < 470)
                    ribbon()
                    footer()
                }
                .padding(.vertical, 16)
                .frame(minHeight: height)
                .frame(maxWidth: 430)
            }
            .frame(maxWidth: 430)
            .scrollBounceBehavior(.basedOnSize)
        }
        .padding(.horizontal, 22)
        .frame(maxWidth: .infinity)
    }
}

struct YardHeading: View {
    let title: String
    let number: String
    let detail: String?
    let paused: Bool
    let onBack: () -> Void
    let onPause: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            BoardIconButton(symbol: "chevron.backward", label: "Back", action: onBack)
            VStack(spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.brass)
                Text(number)
                    .font(.system(.title2, design: .serif, weight: .bold))
                    .monospacedDigit()
                if let detail {
                    Text(detail)
                        .font(.callout)
                        .foregroundStyle(Color.cream.opacity(0.87))
                }
            }
            .frame(maxWidth: .infinity)
            .multilineTextAlignment(.center)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            if paused {
                Color.clear.frame(width: 44, height: 44)
            } else {
                BoardIconButton(symbol: "pause.fill", label: "Pause", action: onPause)
            }
        }
    }
}

struct BoardIconButton: View {
    let symbol: String
    let label: String
    var emphasized = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(emphasized ? Color.ink : Color.cream)
                .frame(width: 41, height: 41)
                .background(emphasized ? Color.brass : Color.midnight, in: Circle())
                .overlay {
                    Circle().strokeBorder(Color.brass.opacity(0.76), lineWidth: 1)
                }
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(label)
    }
}

struct YardRibbon: View {
    let yard: Yard
    let path: [Int]
    let rules: () -> Void
    @Environment(\.accessibilityReduceMotion) private var quiet

    var body: some View {
        VStack(spacing: 3) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Visited \(path.count)/\(yard.total)")
                        .font(.headline)
                        .monospacedDigit()
                        .contentTransition(quiet ? .opacity : .numericText(value: Double(path.count)))
                    capsule
                }
                Button(action: rules) {
                    Label("Rules", systemImage: "book.closed")
                        .font(.subheadline.bold())
                        .foregroundStyle(Color.cream)
                        .frame(minHeight: 44)
                        .padding(.horizontal, 8)
                        .contentShape(Rectangle())
                }
                .accessibilityHint("Show the rules for this yard")
            }
            if !yard.rules.isEmpty {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) { badges }
                        .fixedSize(horizontal: true, vertical: false)
                    VStack(alignment: .leading, spacing: 3) { badges }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .animation(.easeOut(duration: 0.16), value: path.count)
    }

    private var capsule: some View {
        GeometryReader { proxy in
            let fraction = CGFloat(path.count) / CGFloat(max(yard.total, 1))
            Capsule()
                .fill(Color.cream.opacity(0.18))
                .overlay(alignment: .leading) {
                    Capsule()
                        .fill(LinearGradient(
                            colors: [.brass, .cream], startPoint: .leading, endPoint: .trailing
                        ))
                        .frame(width: proxy.size.width * fraction)
                }
        }
        .frame(height: 4)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var badges: some View {
        ForEach(yard.rules.indices, id: \.self) { i in
            let rule = yard.rules[i]
            let signs = RuleMarks(rule: rule, path: path)
            HStack(spacing: 4) {
                if rule.kind == "order" {
                    Image("hytFeather").resizable().scaledToFit().frame(width: 16, height: 16)
                } else {
                    Image(systemName: signs.symbol)
                        .font(.caption.bold())
                        .foregroundStyle(Color.brass)
                }
                Text(rule.title)
                if let counter = signs.counterText {
                    Text(counter)
                        .fontWeight(.bold)
                        .foregroundStyle(Color.lagoon)
                }
            }
            .font(.subheadline)
            .monospacedDigit()
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isStaticText)
            .accessibilityLabel(TrailRules.tip(for: rule, path: path))
        }
    }
}

struct YardStatus: View {
    let message: String
    let warning: Bool
    let fixedTrail: Bool
    let advice: String?
    let showStep: () -> Void
    let close: () -> Void
    @Environment(\.accessibilityReduceMotion) private var quiet

    var body: some View {
        Group {
            if let advice {
                VStack(spacing: 4) {
                    HStack(alignment: .center, spacing: 8) {
                        Image("hytPip")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 52, height: 52)
                            .accessibilityHidden(true)
                        Text(advice)
                            .font(.callout.weight(.medium))
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityLabel("Pip. \(advice)")
                        BoardIconButton(symbol: "xmark", label: "Close hint", action: close)
                    }
                    Button(action: showStep) {
                        Label("Show a Step", systemImage: "arrow.up.forward.circle.fill")
                            .font(.headline)
                            .foregroundStyle(Color.brass)
                            .frame(minHeight: 44)
                    }
                }
                .padding(9)
                .background(Color.midnight, in: RoundedRectangle(cornerRadius: 18))
                .overlay {
                    RoundedRectangle(cornerRadius: 18)
                        .strokeBorder(Color.brass.opacity(0.74), lineWidth: 1)
                }
                .transition(quiet ? .opacity : .offset(y: 12).combined(with: .opacity))
            } else {
                VStack(spacing: 1) {
                    Text(message)
                        .font(.callout.weight(.medium))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(warning ? Color.coral : Color.cream)
                        .contentTransition(.opacity)
                        .fixedSize(horizontal: false, vertical: true)
                        .animation(.easeInOut(duration: 0.15), value: message)
                    if fixedTrail && message != "Undo stops at the feather." {
                        Text("Undo stops at the feather.")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Color.brass)
                    }
                }
                .frame(minHeight: fixedTrail ? 59 : 43)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

struct YardControls: View {
    let undos: Int
    let canUndo: Bool
    let canRestart: Bool
    let ended: Bool
    let undo: () -> Void
    let middle: () -> Void
    let restart: () -> Void
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        Group {
            if type.isAccessibilitySize {
                VStack(spacing: 4) { actions }
            } else {
                HStack(alignment: .top, spacing: 5) { actions }
            }
        }
        .padding(.vertical, 7)
        .background {
            RoundedRectangle(cornerRadius: 23)
                .fill(Color.ink.opacity(0.86))
                .overlay {
                    RoundedRectangle(cornerRadius: 23)
                        .strokeBorder(Color.brass.opacity(0.45), lineWidth: 1)
                }
        }
    }

    @ViewBuilder
    private var actions: some View {
        control("Undo", asset: "hytUndo", enabled: canUndo, action: undo)
            .buttonStyle(TrailPressStyle(silent: true))
            .pipTarget("yard.undo")
        control(ended ? "Result" : "Hint", asset: ended ? "hytFlock" : "hytFeather",
                enabled: true, action: middle)
            .pipTarget("yard.hint")
        control("Restart", asset: "hytRestart", enabled: canRestart, action: restart)
            .buttonStyle(TrailPressStyle(silent: true))
    }

    private func control(_ title: String, asset: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(asset)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 33, height: 33)
                    .accessibilityHidden(true)
                    .overlay(alignment: .topTrailing) {
                        if title == "Undo", undos > 0 {
                            Text("\(undos)")
                                .font(.caption2.weight(.bold))
                                .monospacedDigit()
                                .padding(.horizontal, 5)
                                .background(Color.midnight, in: Capsule())
                                .offset(x: 10, y: -3)
                                .accessibilityHidden(true)
                        }
                    }
                Text(title)
                    .font(.subheadline.weight(.semibold))
            }
            .frame(maxWidth: .infinity, minHeight: 58)
            .contentShape(Rectangle())
        }
        .accessibilityValue(title == "Undo" ? "\(undos) \(undos == 1 ? "undo" : "undos") used" : "")
        .disabled(!enabled)
    }
}
