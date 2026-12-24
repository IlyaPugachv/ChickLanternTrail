import SwiftUI

/// Replay consumes the player's latest saved route. It deliberately never
/// asks for a solution from the catalogue or writes an in-progress attempt.
struct ReplayScreen: View {
    let yard: Yard
    let day: String?
    @Environment(TrailRouter.self) private var router
    @Environment(TrailStore.self) private var store
    @Environment(\.scenePhase) private var scene
    @Environment(\.accessibilityReduceMotion) private var quiet
    @State private var count = 1
    @State private var playing = false
    @State private var scrubbing = false
    @State private var session = 0

    private var route: [Int] {
        if let day { return store.dailyWin(day)?.path ?? [] }
        return store.win(yard)?.path ?? []
    }

    private var prefix: [Int] { Array(route.prefix(count)) }
    private var boundary: Int {
        guard let day else { return 1 }
        return max(1, store.dailyPrefix(day).count)
    }
    private var finalPosition: Bool { count >= route.count }
    private var explanation: String {
        if day != nil { return "The feather marks the end of Pip’s opening trail." }
        if yard.rules.isEmpty { return "Drag to review each step." }
        return "Scrub to see where the rules change the trail."
    }

    var body: some View {
        ZStack {
            YardBackdrop(chapter: yard.chapterID)
            if route.count > 1 {
                YardComposition(size: yard.size, expanded: true) { _ in
                    heading
                } ribbon: {
                    positionLabel
                } board: {
                    YardBoard(yard: yard, path: prefix, available: [], fixedCount: boundary,
                              scrubbing: scrubbing)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Your saved route")
                        .accessibilityValue(stepCaption)
                        .accessibilityAddTraits(.isImage)
                } footer: {
                    playbackStrip
                }
            } else {
                unavailable
            }
        }
        .foregroundStyle(Color.cream)
        .onChange(of: scene) { _, state in
            if state != .active { stop() }
        }
        .onDisappear {
            stop()
            router.dismissTip()
        }
        .task(id: session) {
            guard playing else { return }
            while playing && !Task.isCancelled {
                do {
                    try await Task.sleep(for: .milliseconds(420))
                } catch { return }
                guard scene == .active, router.top == .replay(yard.id, day), !Task.isCancelled,
                      playing, !scrubbing else { return }
                if !finalPosition { count += 1 }
                if finalPosition { playing = false }
            }
        }
        .task {
            guard route.count > 1, store.guideTips, !store.hasSeen("board.replay") else { return }
            do {
                try await Task.sleep(for: .milliseconds(550))
            } catch { return }
            guard !playing, !scrubbing, count == 1, router.tip == nil,
                  router.top == .replay(yard.id, day) else { return }
            store.markSeen("board.replay")
            router.explain("replay.scrub", text: explanation)
        }
    }

    private var heading: some View {
        HStack(spacing: 10) {
            BoardIconButton(symbol: "chevron.backward", label: "Back") {
                stop()
                router.back()
            }
            VStack(spacing: 3) {
                Text("Route Replay")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.brass)
                Text(yard.title)
                    .font(.system(.title2, design: .serif, weight: .semibold))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
            }
            .frame(maxWidth: .infinity)
            BoardIconButton(symbol: "questionmark", label: "Ask Pip") {
                stop()
                router.explain("replay.scrub", text: explanation)
            }
        }
    }

    private var positionLabel: some View {
        VStack(spacing: 6) {
            Text("Your latest completed route")
                .font(.callout)
            if let day {
                Label("Daily Trail · \(day)", systemImage: "calendar")
                    .font(.subheadline)
                    .foregroundStyle(Color.lagoon)
            }
            Text("Visited \(count)/\(route.count)")
                .font(.headline)
                .monospacedDigit()
                .contentTransition(quiet ? .opacity : .numericText(value: Double(count)))
                .animation(.easeOut(duration: 0.14), value: count)
                .foregroundStyle(Color.brass)
        }
        .multilineTextAlignment(.center)
        .accessibilityElement(children: .combine)
    }

    private var playbackStrip: some View {
        VStack(spacing: 6) {
            Text(stepCaption)
                .font(.callout)
                .multilineTextAlignment(.center)
                .frame(minHeight: 40)
                .contentTransition(.opacity)
                .animation(.easeOut(duration: 0.14), value: stepCaption)
            VStack(spacing: 3) {
                Slider(
                    value: Binding(
                        get: { Double(count) },
                        set: { value in
                            stop()
                            router.dismissTip()
                            count = min(max(1, Int(value.rounded())), route.count)
                        }
                    ),
                    in: 1...Double(max(route.count, 2)), step: 1,
                    onEditingChanged: { editing in
                        scrubbing = editing
                        if editing {
                            stop()
                            router.dismissTip()
                        } else {
                            TrailFeedback.play(.toggle)
                        }
                    }
                )
                .tint(Color.brass)
                .frame(minHeight: 44)
                .pipTarget("replay.scrub")
                .accessibilityLabel("Route position")
                .accessibilityValue("\(count) of \(route.count)")
                transport
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 10)
            .nightPanel()
        }
    }

    private var transport: some View {
        HStack {
            BoardIconButton(symbol: "backward.end.fill", label: "Back to Start") {
                select(1)
            }
            .disabled(count == 1)
            Spacer(minLength: 3)
            BoardIconButton(symbol: "backward.frame.fill", label: "Previous") {
                select(count - 1)
            }
            .disabled(count == 1)
            Spacer(minLength: 3)
            BoardIconButton(
                symbol: playing ? "pause.fill" : finalPosition ? "arrow.counterclockwise" : "play.fill",
                label: playing ? "Pause" : finalPosition ? "Replay" : "Play",
                emphasized: true,
                action: toggle
            )
            .contentTransition(.symbolEffect(.replace))
            Spacer(minLength: 3)
            BoardIconButton(symbol: "forward.frame.fill", label: "Next") { select(count + 1) }
                .disabled(finalPosition)
        }
        .frame(maxWidth: 360)
    }

    private var stepCaption: String {
        if finalPosition { return "Trail complete" }
        if day != nil, count <= boundary { return "Pip’s opening trail" }
        guard let cell = prefix.last else { return "" }
        if count == 1 { return "Start at the nest." }
        if yard.chick?.cell == cell { return "\(yard.chick?.name ?? "Chick") joined the trail." }
        if let rule = yard.rules.first(where: { $0.cells.contains(cell) }) {
            return TrailRules.tip(for: rule, path: prefix)
        }
        return "Row \(cell / 10), column \(cell % 10)"
    }

    private var unavailable: some View {
        VStack(spacing: 18) {
            Image("hytFeather")
                .resizable()
                .scaledToFit()
                .frame(width: 60, height: 60)
                .accessibilityHidden(true)
            Text("Complete this yard to save a route.")
                .font(.system(.title2, design: .serif, weight: .semibold))
                .multilineTextAlignment(.center)
            TrailButton("Back") { router.back() }
        }
        .padding(22)
        .nightPanel()
        .frame(maxWidth: 420)
        .padding()
    }

    private func select(_ index: Int) {
        stop()
        router.dismissTip()
        count = min(route.count, max(1, index))
    }

    private func stop() {
        playing = false
        session += 1
    }

    private func toggle() {
        router.dismissTip()
        if playing {
            stop()
        } else {
            if finalPosition { count = 1 }
            playing = true
            session += 1
        }
    }
}
