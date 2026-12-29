import SwiftUI
import UIKit

/// The first lesson remembers its page. Each practice trail starts from that
/// page's original prefix, including when revisiting the lesson from Settings.
struct FirstFlight: View {
    let repeating: Bool

    @Environment(TrailStore.self) private var store
    @Environment(TrailRouter.self) private var router
    @Environment(\.accessibilityReduceMotion) private var quiet
    @State private var page: FlightPage
    @State private var forward = true
    @State private var skipping = false
    @State private var closing = false

    init(repeating: Bool) {
        self.repeating = repeating
        let step = repeating ? FlightPage.step.rawValue
            : UserDefaults.standard.integer(forKey: TrailStore.firstFlightStepKey)
        _page = State(initialValue: FlightPage(rawValue: step) ?? .step)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
                .frame(maxWidth: 620)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
            ZStack {
                if let yard = store.yard("C1-I1") {
                    FlightPractice(yard: yard, page: page, repeating: repeating) { source in
                        guard source == page, !skipping else { return }
                        if page == .rescue {
                            exitLesson()
                        } else {
                            turnPage(by: 1)
                        }
                    }
                    .id(page)
                    .transition(pageTransition)
                } else {
                    Text("The yard map is unavailable.")
                        .foregroundStyle(Color.cream)
                        .padding()
                        .nightPanel()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background { FlightNight(page: page).accessibilityHidden(true) }
        .foregroundStyle(Color.cream)
        .disabled(closing)
        .alert("Leave the lesson?", isPresented: $skipping) {
            Button("Cancel", role: .cancel) { TrailFeedback.play(.tap) }
            Button("Skip") {
                TrailFeedback.play(.tap)
                exitLesson()
            }
        } message: {
            Text("You can return in Settings.")
        }
        .accessibilityAction(.escape) {
            if page != .step {
                turnPage(by: -1)
            } else {
                closeOrSkip()
            }
        }
        .onChange(of: store.saveError) { _, error in
            if error != nil { closing = false }
        }
    }

    private var header: some View {
        VStack(spacing: 2) {
            HStack(spacing: 8) {
                if page != .step {
                    Button(action: { turnPage(by: -1) }) {
                        Image(systemName: "chevron.left")
                            .font(.headline.weight(.bold))
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Back")
                    .transition(.opacity)
                }
                Spacer(minLength: 0)
                if repeating || page != .rescue {
                    Button(action: closeOrSkip) {
                        Text(repeating ? "Close" : "Skip")
                            .font(.body.weight(.medium))
                            .frame(minWidth: 48, minHeight: 44)
                    }
                    .buttonStyle(TrailPressStyle(silent: !repeating))
                    .transition(.opacity)
                }
            }
            .frame(minHeight: 44)
            .overlay {
                Text("\(page.rawValue) of \(FlightPage.allCases.count)")
                    .font(.subheadline.monospacedDigit().weight(.medium))
                    .foregroundStyle(Color.brass)
                    .contentTransition(quiet ? .opacity : .numericText(value: Double(page.rawValue)))
                    .accessibilityLabel("Lesson \(page.rawValue) of 5")
            }
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)

            HStack(spacing: 6) {
                ForEach(FlightPage.allCases, id: \.self) { segment in
                    Capsule()
                        .fill(Color.cream.opacity(0.19))
                        .overlay {
                            Capsule()
                                .fill(segment == page ? Color.cream : Color.brass)
                                .scaleEffect(
                                    x: quiet || segment.rawValue <= page.rawValue ? 1 : 0,
                                    y: 1, anchor: .leading
                                )
                                .opacity(segment.rawValue <= page.rawValue ? 1 : 0)
                                .shadow(color: .brass.opacity(segment == page ? 0.9 : 0), radius: 5)
                        }
                        .frame(height: 3)
                }
            }
            .accessibilityHidden(true)
        }
    }

    private var pageTransition: AnyTransition {
        guard !quiet else { return .opacity }
        let offset: CGFloat = forward ? 20 : -20
        return .asymmetric(
            insertion: .offset(x: offset).combined(with: .opacity),
            removal: .offset(x: -offset).combined(with: .opacity)
        )
    }

    private func turnPage(by offset: Int) {
        guard !closing, let next = FlightPage(rawValue: page.rawValue + offset) else { return }
        if !repeating {
            UserDefaults.standard.set(next.rawValue, forKey: TrailStore.firstFlightStepKey)
        }
        forward = offset > 0
        withAnimation(.easeInOut(duration: quiet ? 0.15 : 0.32)) {
            page = next
        }
    }

    private func closeOrSkip() {
        guard !closing else { return }
        if repeating {
            exitLesson()
        } else if page != .rescue {
            TrailFeedback.play(.caution)
            skipping = true
        }
    }

    private func exitLesson() {
        guard !closing, store.saveError == nil else { return }
        closing = true
        if repeating {
            router.back()
        } else {
            store.completeLesson()
        }
    }
}

private enum FlightPage: Int, CaseIterable {
    case step = 1
    case trace
    case undo
    case gate
    case rescue

    var title: String {
        switch self {
        case .step: "One Step"
        case .trace: "Leave a Trail"
        case .undo: "Take It Back"
        case .gate: "Gate Last"
        case .rescue: "Bring Them Home"
        }
    }

    var prefix: String {
        switch self {
        case .step: ""
        case .trace: "R"
        case .undo: "RRDD"
        case .gate: "RRDLLDR"
        case .rescue: "RRDLLD"
        }
    }

    func target(on path: [Int]) -> Int? {
        switch self {
        case .step: path.last == 11 ? 12 : nil
        case .trace: path.last == 12 ? 13 : path.last == 13 ? 23 : nil
        case .undo: nil
        case .gate: path.last == 32 ? 33 : nil
        case .rescue: path.last == 31 ? 32 : path.last == 32 ? 33 : nil
        }
    }

    func instruction(on path: [Int]) -> String {
        switch self {
        case .step: "Tap the tile beside me."
        case .trace: path.last == 13 ? "Turn down one tile." : "Slide across two tiles."
        case .undo: "Undo brings you back."
        case .gate: "Now open the gate."
        case .rescue: path.last == 32 ? "One more step to the gate." : "Pick up the chick and lead it home."
        }
    }

    var advice: String {
        switch self {
        case .step: "Move up, down, left or right."
        case .trace: "Start at the hen or tap one tile at a time."
        case .undo: "Gate reached too early. Undo the last step."
        case .gate: "Visit every open tile exactly once."
        case .rescue: "Practice only. Your flock stays the same."
        }
    }

    var confirmation: String {
        switch self {
        case .step: "Each step leaves a trail."
        case .trace: "Each tile can be visited only once."
        case .undo: "Back on track. Undo is unlimited."
        case .gate: "All nine tiles, with the gate last."
        case .rescue: "Together at the gate. Ready for the farm!"
        }
    }

    func correction(for cell: Int, path: [Int], yard: Yard) -> String {
        if self == .undo { return "Use Undo below to leave the gate." }
        if path.last == cell { return "Tap the glowing tile beside the hen." }
        if path.contains(cell) { return "Already visited. Follow the glow." }
        if let reason = TrailRules.rejection(yard: yard, path: path, to: cell) {
            return reason
        }
        switch self {
        case .trace:
            return path.last == 12 ? "Go right first, then down." : "Turn down at the corner."
        case .rescue:
            return "Follow the chick’s trail to the right."
        default:
            return "Try the glowing tile on the right."
        }
    }
}

private struct FlightPractice: View {
    let yard: Yard
    let page: FlightPage
    let repeating: Bool
    let onNext: (FlightPage) -> Void

    @Environment(\.accessibilityReduceMotion) private var quiet
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scene

    @State private var path: [Int]
    @State private var dragged = false
    @State private var warningCell: Int?
    @State private var warningText: String?
    @State private var warningID = 0
    @State private var departing = false
    @AccessibilityFocusState private var focus: ReadingFocus?

    private enum ReadingFocus: Hashable {
        case title, undo, next
    }

    init(
        yard: Yard,
        page: FlightPage,
        repeating: Bool,
        onNext: @escaping (FlightPage) -> Void
    ) {
        self.yard = yard
        self.page = page
        self.repeating = repeating
        self.onNext = onNext
        let prefix = TrailDirection.cells(start: yard.start, route: page.prefix) ?? [yard.start]
        _path = State(initialValue: prefix)
    }

    private var target: Int? { page.target(on: path) }
    private var available: Set<Int> {
        guard let target else { return [] }
        return [target]
    }
    private var waitingForUndo: Bool { page == .undo && path.last == yard.gate }
    private var solved: Bool { !waitingForUndo && target == nil }
    private var title: String {
        if page == .rescue { return repeating ? "Done" : "Finish" }
        return "Next"
    }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let wide = size.width >= 680 && size.width > size.height && !typeSize.isAccessibilitySize
            let compact = size.height < 630
            let spacing: CGFloat = compact ? 12 : 20
            ScrollView(.vertical) {
                Group {
                    if wide {
                        HStack(spacing: 34) {
                            practiceBoard(side: min(size.width * 0.48, max(240, size.height - 44), 520))
                            VStack(spacing: 24) {
                                lessonTitle
                                guidance(compact: compact)
                                primaryAction
                            }
                            .frame(maxWidth: 380)
                        }
                        .padding(.horizontal, 30)
                    } else {
                        VStack(spacing: spacing) {
                            lessonTitle
                            practiceBoard(side: boardWidth(in: size))
                            guidance(compact: compact)
                            primaryAction
                        }
                        .frame(maxWidth: 500)
                        .padding(.horizontal, 18)
                    }
                }
                .padding(.vertical, spacing)
                .frame(maxWidth: .infinity, minHeight: size.height, alignment: .center)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .task {
            do {
                try await Task.sleep(for: .milliseconds(130))
                guard !Task.isCancelled else { return }
                focus = waitingForUndo ? .undo : .title
            } catch {}
        }
        .task(id: warningID) {
            guard warningText != nil else { return }
            do {
                try await Task.sleep(for: .milliseconds(1400))
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.17)) {
                    warningCell = nil
                    warningText = nil
                }
            } catch {}
        }
        .task(id: solved) {
            guard solved else { return }
            do {
                try await Task.sleep(for: .milliseconds(quiet ? 155 : 260))
                guard !Task.isCancelled else { return }
                focus = .next
            } catch {}
        }
    }

    private func boardWidth(in size: CGSize) -> CGFloat {
        let inset: CGFloat = size.width < 375 ? 50 : 64
        let reserved: CGFloat = size.height < 630 ? 278 : 334
        let preferred = min(size.width - inset, size.height - reserved, 438)
        return min(max(202, preferred), max(1, size.width - 44))
    }

    private var lessonTitle: some View {
        VStack(spacing: 5) {
            Text(page.title)
                .font(.system(.largeTitle, design: .serif, weight: .semibold))
                .foregroundStyle(Color.cream)
                .multilineTextAlignment(.center)
                .shadow(color: .ink, radius: 4, y: 2)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 7) {
                if page == .rescue {
                    Text("Practice")
                        .foregroundStyle(Color.lagoon)
                    Image(systemName: "diamond.fill")
                        .font(.system(size: 5))
                        .accessibilityHidden(true)
                }
                Text("Visited \(path.count)/\(yard.total)")
                    .monospacedDigit()
                    .contentTransition(quiet ? .opacity : .numericText(value: Double(path.count)))
                    .animation(.easeInOut(duration: 0.16), value: path.count)
                    .accessibilityLabel("Visited \(path.count) of \(yard.total)")
                if page == .trace {
                    Image(systemName: "nosign")
                        .foregroundStyle(Color.coral)
                        .accessibilityLabel("No return to a visited tile")
                }
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color.brass)
        }
        .accessibilityElement(children: .combine)
        .accessibilityFocused($focus, equals: .title)
    }

    private func practiceBoard(side: CGFloat) -> some View {
        let accept: ((Int, Bool) -> Bool)? = solved ? nil : { cell, dragging in
            handleStep(cell, dragging: dragging)
        }
        let attemptedGate: Int? = waitingForUndo ? yard.gate : nil
        let board = YardBoard(
            yard: yard,
            path: path,
            available: available,
            chick: page == .rescue ? 32 : nil,
            highlighted: available,
            warning: warningCell ?? attemptedGate,
            warningID: warningID,
            dragging: dragged,
            onStep: accept
        )
        return board
        .frame(width: side, height: side)
        .overlay {
            if let target {
                FlightSpotlight(target: target, side: side)
                    .id(target)
                    .transition(.opacity)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 5)
        .accessibilitySortPriority(1)
    }

    private func guidance(compact: Bool) -> some View {
        FlightGuide(
            instruction: page.instruction(on: path),
            detail: page.advice,
            error: warningText,
            confirmation: page.confirmation,
            solved: solved,
            compact: compact
        )
        .accessibilitySortPriority(2)
    }

    @ViewBuilder private var primaryAction: some View {
        if waitingForUndo {
            TrailButton("Undo", icon: "cltUndo", silent: true, action: undo)
                .overlay {
                    RoundedRectangle(cornerRadius: 16)
                        .strokeBorder(Color.brass, lineWidth: 2)
                        .modifier(FlightPulse())
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                .accessibilityHint("Gate reached too early. Return to the fourth tile.")
                .accessibilityFocused($focus, equals: .undo)
                .transition(.opacity)
        } else {
            TrailButton(title, icon: "cltPlay") {
                guard solved, !departing else { return }
                departing = true
                onNext(page)
            }
            .disabled(!solved || departing)
            .accessibilityHint(solved ? page.confirmation : page.instruction(on: path))
            .accessibilityFocused($focus, equals: .next)
            .transition(.opacity)
        }
    }

    private func handleStep(_ cell: Int, dragging: Bool) -> Bool {
        guard !solved, !departing, scene == .active else { return false }
        guard cell == target,
              TrailRules.rejection(yard: yard, path: path, to: cell) == nil else {
            let error = page.correction(for: cell, path: path, yard: yard)
            warningID += 1
            warningCell = cell
            warningText = error
            TrailFeedback.play(.blocked)
            UIAccessibility.post(notification: .announcement, argument: error)
            return false
        }
        dragged = dragging
        updatePath(path + [cell])
        if cell == yard.gate {
            TrailFeedback.play(.finish)
        } else if page == .rescue && cell == 32 {
            TrailFeedback.play(.chick)
        } else {
            TrailFeedback.play(.step)
        }
        return !solved
    }

    private func undo() {
        guard waitingForUndo, !departing else { return }
        dragged = false
        updatePath(Array(path.dropLast()))
        TrailFeedback.play(.undo)
    }

    private func updatePath(_ updated: [Int]) {
        withAnimation(.easeOut(duration: quiet ? 0.15 : 0.21)) {
            warningCell = nil
            warningText = nil
            path = updated
        }
    }
}

private struct FlightGuide: View {
    let instruction: String
    let detail: String
    let error: String?
    let confirmation: String
    let solved: Bool
    let compact: Bool

    @Environment(\.accessibilityReduceMotion) private var quiet
    @State private var arrived = false

    private var birdSize: CGFloat { compact ? 40 : 58 }

    var body: some View {
        HStack(spacing: compact ? 9 : 13) {
            ZStack {
                Image("cltPip")
                    .resizable()
                    .scaledToFit()
                    .shadow(color: .ink.opacity(0.9), radius: 3, y: 3)
                    .rotationEffect(.degrees(quiet ? 0 : (solved ? -10 : (arrived ? 0 : 7))))
                    .offset(
                        x: quiet ? 0 : (solved ? 15 : (arrived ? 0 : -14)),
                        y: quiet ? 0 : (solved ? -17 : (arrived ? 0 : -12))
                    )
                    .opacity(arrived && !solved ? 1 : 0)
                    .animation(.easeOut(duration: quiet ? 0.15 : 0.22), value: solved)
                if solved {
                    Image(systemName: "checkmark.seal")
                        .font(.system(size: birdSize * 0.66, weight: .medium))
                        .foregroundStyle(Color.lagoon)
                        .transition(quiet ? .opacity : .scale(scale: 0.84).combined(with: .opacity))
                }
            }
            .frame(width: birdSize, height: birdSize)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text(solved ? "Well done" : instruction)
                    .font(.system(.headline, design: .serif))
                    .foregroundStyle(solved ? Color.lagoon : Color.cream)
                    .contentTransition(.opacity)
                Text(solved ? confirmation : (error ?? detail))
                    .font(.subheadline)
                    .foregroundStyle(error == nil ? Color.cream : Color.coral)
                    .contentTransition(.opacity)
                    .animation(.easeInOut(duration: 0.15), value: error)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, compact ? 12 : 16)
        .padding(.vertical, compact ? 9 : 12)
        .frame(minHeight: compact ? 96 : 108)
        .nightPanel(18)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(solved ? "Well done. \(confirmation)" : "Pip. \(instruction) \(error ?? detail)")
        .onAppear {
            withAnimation(quiet ? .easeOut(duration: 0.15) : .spring(duration: 0.32, bounce: 0.19)) {
                arrived = true
            }
        }
    }
}

/// A punched-out mask follows actual board geometry. The bird and all
/// ornament are outside the hit-testing surface, including during a drag.
private struct FlightSpotlight: View {
    let target: Int
    let side: CGFloat

    @Environment(\.accessibilityReduceTransparency) private var opaque

    var body: some View {
        let grid = BoardGrid(count: 3, side: side)
        let bounds = CGRect(x: 0, y: 0, width: side, height: side)
        let rect = grid.rect(target, scale: 0.97)
        let corner = grid.pitch * 0.12
        ZStack {
            if !opaque {
                Path { path in
                    path.addRoundedRect(
                        in: bounds,
                        cornerSize: CGSize(width: corner, height: corner)
                    )
                    path.addRoundedRect(
                        in: rect,
                        cornerSize: CGSize(width: corner, height: corner)
                    )
                }
                .fill(Color.ink.opacity(0.33), style: FillStyle(eoFill: true))
            }
            RoundedRectangle(cornerRadius: corner)
                .strokeBorder(Color.brass, lineWidth: opaque ? 4 : 2.5)
                .frame(width: rect.width, height: rect.height)
                .modifier(FlightPulse())
                .position(grid.center(target))
        }
        .frame(width: side, height: side)
    }
}

private struct FlightPulse: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var quiet
    @State private var started = false

    func body(content: Content) -> some View {
        let quiet = self.quiet
        let light = Color.brass
        return content
            .keyframeAnimator(initialValue: 0.0, trigger: started) { view, glow in
                view
                    .shadow(color: light.opacity(quiet ? 0.5 : 0.38 + glow * 0.54), radius: 5)
                    .brightness(quiet ? 0 : glow * 0.2)
            } keyframes: { _ in
                CubicKeyframe(1.0, duration: 0.4)
                CubicKeyframe(0.0, duration: 0.4)
                CubicKeyframe(1.0, duration: 0.4)
                CubicKeyframe(0.0, duration: 0.4)
            }
            .onAppear { started = !quiet }
    }
}

private struct FlightNight: View {
    let page: FlightPage
    @Environment(\.accessibilityReduceMotion) private var quiet
    @Environment(\.accessibilityReduceTransparency) private var opaque

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            ZStack {
                Color.ink
                if !opaque {
                    Image("cltFarm")
                        .resizable()
                        .scaledToFill()
                        .frame(width: size.width + 32, height: size.height)
                        .offset(x: quiet ? 0 : CGFloat(3 - page.rawValue) * 6)
                        .opacity(0.58)
                        .frame(width: size.width, height: size.height)
                        .clipped()
                    LinearGradient(
                        colors: [
                            Color.ink.opacity(0.93), Color.midnight.opacity(0.72),
                            Color.ink.opacity(0.36), Color.ink.opacity(0.96)
                        ],
                        startPoint: .top, endPoint: .bottom
                    )
                    RadialGradient(
                        colors: [.brass.opacity(0.24), .clear],
                        center: .center, startRadius: 0, endRadius: min(size.width * 0.7, 420)
                    )
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
