import SwiftUI
import UIKit

struct ContentView: View {
    @Environment(TrailStore.self) private var store
    @Environment(TrailLaunch.self) private var launch
    @Environment(\.scenePhase) private var scene
    @Environment(\.accessibilityReduceMotion) private var quiet

    @State private var router = TrailRouter()
    @State private var retrying = false
    @State private var confirmReset = false
    @State private var confirmDiscard = false

    private var orientations: UIInterfaceOrientationMask {
        guard launch.showingPage else { return .portrait }
        return launch.showingOffer ? .all : .allButUpsideDown
    }

    var body: some View {
        ZStack {
            Color.ink.ignoresSafeArea()
            content
                .allowsHitTesting(store.saveError == nil && !launch.showingPage)
                .accessibilityHidden(store.saveError != nil || launch.showingPage)
            if launch.showingPage {
                TrailReadingRoom()
                    .zIndex(3)
            }
            if let message = store.saveError {
                archiveInterruption(message)
                    .transition(.opacity)
                    .zIndex(5)
            }
        }
        .environment(router)
        .buttonStyle(TrailPressStyle())
        .foregroundStyle(Color.cream)
        .tint(Color.brass)
        .preferredColorScheme(.dark)
        .statusBarHidden()
        .onChange(of: orientations, initial: true) { _, value in
            TrailAppDelegate.setOrientations(value)
        }
        .animation(.easeInOut(duration: 0.21), value: store.saveError)
        .animation(.easeOut(duration: quiet ? 0.16 : 0.36), value: launch.stage == .opening)
        .animation(.easeOut(duration: quiet ? 0.16 : 0.31), value: store.onboardingComplete)
        .task { launch.begin(store: store) }
        .onChange(of: quiet, initial: true) {
            router.reduced = quiet
        }
        .onChange(of: scene, initial: true) {
            launch.setActive(scene == .active)
        }
        .onChange(of: scene == .active && !launch.showingPage, initial: true) {
            TrailFeedback.setForeground(scene == .active && !launch.showingPage)
        }
        .onChange(of: store.ready) {
            if store.ready { launch.repaired() }
        }
        .onChange(of: launch.stage) { previous, current in
            if previous == .startPage, current == .game,
               store.pendingSunrise && store.onboardingComplete {
                router.home(to: .sunrise)
            }
        }
        .onChange(of: store.sound, initial: true, updateFeedback)
        .onChange(of: store.haptics, initial: true, updateFeedback)
        .onChange(of: store.onboardingComplete) {
            if !store.onboardingComplete {
                router.reset()
            }
        }
        .onChange(of: store.guideTips) {
            if !store.guideTips { router.dismissTip() }
        }
        .onChange(of: store.saveError) {
            if store.saveError != nil {
                router.dismissTip()
                TrailFeedback.play(.fail)
            }
        }
        .alert("Reset all data?", isPresented: $confirmReset) {
            Button("Cancel", role: .cancel) { TrailFeedback.play(.tap) }
            Button("Reset", role: .destructive) { store.reset() }
        } message: {
            Text("This removes your repairs, chicks, routes, daily stamps and settings. This can’t be undone.")
        }
        .alert("Discard unsaved progress?", isPresented: $confirmDiscard) {
            Button("Cancel", role: .cancel) { TrailFeedback.play(.tap) }
            Button("Discard", role: .destructive) {
                store.discardChanges()
                router.reset()
            }
        } message: {
            Text("Changes since the last successful save will be lost.")
        }
    }

    @ViewBuilder private var content: some View {
        if launch.stage == .opening {
            LanternOpening {
                launch.openingFinished(ready: store.ready)
            }
            .transition(.opacity)
        } else if launch.stage == .startPage {
            Color.ink.ignoresSafeArea()
        } else if !store.ready || launch.stage == .repair {
            loadInterruption
                .transition(.opacity)
        } else if !store.onboardingComplete {
            FirstFlight(repeating: false)
                .transition(.opacity)
        } else {
            TrailStage()
                .transition(.opacity)
        }
    }

    private func updateFeedback() {
        TrailFeedback.configure(sound: store.sound, haptics: store.haptics)
    }

    private var loadInterruption: some View {
        ZStack {
            FarmBackdrop()
                .ignoresSafeArea()
            Color.ink.opacity(0.65).ignoresSafeArea()
            VStack(spacing: 17) {
                Image("cltPip")
                    .resizable()
                    .scaledToFit()
                    .frame(height: 76)
                    .accessibilityHidden(true)
                Text(store.loadError ?? "Opening the farm…")
                    .font(.system(.title3, design: .serif, weight: .semibold))
                    .multilineTextAlignment(.center)
                if retrying || store.saving || store.ready {
                    ProgressView().tint(Color.brass)
                } else {
                    TrailButton("Try Again") {
                        retrying = true
                        Task {
                            await store.load()
                            retrying = false
                        }
                    }
                    if store.canReset {
                        Button("Reset Saved Data") {
                            confirmReset = true
                            TrailFeedback.play(.caution)
                        }
                        .foregroundStyle(Color.coral)
                        .frame(minHeight: 44)
                    }
                }
            }
            .padding(22)
            .frame(maxWidth: 350)
            .nightPanel()
            .padding()
        }
    }

    private func archiveInterruption(_ message: String) -> some View {
        ZStack {
            Color.black.opacity(0.64).ignoresSafeArea()
            VStack(spacing: 16) {
                Image(systemName: "externaldrive.badge.exclamationmark")
                    .font(.largeTitle)
                    .foregroundStyle(Color.coral)
                Text(message)
                    .font(.headline)
                    .multilineTextAlignment(.center)
                TrailButton("Retry Save") { store.retrySave() }
                Button("Return to Last Save") {
                    confirmDiscard = true
                    TrailFeedback.play(.caution)
                }
                .font(.subheadline)
                .frame(minHeight: 44)
            }
            .disabled(store.saving)
            .padding(22)
            .frame(maxWidth: 340)
            .nightPanel()
            .padding()
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
        }
    }
}

private struct TrailReadingRoom: View {
    @Environment(TrailLaunch.self) private var launch

    var body: some View {
        let offer = launch.showingOffer
        ZStack {
            (offer ? Color.black : Color.ink).ignoresSafeArea()
            switch launch.document {
            case .offer(let url):
                TrailBrowser(url: url, active: launch.active)
            case .guide(let html):
                TrailGuideBrowser(html: html, active: launch.active, report: launch.receive)
                    .ignoresSafeArea(.container)
            case .waiting:
                EmptyView()
            }
            if offer {
                if !launch.online {
                    Button(action: launch.close) {
                        Text("Connection lost. Tap to return to the farm.")
                            .font(.subheadline.weight(.medium))
                            .multilineTextAlignment(.center)
                            .padding(12)
                            .nightPanel(14)
                    }
                    .buttonStyle(.plain)
                    .padding()
                    .frame(maxHeight: .infinity, alignment: .bottom)
                }
            } else if launch.guide == .loading {
                ProgressView("Opening the trail guide…").tint(Color.brass)
            } else if launch.guide == .unavailable {
                VStack(spacing: 14) {
                    Image("cltPip")
                        .resizable().scaledToFit().frame(height: 76)
                        .accessibilityHidden(true)
                    Text("Trail Guide unavailable")
                        .font(.system(.title2, design: .serif, weight: .semibold))
                    Text("You can open it later in Settings.")
                        .foregroundStyle(Color.cream.opacity(0.85))
                }
                .multilineTextAlignment(.center)
                .padding(24)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .topTrailing) {
            if case .guide = launch.document, launch.guide == .available {
                Button(action: launch.close) {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 26, height: 26)
                        .background(.black.opacity(0.52), in: Circle())
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .padding(.trailing, 4)
                .buttonStyle(.plain)
                .accessibilityLabel("Close trail guide")
            } else if !offer {
                Button(launch.guide == .loading ? "Cancel" : "Back", action: launch.close)
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 16)
                    .frame(minHeight: 44)
                    .buttonStyle(.plain)
            }
        }
        .accessibilityAction(.escape) { launch.close() }
    }
}

private struct TrailStage: View {
    @Environment(TrailRouter.self) private var router
    @Environment(TrailStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var quiet
    @State private var pull: CGFloat = 0
    @State private var journey: FarmJourney?

    var body: some View {
        GeometryReader { geo in
            ZStack {
                ForEach(Array(router.pages.enumerated()), id: \.element.id) { index, page in
                    layer(page, index: index)
                        .zIndex(Double(index))
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .overlayPreferenceValue(GuideTargets.self) { anchors in
                if let journey, !quiet,
                   let start = anchors[journey.origin],
                   let end = anchors[journey.destination] {
                    GeometryReader { proxy in
                        TravellingEmblem(
                            image: journey.image,
                            start: proxy[start],
                            end: proxy[end]
                        )
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .transition(.identity)
                }
            }
            .simultaneousGesture(edgeDrag(width: geo.size.width))
            .onChange(of: router.top) { previous, next in
                pull = 0
                journey = previous == .farm && !quiet ? departure(to: next) : nil
            }
            .task(id: journey?.image) {
                guard journey != nil else { return }
                try? await Task.sleep(for: .milliseconds(445))
                if !Task.isCancelled { journey = nil }
            }
        }
    }

    private func departure(to route: TrailRoute) -> FarmJourney? {
        switch route {
        case .map(nil):
            return FarmJourney(image: "cltMap", origin: "link.cltMap", destination: "title.cltMap")
        case .flock:
            return FarmJourney(image: "cltFlock", origin: "link.cltFlock", destination: "title.cltFlock")
        case .yard(let id, nil):
            guard let yard = store.yard(id) else { return nil }
            return FarmJourney(image: "cltTile", origin: "farm.path", destination: "cell.\(yard.start)")
        default:
            return nil
        }
    }

    private func layer(_ page: TrailPage, index: Int) -> some View {
        let active = page.id == router.pages.last?.id
        let behind = index == router.pages.count - 2
        return screen(page)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { Color.ink.ignoresSafeArea() }
            .guideSurface(router, enabled: active)
            .allowsHitTesting(active && !router.departing)
            .opacity(active || (behind && pull > 0 && !hasOverlay) ? 1 : 0)
            .offset(x: active && !quiet && !hasOverlay ? pull : 0)
            .transition(quiet ? .opacity : page.route.entrance)
            .accessibilityElement(children: .contain)
            .accessibilityHidden(!active)
            .accessibilityAction(.escape) { dismissTop() }
    }

    private var hasOverlay: Bool {
        router.tip != nil || router.pages.last?.yardSheet != nil || router.pages.last?.flockPortrait != nil
    }

    private func dismissTop() {
        if router.tip != nil {
            router.closeGuide()
            return
        }
        guard !store.settlingResult, !store.saving, router.top != .sunrise else { return }
        if let page = router.pages.last, let sheet = page.yardSheet {
            withAnimation(.easeInOut(duration: quiet ? 0.14 : 0.24)) {
                page.yardSheet = sheet == .pausedRules ? .pause : nil
            }
        } else if let page = router.pages.last, page.flockPortrait != nil {
            withAnimation(quiet ? .easeOut(duration: 0.15) : .spring(duration: 0.36, bounce: 0.06)) {
                page.flockPortrait = nil
            }
        } else {
            router.back()
        }
    }

    private func edgeDrag(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 14, coordinateSpace: .local)
            .onChanged { drag in
                guard router.pages.count > 1, drag.startLocation.x < 16,
                      !store.settlingResult, !store.saving, router.top != .sunrise,
                      abs(drag.translation.height) < drag.translation.width / 2 else { return }
                pull = max(0, drag.translation.width)
            }
            .onEnded { drag in
                guard pull > 0 else { return }
                let shouldLeave = drag.predictedEndTranslation.width > width * 0.36
                withAnimation(.easeOut(duration: 0.17)) { pull = 0 }
                if shouldLeave && !store.settlingResult && !store.saving && router.top != .sunrise {
                    TrailFeedback.play(.tap)
                    dismissTop()
                }
            }
    }

    @ViewBuilder private func screen(_ page: TrailPage) -> some View {
        switch page.route {
        case .farm:
            FarmHome()
        case .map(let chapterID):
            TrailMapScreen(chapterID: chapterID)
        case .daily:
            DailyScreen()
        case .flock:
            @Bindable var page = page
            FlockScreen(portrait: $page.flockPortrait)
        case .progress:
            ProgressScreen()
        case .settings:
            TrailSettings()
        case .lesson:
            FirstFlight(repeating: true)
        case .repair:
            RestorationScreen()
        case .panorama:
            FarmPanorama()
        case .sunrise:
            Homecoming()
        case .yard(let id, let day):
            if let yard = store.yard(id) {
                @Bindable var page = page
                YardScreen(yard: yard, day: day, sheet: $page.yardSheet)
            } else {
                unavailable
            }
        case .replay(let id, let day):
            if let yard = store.yard(id) {
                ReplayScreen(yard: yard, day: day)
            } else {
                unavailable
            }
        }
    }

    private var unavailable: some View {
        VStack(spacing: 18) {
            Text("The yard map is unavailable.")
            TrailButton("Return Home") { router.home() }
        }
        .frame(maxWidth: 320)
        .padding()
    }
}
