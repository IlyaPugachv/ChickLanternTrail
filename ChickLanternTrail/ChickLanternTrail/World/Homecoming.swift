import SwiftUI

struct Homecoming: View {
    @Environment(TrailRouter.self) private var router
    @Environment(TrailStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var quiet
    @Environment(\.scenePhase) private var phase
    @State private var complete = false
    @State private var elapsed: TimeInterval = 0
    @State private var shouldShowMapHint = false

    private var active: Bool {
        router.top == .sunrise && phase == .active
    }

    private var replaying: Bool {
        router.pages.dropLast().last?.route == .flock
    }

    private var remaining: Int {
        max(0, 90 - store.completed)
    }

    var body: some View {
        ZStack {
            scene
            if complete {
                closing
                    .transition(quiet ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            } else {
                VStack {
                    HStack {
                        Spacer()
                        Button(action: finish) {
                            Text("Skip")
                                .font(.subheadline.bold())
                                .padding(.horizontal, 18)
                                .frame(minHeight: 44)
                        }
                        .nightPanel()
                    }
                    .padding()
                    Spacer()
                }
            }
        }
        .task(id: active) {
            guard active, !complete else { return }
            if quiet {
                try? await Task.sleep(for: .milliseconds(500))
                if !Task.isCancelled { finish() }
                return
            }
            var last = ProcessInfo.processInfo.systemUptime
            while elapsed < 3.8 {
                try? await Task.sleep(for: .milliseconds(32))
                guard !Task.isCancelled, !complete else { return }
                let now = ProcessInfo.processInfo.systemUptime
                elapsed += now - last
                last = now
            }
            finish()
        }
        .task(id: shouldShowMapHint) {
            guard shouldShowMapHint, remaining > 0, !replaying, store.guideTips,
                  !store.hasSeen("sunrise") else { return }
            try? await Task.sleep(for: .milliseconds(740))
            guard !Task.isCancelled, active else { return }
            router.explain("sunrise.map", text: "There are still feathers to find.")
            store.markSeen("sunrise")
        }
        .accessibilityAction(.escape) {
            if complete {
                close()
            } else {
                finish()
            }
        }
    }

    private var scene: some View {
        let amount = complete || quiet ? 1.0 : min(1.0, elapsed / 3.8)
        return ZStack {
            FarmPainting(
                active: active,
                dawn: CGFloat(min(1, amount * 1.35)),
                procession: CGFloat(max(0, (amount - 0.1) / 0.9))
            )
            if !quiet && !complete {
                GeometryReader { geo in
                    let space = PaintingSpace(size: geo.size)
                    HomecomingLights(space: space, time: elapsed)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
        .ignoresSafeArea()
    }

    private var closing: some View {
        VStack {
            Text("Everyone’s home")
                .font(.system(.largeTitle, design: .serif, weight: .bold))
                .foregroundStyle(Color.cream)
                .shadow(color: .ink, radius: 5, y: 1)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, 16)
                .padding(.horizontal)
            EngravedDivider().frame(width: 192)
            Spacer(minLength: 4)
            ViewThatFits(in: .vertical) {
                actions
                ScrollView { actions }
            }
            .padding(18)
            .frame(maxWidth: 420)
            .nightPanel(24)
            .padding()
        }
    }

    private var actions: some View {
        VStack(spacing: 10) {
            Text("12 chicks  ·  72 story yards")
                .font(.system(.headline, design: .serif))
            if remaining == 0 {
                Text("All 90 yards complete")
            } else if remaining == 1 {
                Text("1 side trail left")
            } else {
                Text("\(remaining) side trails left")
            }
            TrailButton("View Flock", icon: "cltFlock") {
                if replaying {
                    router.back()
                } else {
                    router.home(to: .flock)
                }
            }
            HStack(spacing: 24) {
                Button {
                    router.home(to: .map(nil))
                } label: {
                    Text("Map")
                        .frame(minWidth: 44, minHeight: 44)
                }
                .pipTarget("sunrise.map")
                Button {
                    router.home(to: .daily)
                } label: {
                    Text("Daily Trail")
                        .frame(minHeight: 44)
                }
            }
            .font(.headline)
            .foregroundStyle(Color.brass)
            Button(action: close) {
                Text(replaying ? "Back" : "Return Home")
                    .frame(minWidth: 44, minHeight: 44)
            }
        }
        .multilineTextAlignment(.center)
        .disabled(store.saving)
    }

    private func close() {
        if replaying {
            router.back()
        } else {
            router.home()
        }
    }

    private func finish() {
        guard !complete else { return }
        store.acknowledgeSunrise()
        withAnimation(.easeOut(duration: quiet ? 0.15 : 0.38)) {
            complete = true
        }
        shouldShowMapHint = true
    }
}

private struct HomecomingLights: View {
    let space: PaintingSpace
    let time: Double

    private let procession = [
        CGPoint(x: 438, y: 965),
        CGPoint(x: 686, y: 961),
        CGPoint(x: 755, y: 769),
        CGPoint(x: 544, y: 595),
        CGPoint(x: 751, y: 571),
        CGPoint(x: 650, y: 480),
        CGPoint(x: 216, y: 353),
        CGPoint(x: 794, y: 189),
        CGPoint(x: 862, y: 99)
    ]

    var body: some View {
        Canvas { context, _ in
            for (index, point) in procession.enumerated() {
                let progress = max(0, min(1, time - Double(index) * 0.24))
                let intensity = sin(progress * .pi)
                let lamp = space.point(point.x, point.y)
                let halo = CGRect(
                    x: lamp.x - 55, y: lamp.y - 55,
                    width: 110, height: 110
                )
                let beam = Gradient(colors: [
                    Color.cream.opacity(intensity),
                    Color.orange.opacity(0.55 * intensity),
                    Color.clear
                ])
                context.fill(
                    Path(ellipseIn: halo),
                    with: .radialGradient(beam, center: lamp, startRadius: 2, endRadius: 55)
                )
            }
        }
        .blendMode(.screen)
    }
}

struct FarmPanorama: View {
    @Environment(TrailRouter.self) private var router
    @Environment(\.accessibilityReduceMotion) private var quiet
    @State private var selected: FarmPart?
    @State private var shown = true

    var body: some View {
        ZStack {
            Color.ink.ignoresSafeArea()
            FarmPainting(
                active: router.top == .panorama,
                focus: selected?.position,
                magnification: selected == nil ? 1 : 1.65,
                fit: selected == nil,
                dawn: 0.3
            )
            .overlay {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            shown.toggle()
                        }
                        TrailFeedback.play(.tap)
                    }
                    .accessibilityHidden(true)
            }
            if shown {
                VStack {
                    HStack {
                        RimButton(symbol: "chevron.left", label: "Back") {
                            router.back()
                        }
                        Spacer()
                        Text(selected?.title ?? "The restored farm")
                            .font(.system(.headline, design: .serif))
                            .shadow(color: .ink, radius: 4)
                        Spacer()
                        RimButton(symbol: "arrow.down.right.and.arrow.up.left", label: "View all") {
                            choose(nil)
                        }
                    }
                    .padding()
                    Spacer()
                    ScrollView(.horizontal) {
                        HStack(spacing: 14) {
                            ForEach(FarmPart.allCases) { part in
                                Button {
                                    choose(part == selected ? nil : part)
                                } label: {
                                    Image(part.asset)
                                        .resizable()
                                        .scaledToFit()
                                        .padding(7)
                                        .frame(width: 60, height: 60)
                                        .background(
                                            part == selected ? Color.brass.opacity(0.32) : .ink.opacity(0.7),
                                            in: Circle()
                                        )
                                        .overlay {
                                            Circle().stroke(Color.brass.opacity(part == selected ? 1 : 0.5))
                                        }
                                }
                                .accessibilityLabel(part.title)
                                .accessibilityValue(selected == part ? "Selected" : "")
                            }
                        }
                        .padding(10)
                    }
                    .scrollIndicators(.hidden)
                    .background(Color.ink.opacity(0.77))
                }
                .transition(.opacity)
            }
        }
        .contentShape(Rectangle())
        .accessibilityAction(named: "Show farm controls") { shown = true }
    }

    private func choose(_ part: FarmPart?) {
        withAnimation(.easeInOut(duration: quiet ? 0.14 : 0.51)) {
            selected = part
        }
    }
}
