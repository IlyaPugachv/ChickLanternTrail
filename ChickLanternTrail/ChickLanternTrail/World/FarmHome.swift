import SwiftUI

struct FarmHome: View {
    @Environment(TrailRouter.self) private var router
    @Environment(TrailStore.self) private var store
    @Environment(TrailLaunch.self) private var launch
    @Environment(\.accessibilityReduceMotion) private var quiet
    @Environment(\.dynamicTypeSize) private var type
    @State private var entered = false
    @State private var readingNotes = false
    @State private var settingTurn = false
    @State private var reveal: String?
    @State private var recentlyRescued: String?
    @State private var newChick = false
    @State private var sceneFocus: CGFloat = 561
    @State private var settledFocus: CGFloat = 561
    @State private var isPanning = false
    @State private var returnToken = 0
    @State private var touches: [FarmPart: Int] = [:]

    private var active: Bool { router.top == .farm }
    private var chapter: Chapter? { store.currentChapter }

    private var rescued: [String] {
        let homes = store.yards.compactMap { yard -> (String, Date)? in
            guard let chick = yard.chick, let win = store.win(yard) else { return nil }
            return (chick.name, win.firstAt)
        }
        return homes.sorted { $0.1 < $1.1 }.map { $0.0 }
    }

    private var chapterWins: Int {
        guard let chapter else { return 0 }
        return store.yards.filter { $0.chapterID == chapter.id && store.win($0) != nil }.count
    }

    private var title: String {
        if store.pendingSunrise { return "Sunrise" }
        if store.needsRepair { return "Repair" }
        if let yard = store.nextYard {
            return String(format: "Yard %02d", store.number(yard))
        }
        return store.completed == 90 ? "Daily Trail" : "Side Trails"
    }

    private var buttonLabel: String {
        guard let yard = store.nextYard else { return title }
        if let record = store.attempt(yard) {
            let action = record.failure != nil ? "Review" : "Continue"
            return "\(action) \(title), \(record.path.count) of \(yard.total) tiles."
        }
        return "Play \(title), \(yard.title)"
    }

    var body: some View {
        GeometryReader { geo in
            let worldSize = CGSize(
                width: geo.size.width,
                height: geo.size.height + geo.safeAreaInsets.top + geo.safeAreaInsets.bottom
            )
            let camera = PaintingSpace(
                size: worldSize,
                center: CGPoint(x: sceneFocus, y: 701)
            )
            let gate = camera.point(562, 1065)
            let coop = camera.point(634, 661)
            let gateCenter = CGPoint(x: gate.x, y: gate.y - geo.safeAreaInsets.top)
            let coopCenter = CGPoint(x: coop.x, y: coop.y - geo.safeAreaInsets.top)
            let plaqueY = min(geo.size.height - 132, gateCenter.y - 94 * camera.scale - 41)
            ZStack(alignment: .top) {
                farm(camera, top: geo.safeAreaInsets.top)
                    .accessibilityHidden(true)
                vignette
                overviewControls(width: geo.size.width)
                coopLink(coopCenter, scale: camera.scale)
                gateLink(at: gateCenter, scale: camera.scale, size: geo.size, plaqueY: plaqueY)
                if let first = launch.cards.first, !router.returnToGuide, reveal == nil, !newChick {
                    let top = readingNotes && plaqueY < 320 ? 9 : min(116, 72 + geo.size.width * 0.08)
                    pipNotes(first: first)
                        .frame(maxWidth: 420, maxHeight: max(106, min(360, plaqueY - top - 42)), alignment: .top)
                        .padding(.horizontal, 16)
                        .padding(.top, top)
                        .opacity(entered && !router.departing ? 1 : 0)
                }
                if newChick && !quiet {
                    TravellingEmblem(
                        image: "cltFeather",
                        start: CGRect(x: gateCenter.x - 26, y: gateCenter.y - 26, width: 52, height: 52),
                        end: CGRect(x: coopCenter.x - 9, y: coopCenter.y - 9, width: 18, height: 18),
                        duration: 0.48
                    )
                }
                if let reveal {
                    announcement(reveal)
                        .padding(.top, geo.size.height * 0.21)
                        .transition(quiet ? .opacity : .move(edge: .top).combined(with: .opacity))
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .onChange(of: geo.size) {
                recenter()
            }
        }
        .onChange(of: rescued) { previous, current in
            if current.count > previous.count {
                recentlyRescued = current.last
            }
        }
        .task(id: active) {
            guard active else { return }
            await welcome()
        }
        .task(id: returnToken) {
            guard returnToken > 0 else { return }
            try? await Task.sleep(for: .seconds(2.4))
            if !Task.isCancelled, !isPanning, active {
                recenter()
            }
        }
    }

    private func farm(_ camera: PaintingSpace, top: CGFloat) -> some View {
        FarmPainting(
            active: active,
            focus: CGPoint(x: sceneFocus, y: 701),
            openGate: router.departing,
            dawn: store.storyCount == 72 ? 0.22 : 0,
            newChick: newChick,
            touches: touches
        )
        .scaleEffect(router.departing && !quiet ? 1.095 : 1, anchor: UnitPoint(x: 0.5, y: 0.75))
        .ignoresSafeArea()
        .overlay {
            Rectangle()
                .fill(Color.clear)
                .contentShape(Rectangle())
                .gesture(pan(camera))
                .simultaneousGesture(
                    SpatialTapGesture().onEnded { tap in
                        let point = CGPoint(x: tap.location.x, y: tap.location.y + top)
                        wakeBuilding(at: point, camera: camera)
                    }
                )
                .accessibilityHidden(true)
        }
    }

    private func wakeBuilding(at point: CGPoint, camera: PaintingSpace) {
        guard active, !router.departing, !isPanning else { return }
        var nearest: FarmPart?
        var distance = CGFloat.infinity
        for part in FarmPart.allCases where store.repairs(part.chapter).contains(part.branch) {
            let center = camera.point(part.position.x, part.position.y)
            let delta = hypot(point.x - center.x, point.y - center.y)
            let reach = max(22, part.width * camera.scale * 0.52)
            if delta < distance && delta <= reach {
                nearest = part
                distance = delta
            }
        }
        guard let nearest else { return }
        touches[nearest, default: 0] += 1
        TrailFeedback.play(.tap)
    }

    private func pan(_ camera: PaintingSpace) -> some Gesture {
        DragGesture(minimumDistance: 10)
            .onChanged { gesture in
                guard !router.departing, camera.scale > 0,
                      abs(gesture.translation.width) > abs(gesture.translation.height)
                else { return }
                if !isPanning {
                    isPanning = true
                    router.dismissTip()
                }
                let half = camera.size.width * 0.5 / camera.scale
                let low = min(561, half)
                let high = max(561, PaintingSpace.art.width - half)
                let proposal = settledFocus - gesture.translation.width / camera.scale
                sceneFocus = min(high, max(low, proposal))
            }
            .onEnded { _ in
                isPanning = false
                settledFocus = sceneFocus
                returnToken += 1
            }
    }

    private func recenter() {
        withAnimation(quiet ? .easeOut(duration: 0.12) : .spring(duration: 0.65, bounce: 0.08)) {
            settledFocus = 561
            sceneFocus = 561
        }
        isPanning = false
    }

    private var vignette: some View {
        LinearGradient(
            stops: [
                .init(color: Color.ink.opacity(0.82), location: 0),
                .init(color: Color.ink.opacity(0.38), location: 0.115),
                .init(color: .clear, location: 0.27),
                .init(color: .clear, location: 0.79),
                .init(color: Color.ink.opacity(0.73), location: 0.91),
                .init(color: Color.ink.opacity(0.98), location: 1)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    private func overviewControls(width: CGFloat) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(ChickLanternTrailApp.displayName)
                        .font(.engraved(min(38, width * 0.067), weight: .bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.74)
                        .accessibilityAddTraits(.isHeader)
                    EngravedDivider().frame(height: 8)
                    progress
                }
                .frame(maxWidth: 360, alignment: .leading)
                .shadow(color: .ink, radius: 3, y: 2)
                Spacer(minLength: 0)
                gear.fixedSize()
            }
            .opacity(entered ? 1 : 0)
            .offset(y: quiet || entered ? 0 : -14)

            Spacer(minLength: 0)

            HStack(spacing: 10) {
                FarmLink(title: "Map", image: "cltMap", compact: width < 360) {
                    router.push(.map(nil))
                }
                .pipTarget("farm.map")
                Spacer(minLength: 6)
                FarmLink(title: "Flock", image: "cltFlock", compact: width < 360) {
                    router.push(.flock)
                }
                .pipTarget("farm.flock")
            }
            .padding(.horizontal, width > 380 ? 9 : 0)
            .padding(.bottom, 8)
            .opacity(entered ? 1 : 0)
            .offset(y: quiet || entered ? 0 : 17)
        }
        .foregroundStyle(Color.cream)
        .frame(maxWidth: 620)
        .padding(.top, 9)
        .padding(.horizontal, width < 360 ? 14 : 21)
        .opacity(router.departing ? 0.3 : 1)
    }

    private var progress: some View {
        Button {
            router.push(.map(chapter?.id))
        } label: {
            HStack(spacing: 5) {
                Image("cltFeather")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 38, height: 38)
                Text("\(chapterWins) / 15")
                    .monospacedDigit()
                    .font(.engraved(21))
                    .contentTransition(.numericText())
            }
            .frame(minHeight: 44)
            .padding(.leading, -5)
        }
        .accessibilityLabel("\(chapter?.name ?? "Chapter"), \(chapterWins) of 15 yards complete")
        .accessibilityHint("Show chapter map")
    }

    private var gear: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.25)) { settingTurn.toggle() }
            router.push(.settings)
        } label: {
            Image("cltSettings")
                .resizable()
                .scaledToFit()
                .frame(width: 50, height: 50)
                .rotationEffect(.degrees(!quiet && settingTurn ? 22 : 0))
                .shadow(color: .ink, radius: 4, y: 2)
        }
        .accessibilityLabel("Settings")
        .pipTarget("farm.settings")
    }

    private func coopLink(_ location: CGPoint, scale: CGFloat) -> some View {
        Color.clear
            .frame(width: max(75, 186 * scale), height: max(60, 130 * scale))
            .contentShape(Rectangle())
            .onTapGesture {
                TrailFeedback.play(.tap)
                router.push(.flock)
            }
            .position(location)
            .accessibilityHidden(true)
    }

    private func gateLink(at point: CGPoint, scale: CGFloat, size: CGSize, plaqueY: CGFloat) -> some View {
        let wide = title.count > 7 || type.isAccessibilitySize
        let plaqueWidth = min(size.width - 22, wide ? 227 : 178)
        let x = min(max(point.x, plaqueWidth / 2 + 5), size.width - plaqueWidth / 2 - 5)
        return ZStack {
            Button(action: advance) {
                Color.clear
                    .frame(width: max(72, 179 * scale), height: max(65, scale * 150))
                    .contentShape(Rectangle())
                    .pipTarget("farm.path")
            }
            .position(point)
            .accessibilityHidden(true)
            Button(action: advance) {
                GatePlate(
                    title: title,
                    yard: store.nextYard,
                    record: store.nextYard.flatMap { store.attempt($0) }
                )
                .frame(width: plaqueWidth)
            }
            .pipTarget("farm.gate")
            .accessibilityLabel(buttonLabel)
            .position(x: x, y: plaqueY)
            .opacity(entered && !router.departing ? 1 : 0)
            .offset(y: entered || quiet ? 0 : 10)
            .animation(.easeOut(duration: 0.14), value: router.departing)
        }
    }

    private func pipNotes(first: TrailCard) -> some View {
        VStack(spacing: 0) {
            Button {
                router.dismissTip()
                withAnimation(quiet ? nil : .easeInOut(duration: 0.23)) {
                    readingNotes.toggle()
                }
            } label: {
                HStack(spacing: 9) {
                    Image("cltPip")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 44, height: 44)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Pip’s Notes")
                            .font(.system(.headline, design: .serif))
                            .foregroundStyle(Color.brass)
                        if !readingNotes {
                            Text(verbatim: first.title)
                                .font(.subheadline)
                        }
                    }
                    .lineLimit(1)
                    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                    Spacer(minLength: 0)
                    Image(systemName: readingNotes ? "chevron.up" : "chevron.down")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Color.brass)
                        .accessibilityHidden(true)
                }
                .padding(.vertical, 5)
                .padding(.leading, 9)
                .padding(.trailing, 15)
            }
            .accessibilityValue(readingNotes ? "Expanded" : "Collapsed")
            .accessibilityHint(readingNotes ? "Hide the notes" : "Read tips for planning your trail")

            if readingNotes {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 16) {
                        ForEach(launch.cards, id: \.id) { card in
                            VStack(alignment: .leading, spacing: 10) {
                                EngravedDivider().frame(height: 8)
                                Text(verbatim: card.title)
                                    .font(.system(.title3, design: .serif, weight: .semibold))
                                    .foregroundStyle(Color.brass)
                                    .accessibilityAddTraits(.isHeader)
                                Text(verbatim: card.situation)
                                Label {
                                    Text(verbatim: card.move)
                                        .fontWeight(.semibold)
                                } icon: {
                                    Image(systemName: "arrow.turn.down.right")
                                        .foregroundStyle(Color.lagoon)
                                        .accessibilityHidden(true)
                                }
                                Text(verbatim: card.result)
                                    .foregroundStyle(Color.lagoon)
                            }
                        }
                    }
                    .font(.body)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
                }
                .scrollBounceBehavior(.basedOnSize)
                .transition(.opacity)
            }
        }
        .foregroundStyle(Color.cream)
        .nightPanel(20)
    }

    private func advance() {
        if store.pendingSunrise {
            router.push(.sunrise)
        } else if store.needsRepair {
            router.push(.repair)
        } else if let yard = store.nextYard {
            router.push(.yard(yard.id, nil))
        } else {
            router.push(store.completed < 90 ? .map(nil) : .daily)
        }
    }

    private func announcement(_ name: String) -> some View {
        HStack(spacing: 11) {
            Image("cltChick")
                .resizable()
                .scaledToFit()
                .frame(width: 46)
            Text("\(name) is home.")
                .font(.system(.headline, design: .serif))
                .foregroundStyle(Color.cream)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 6)
        .nightPanel()
        .allowsHitTesting(false)
    }

    private func welcome() async {
        recenter()
        withAnimation(.easeOut(duration: quiet ? 0.15 : 0.39)) {
            entered = true
            readingNotes = false
            settingTurn = false
            reveal = nil
        }
        if let name = recentlyRescued {
            recentlyRescued = nil
            newChick = true
            try? await Task.sleep(for: .milliseconds(quiet ? 150 : 480))
            guard !Task.isCancelled, active else {
                newChick = false
                return
            }
            withAnimation(.easeOut(duration: 0.35)) {
                newChick = false
                reveal = name
            }
            try? await Task.sleep(for: .seconds(1.7))
            withAnimation(.easeIn(duration: 0.2)) {
                reveal = nil
            }
        }

        let requested = router.helpRequest == "farm"
        guard requested || (store.guideTips && !store.hasSeen("farm.gate")) else { return }
        try? await Task.sleep(for: .milliseconds(requested ? 340 : 1150))
        guard !Task.isCancelled, active, !router.departing, !isPanning, !readingNotes else { return }
        router.helpRequest = nil
        let text = store.needsRepair
            ? "Choose your next repair at the gate."
            : "Your next trail starts at the gate."
        router.explain("farm.gate", text: text)
        store.markSeen("farm.gate")
    }
}

private struct FarmLink: View {
    let title: String
    let image: String
    let compact: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Image(image)
                    .resizable()
                    .scaledToFit()
                    .frame(width: compact ? 48 : 65, height: compact ? 43 : 54)
                    .pipTarget("link." + image)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.engraved(compact ? 21 : 26))
                    .lineLimit(1)
                    .minimumScaleFactor(0.76)
            }
            .frame(minHeight: 52)
            .shadow(color: .black, radius: 3, y: 3)
        }
    }
}

private struct GatePlate: View {
    let title: String
    let yard: Yard?
    let record: TrailAttempt?

    var body: some View {
        ZStack {
            EnamelPlate()
            HStack(spacing: 4) {
                VStack(spacing: 3) {
                    Text(title)
                        .font(.engraved(24, weight: .bold))
                        .foregroundStyle(Color.cream)
                        .lineLimit(1)
                        .minimumScaleFactor(0.77)
                        .shadow(color: .ink, radius: 3)
                    if let yard, let record {
                        ProgressView(value: Double(record.path.count), total: Double(yard.total))
                            .tint(record.failure == nil ? Color.brass : Color.coral)
                            .frame(width: 78, height: 3)
                    }
                }
                if record?.failure != nil {
                    Image("cltUndo")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 39, height: 39)
                } else {
                    Image("cltPlay")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 48, height: 48)
                }
            }
            .padding(.leading, 14)
            .padding(.trailing, 7)
        }
        .frame(height: 54)
        .background(alignment: .bottom) {
            SignPointer()
                .fill(Color.midnight)
                .overlay {
                    SignPointer()
                        .stroke(Color.brass, style: StrokeStyle(lineWidth: 2.4, lineJoin: .round))
                }
                .frame(width: 32, height: 19)
                .offset(y: 15)
        }
    }
}

private struct SignPointer: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: 0, y: 0))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.width, y: 0))
        return path
    }
}
