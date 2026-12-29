import SwiftUI

enum JournalPaper {
    static let umber = Color(red: 0.26, green: 0.14, blue: 0.09)
    static let sienna = Color(red: 0.47, green: 0.26, blue: 0.14)
    static let parchment = Color(red: 1.0, green: 0.94, blue: 0.78)
    static let edge = Color(red: 0.89, green: 0.75, blue: 0.52)
    static let spruce = Color(red: 0.08, green: 0.29, blue: 0.26)

    static func note(for chick: String) -> String {
        switch chick {
        case "Poppy": "She still sleeps under a red apple."
        case "Twig": "He brought back a twig for the nest."
        case "Brook": "She follows the wheel with her eyes."
        case "Reed": "He takes the long way across the bridge."
        case "Honey": "She knows the first flower to open."
        case "Clover": "He turns when the wind does."
        case "Scout": "She watches both ridges at once."
        case "Chip": "He kept a shaving from the first plank."
        case "Skiff": "She rides the ripples back to shore."
        case "Glow": "His lantern is the last to go out."
        case "Tick": "She wakes a moment before the clock."
        case "Echo": "He answers every bell twice."
        default: "Home at last."
        }
    }
}

struct JournalBinding: View {
    @Environment(\.accessibilityReduceTransparency) private var opaque

    var body: some View {
        ZStack {
            Color.ink
            if !opaque {
                GeometryReader { geo in
                    Image("cltFarm")
                        .resizable()
                        .scaledToFill()
                        .opacity(0.13)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                }
                LinearGradient(
                    colors: [.ink.opacity(0.9), .midnight.opacity(0.25), .ink.opacity(0.78)],
                    startPoint: .top, endPoint: .bottom
                )
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

struct JournalLeaf: ViewModifier {
    @Environment(\.colorSchemeContrast) private var contrast
    var radius: CGFloat = 22

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .foregroundStyle(JournalPaper.umber)
            .background {
                shape.fill(LinearGradient(
                    colors: [JournalPaper.parchment, .cream, JournalPaper.parchment, JournalPaper.edge],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                ))
                .overlay {
                    shape.inset(by: 5)
                        .stroke(JournalPaper.sienna.opacity(contrast == .increased ? 0.7 : 0.28))
                }
                .overlay {
                    shape.stroke(Color.brass.opacity(0.9), lineWidth: 1.4)
                }
                .shadow(color: .black.opacity(0.34), radius: 8, y: 5)
            }
    }
}

struct JournalHeading: View {
    @Environment(TrailRouter.self) private var router
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.accessibilityReduceMotion) private var reduced
    var title: String
    var icon: String? = nil
    var help: () -> Void
    var close: (() -> Void)? = nil

    @State private var unfolded = false

    var body: some View {
        HStack(spacing: 4) {
            Button {
                if let close { close() } else { router.back() }
            } label: {
                Image(systemName: "chevron.backward")
                    .font(.title3.bold())
                    .frame(width: 46, height: 46)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(close == nil ? "Back" : "Close")

            HStack(spacing: 7) {
                if let icon, type < .xxLarge {
                    Image(icon)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 36, height: 32)
                        .pipTarget("title." + icon)
                        .rotation3DEffect(
                            .degrees(unfolded || reduced ? 0 : -62),
                            axis: (x: 0, y: 1, z: 0), anchor: .leading
                        )
                        .accessibilityHidden(true)
                }
                Text(title)
                    .font(.system(.title2, design: .serif, weight: .semibold))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
            }
            .frame(maxWidth: .infinity)
            .opacity(unfolded || reduced ? 1 : 0.35)
            Button(action: help) {
                Image(systemName: "questionmark.circle")
                    .font(.title2.weight(.medium))
                    .frame(width: 46, height: 46)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Ask Pip")
        }
        .foregroundStyle(Color.cream)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .onAppear {
            withAnimation(.easeOut(duration: reduced ? 0.15 : 0.39)) {
                unfolded = true
            }
        }
    }
}

struct JournalRuleLine: View {
    var body: some View {
        HStack(spacing: 7) {
            Rectangle().frame(height: 1)
            Image(systemName: "diamond.fill").font(.system(size: 7))
            Rectangle().frame(height: 1)
        }
        .foregroundStyle(JournalPaper.sienna.opacity(0.5))
        .accessibilityHidden(true)
    }
}

enum JournalFilter: String, Identifiable {
    case overview = "Map"
    case side = "Side Trails"
    case playing = "In Progress"
    case all = "All"
    case completed = "Completed"

    var id: String { rawValue }
}

struct JournalTabs: View {
    @Environment(TrailRouter.self) private var router
    let tabs: [JournalFilter]
    @Binding var selection: JournalFilter
    @Namespace private var plate
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        let layout = type.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 2))
            : AnyLayout(HStackLayout(spacing: 2))
        layout {
            ForEach(tabs) { tab in
                Button {
                    router.dismissTip()
                    TrailFeedback.play(.toggle)
                    withAnimation(reduced ? .easeOut(duration: 0.15) : .spring(duration: 0.23, bounce: 0.08)) {
                        selection = tab
                    }
                } label: {
                    Text(tab.rawValue)
                        .font(.subheadline.weight(.semibold))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.vertical, 5)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(tab == selection ? Color.ink : Color.cream)
                        .background {
                            if selection == tab {
                                RoundedRectangle(cornerRadius: 13)
                                    .fill(.linearGradient(
                                        colors: [.cream, .brass],
                                        startPoint: .top, endPoint: .bottom
                                    ))
                                    .matchedGeometryEffect(id: "tab", in: plate)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(TrailPressStyle(silent: true))
                .accessibilityAddTraits(tab == selection ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Color.ink, in: RoundedRectangle(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .stroke(Color.brass.opacity(0.45))
                .allowsHitTesting(false)
        }
    }
}

struct JournalMetric: View {
    let title: String
    let value: Int
    var total: Int? = nil
    var dark = false
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        VStack(spacing: 3) {
            Text(title)
                .font(.subheadline.weight(.medium))
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.center)
            Text(total.map { "\(value)/\($0)" } ?? "\(value)")
                .font(.system(.title2, design: .serif, weight: .bold))
                .monospacedDigit()
                .contentTransition(reduced ? .opacity : .numericText(value: Double(value)))
                .animation(.easeOut(duration: 0.15), value: value)
                .foregroundStyle(dark ? Color.brass : JournalPaper.spruce)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(title)
        .accessibilityValue(total.map { "\(value) of \($0)" } ?? "\(value)")
    }
}

struct JournalReplayButton: View {
    @Environment(TrailRouter.self) private var router
    let yard: Yard
    var day: String? = nil
    var compact = false

    var body: some View {
        Button {
            router.push(.replay(yard.id, day))
        } label: {
            HStack(spacing: 6) {
                Image("cltPlay")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 25, height: 25)
                Text(compact ? "Replay" : "Route Replay")
                    .font(compact ? .caption.bold() : .headline)
            }
            .multilineTextAlignment(.center)
            .foregroundStyle(Color.cream)
            .padding(.horizontal, compact ? 7 : 16)
            .frame(minWidth: 46, minHeight: 46)
            .background(Color.midnight, in: Capsule())
            .overlay { Capsule().stroke(Color.brass.opacity(0.8)) }
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Route Replay, \(yard.title)")
    }
}

extension View {
    @ViewBuilder
    func journalTipTarget(_ key: String, when active: Bool) -> some View {
        if active {
            pipTarget(key)
        } else {
            self
        }
    }
}

extension TrailStore {
    func journalLabel(_ yard: Yard) -> String {
        if yard.isSide { return "Side Trail" }
        let index = number(yard)
        if index > 0 { return String(format: "Yard %02d", index) }
        guard let chapter = chapters.first(where: { $0.id == yard.chapterID }) else { return "Yard" }
        return yard.node.hasPrefix("B") ? chapter.buildingB : chapter.buildingA
    }

    func journalRequirement(for chapter: Chapter) -> String? {
        guard let index = chapters.firstIndex(where: { $0.id == chapter.id }), index > 0 else { return nil }
        let previous = chapters[index - 1]
        if let finish = yard("\(previous.id)-F2"), win(finish) != nil { return nil }
        return "Finish \(previous.name) to open \(chapter.name)."
    }

    func journalRequirement(for level: Yard) -> String? {
        guard !isOpen(level),
              let chapter = chapters.first(where: { $0.id == level.chapterID }) else { return nil }
        if let message = journalRequirement(for: chapter) { return message }
        let branch = String(level.node.prefix(1))
        if ["A", "B"].contains(branch), !repairs(chapter.id).contains(branch) {
            let name = branch == "A" ? chapter.buildingA : chapter.buildingB
            return "Repair the \(name) first."
        }
        if level.node == "F1" { return "Finish both paths to open this yard." }
        let dependency: String
        switch level.node {
        case "XA": dependency = "A3"
        case "XB": dependency = "B3"
        case "XF": dependency = "F2"
        default:
            let position = Int(level.node.dropFirst()) ?? 1
            dependency = branch + String(position - 1)
        }
        if let previous = yard("\(chapter.id)-\(dependency)") {
            return "Finish \(previous.title) first."
        }
        return "Complete the previous yard first."
    }

    func journalAction(_ level: Yard) -> String {
        if let session = attempt(level) {
            return session.failure == nil ? "Continue" : "Try Again"
        }
        return win(level) == nil ? "Start" : "Play Again"
    }

    func journalStatus(_ level: Yard) -> String {
        if let session = attempt(level) {
            let state = session.failure == nil ? "In Progress" : "Try Again"
            return "\(state) • \(session.path.count)/\(level.total)"
        }
        if win(level) != nil { return "Complete" }
        if !isOpen(level) { return "Locked" }
        return nextYard?.id == level.id ? "Current" : "Open"
    }
}
