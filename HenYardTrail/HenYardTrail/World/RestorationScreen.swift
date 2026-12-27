import SwiftUI

struct RestorationScreen: View {
    @Environment(TrailRouter.self) private var router
    @Environment(TrailStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.scenePhase) private var scene

    @State private var choice: FarmPart?
    @State private var requested: FarmPart?
    @State private var began: Date?
    @State private var finished = false
    @State private var guideRequest = 0
    @State private var nextTip = false
    @Namespace private var brassPlate
    @AccessibilityFocusState private var readyToPlay: Bool

    private var chapterID: String { requested?.chapter ?? store.currentChapter?.id ?? "" }
    private var pieces: [FarmPart] { FarmPart.allCases.filter { $0.chapter == chapterID } }
    private var installed: [String] { store.repairs(chapterID) }
    private var available: [FarmPart] { pieces.filter { !installed.contains($0.branch) } }
    private var part: FarmPart? { requested ?? choice ?? available.first }
    private var active: Bool { scene == .active && router.top == .repair }

    /// The store immediately shows its new in-memory selection. Wait for its
    /// write to settle before presenting the repair as a finished change.
    private var savedPart: FarmPart? {
        guard active, !store.saving, store.saveError == nil, !finished,
              let requested, installed.contains(requested.branch) else { return nil }
        return requested
    }

    var body: some View {
        GeometryReader { proxy in
            if let part {
                let fraction: CGFloat = type.isAccessibilitySize ? 0.72 : 0.62
                let height = min(proxy.size.height * fraction, type >= .xxLarge ? 630 : 460)
                let margin = proxy.safeAreaInsets.bottom + height + 12
                ZStack(alignment: .bottom) {
                    RepairPainting(
                        part: part, pieces: pieces, margin: margin, pending: requested != nil,
                        began: began, finished: finished, active: active,
                        select: select
                    )
                    .ignoresSafeArea()
                    .transaction { transaction in
                        if reduced { transaction.animation = nil }
                    }

                    VStack(spacing: 0) {
                        Spacer(minLength: 0)
                        pane(part, height: height)
                            .frame(maxWidth: 596)
                            .padding(.horizontal, 12)
                            .padding(.bottom, 8)
                    }
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
            } else {
                FarmPainting(active: active)
                    .ignoresSafeArea()
                TrailButton("Return Home") { router.home() }
                    .padding(22)
                    .frame(maxHeight: .infinity, alignment: .bottom)
            }
        }
        .foregroundStyle(Color.cream)
        .onAppear {
            if let branch = router.repairBranch {
                choice = available.first { $0.branch == branch }
                router.repairBranch = nil
            }
            if store.guideTips && !store.hasSeen("repair") && requested == nil {
                askPip()
            }
        }
        .task(id: savedPart) {
            guard let savedPart else { return }
            if began == nil {
                began = .now
                TrailFeedback.play(.repair)
            }
            guard let began else { return }
            let remaining = (reduced ? 0.16 : 0.74) - Date.now.timeIntervalSince(began)
            if remaining > 0 { try? await Task.sleep(for: .seconds(remaining)) }
            guard !Task.isCancelled, active, requested == savedPart else { return }
            withAnimation(.easeOut(duration: reduced ? 0.14 : 0.2)) {
                finished = true
                readyToPlay = true
            }
        }
        .onChange(of: store.saveError) { _, error in
            if error == nil, let requested, !installed.contains(requested.branch) {
                self.requested = nil
                began = nil
                finished = false
            }
        }
    }

    private func pane(_ part: FarmPart, height: CGFloat) -> some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(spacing: 11) {
                    if finished {
                        nextYard(part)
                            .transition(.opacity)
                    } else if requested != nil {
                        fitting(part)
                            .transition(.opacity)
                    } else {
                        selection(part)
                            .transition(.opacity)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: panelHeight(limit: height))
            .nightPanel(24)
            .animation(.easeInOut(duration: 0.18), value: requested)
            .animation(.easeInOut(duration: 0.18), value: finished)
            .task(id: guideRequest) {
                guard guideRequest != 0, active, requested == nil || finished else { return }
                let target = guideTarget(part)
                withAnimation(.easeOut(duration: reduced ? 0 : 0.22)) {
                    reader.scrollTo(target, anchor: .center)
                }
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled, active, store.saveError == nil else { return }
                let text: String
                if finished {
                    text = "Your new path is ready. Start at the first yard."
                } else if nextTip {
                    text = available.count > 1
                        ? "Look at the other rule before you choose. Both paths stay yours."
                        : "Tap the miniature to see one step at a time."
                } else {
                    text = available.count > 1
                        ? "Choose which rule to learn first. Both paths stay yours."
                        : "Repair the \(part.title) to open the second path."
                }
                router.explain(target, text: text)
                store.markSeen("repair")
            }
        }
    }

    private func panelHeight(limit: CGFloat) -> CGFloat {
        if finished { return type >= .xxLarge ? limit : min(244, limit) }
        if requested != nil { return min(type.isAccessibilitySize ? 182 : 108, limit) }
        return limit
    }

    @ViewBuilder private func selection(_ part: FarmPart) -> some View {
        HStack(spacing: 9) {
            VStack(alignment: .leading, spacing: 3) {
                Text(installed.isEmpty ? "Which path comes first?" : "One more repair")
                    .font(.system(.title2, design: .serif, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                    .fixedSize(horizontal: false, vertical: true)
                Text(installed.isEmpty ? "You’ll repair both." : "Open the other path.")
                    .font(.callout)
            }
            Spacer(minLength: 0)
            RimButton(symbol: "questionmark", label: "Ask Pip", action: askPip)
        }
        let layout = type.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 8))
            : AnyLayout(HStackLayout(spacing: 8))
        layout {
            ForEach(pieces) { item in
                partChoice(item, selected: part == item)
            }
        }

        if let rule = store.yard("\(part.chapter)-\(part.branch)1")?.rules.first {
            RepairLesson(part: part, rule: rule)
                .id(part)
                .transition(.opacity)
                .pipTarget("repair.demo")
                .id("repair.demo")
        }
        TrailButton("Repair \(part.title)", silent: true) { confirm(part) }
            .disabled(!canConfirm(part))
        Button {
            guard requested == nil else { return }
            router.back()
        } label: {
            Text("Later")
                .frame(minWidth: 44, minHeight: 44)
        }
        .font(.headline)
        .foregroundStyle(Color.brass)
    }

    private func partChoice(_ item: FarmPart, selected: Bool) -> some View {
        let repaired = installed.contains(item.branch)
        return Button { select(item) } label: {
            VStack(spacing: 4) {
                Image(item.asset)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 83, height: 65)
                    .shadow(color: .black.opacity(0.65), radius: 3, y: 3)
                    .accessibilityHidden(true)
                Text(item.title)
                    .font(.system(.headline, design: .serif))
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 4) {
                    Image(systemName: repaired ? "checkmark.seal.fill" : selected ? "checkmark.circle.fill" : "circle")
                    Text(repaired ? "Repaired" : item.ruleName)
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(selected ? Color.brass : Color.cream)
            }
            .multilineTextAlignment(.center)
            .padding(.vertical, 9)
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity)
            .background(Color.ink.opacity(0.8), in: RoundedRectangle(cornerRadius: 16))
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 16)
                        .fill(Color.brass.opacity(0.55))
                        .overlay { RoundedRectangle(cornerRadius: 16).stroke(Color.brass, lineWidth: 2) }
                        .matchedGeometryEffect(id: "choice", in: brassPlate)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(TrailPressStyle(silent: true))
        .disabled(repaired)
        .accessibilityLabel("\(item.title), \(repaired ? "Repaired" : item.ruleName)")
        .accessibilityValue(repaired ? "Installed" : item.rule)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .pipTarget("repair." + item.branch)
        .id("repair." + item.branch)
    }

    private func fitting(_ item: FarmPart) -> some View {
        HStack(spacing: 12) {
            ProgressView().tint(Color.brass)
            Text("Repairing the \(item.title)…")
                .font(.system(.title3, design: .serif, weight: .semibold))
        }
        .padding(.vertical, 18)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private func nextYard(_ item: FarmPart) -> some View {
        HStack(spacing: 10) {
            Image(item.asset)
                .resizable()
                .scaledToFit()
                .frame(width: 66, height: 62)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text("\(item.title) repaired")
                    .font(.system(.title2, design: .serif, weight: .semibold))
                    .foregroundStyle(Color.brass)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($readyToPlay)
                Text(item.introduction).font(.callout)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            RimButton(symbol: "questionmark", label: "Ask Pip", action: askPip)
        }
        if let yard = store.nextYard {
            TrailButton("Play \(store.journalLabel(yard))", icon: "hytPlay") {
                guard !store.saving && store.saveError == nil else { return }
                router.home(to: .yard(yard.id, nil))
            }
            .disabled(store.saving)
            .pipTarget("repair.play")
            .id("repair.play")
        }
        Button {
            router.home()
        } label: {
            Text("Return Home")
                .font(.headline)
                .frame(minHeight: 44)
        }
    }

    private func guideTarget(_ selected: FarmPart) -> String {
        if finished { return "repair.play" }
        if nextTip {
            if let other = available.first(where: { $0 != selected }) {
                return "repair." + other.branch
            }
            return "repair.demo"
        }
        return "repair." + selected.branch
    }

    private func askPip() {
        nextTip = false
        guideRequest += 1
    }

    private func select(_ item: FarmPart) {
        guard requested == nil, available.contains(item) else { return }
        let showOther = router.tip?.target.hasPrefix("repair.") == true && !nextTip
        router.dismissTip()
        TrailFeedback.play(.toggle)
        withAnimation(reduced ? .easeOut(duration: 0.15) : .spring(duration: 0.31, bounce: 0.08)) {
            choice = item
        }
        nextTip = showOther
        guideRequest = showOther ? guideRequest + 1 : 0
    }

    private func canConfirm(_ part: FarmPart) -> Bool {
        guard active, !store.saving, store.saveError == nil, requested == nil else { return false }
        return store.needsRepair && part.chapter == store.currentChapter?.id && available.contains(part)
    }

    private func confirm(_ item: FarmPart) {
        guard canConfirm(item) else { return }
        guideRequest = 0
        router.dismissTip()
        requested = item
        store.repair(item.chapter, branch: item.branch)
        if !store.repairs(item.chapter).contains(item.branch) { requested = nil }
    }
}

/// Keep scene coordinates and the tappable sockets on the same transform.
/// If two sockets cannot fit, keep the selected one above the choices.
private struct RepairPainting: View {
    @Environment(TrailStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduced
    let part: FarmPart
    let pieces: [FarmPart]
    let margin: CGFloat
    let pending: Bool
    let began: Date?
    let finished: Bool
    let active: Bool
    let select: (FarmPart) -> Void

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let camera = frame(in: size)
            let space = PaintingSpace(size: size, center: camera.center, magnification: camera.zoom)
            let playing = active && began != nil && !finished
            TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !playing)) { timeline in
                let elapsed = max(0, timeline.date.timeIntervalSince(began ?? timeline.date))
                let amount = placement(elapsed)
                ZStack(alignment: .topLeading) {
                    FarmPainting(
                        active: active && (!pending || amount == 1),
                        focus: camera.center, magnification: camera.zoom,
                        arriving: pending && !finished ? part : nil, arrival: amount
                    )
                    LinearGradient(
                        colors: [.clear, .clear, Color.ink.opacity(0.75)],
                        startPoint: .top, endPoint: .bottom
                    )
                    .allowsHitTesting(false)
                    if !pending {
                        ForEach(pieces) { item in
                            let point = space.point(item.position.x, item.position.y)
                            if !store.repairs(item.chapter).contains(item.branch),
                               point.x > 25, point.x < size.width - 25,
                               point.y > 32, point.y < size.height - margin - 24 {
                                socket(item, selected: item == part, scale: space.scale)
                                    .position(point)
                            }
                        }
                    } else if playing {
                        fittingHalo(elapsed: elapsed, scale: space.scale)
                            .position(space.point(part.position.x, part.position.y))
                    }
                }
            }
        }
    }

    private func frame(in size: CGSize) -> (center: CGPoint, zoom: CGFloat) {
        let openHeight = max(80, size.height - margin)
        let desired = min(size.height * 0.31, openHeight * 0.62)
        let art = PaintingSpace.art
        let projected = max(1.5, (1 - desired / max(size.height, 1)) * art.height / (art.height - part.position.y))
        let zoom = min(2.4, projected)
        let scale = max(0.01, zoom * size.height / art.height)
        var subject = part.position
        if let other = pieces.first(where: { $0 != part }) {
            let dx = abs(other.position.x - subject.x) * scale
            let dy = abs(other.position.y - subject.y) * scale
            if dx < size.width - 114 && dy < openHeight - 124 && dx + dy > 68 {
                subject = CGPoint(x: (subject.x + other.position.x) / 2, y: (subject.y + other.position.y) / 2)
            }
        }
        let y = subject.y + (size.height * 0.5 - desired) / scale
        return (CGPoint(x: subject.x, y: y), zoom)
    }

    private func placement(_ elapsed: TimeInterval) -> CGFloat {
        if finished || !pending { return 1 }
        if reduced { return CGFloat(min(1, elapsed / 0.16)) }
        let t = min(1.0, max(0.0, (elapsed - 0.16) / 0.36))
        return CGFloat(t * t * (3 - 2 * t))
    }

    private func socket(_ item: FarmPart, selected: Bool, scale: CGFloat) -> some View {
        let size = max(46, min(88, item.width * scale))
        return Button { select(item) } label: {
            ZStack {
                Circle()
                    .fill(Color.ink.opacity(selected ? 0.42 : 0.64))
                Circle()
                    .strokeBorder(selected ? Color.brass : Color.cream, style: StrokeStyle(
                        lineWidth: selected ? 2 : 1.5, dash: selected ? [] : [4, 5]
                    ))
                Image(item.asset)
                    .resizable()
                    .scaledToFit()
                    .padding(8)
            }
            .frame(width: size, height: size)
            .shadow(color: selected ? Color.brass : .black, radius: selected ? 10 : 4)
            .scaleEffect(selected && !reduced ? 1.08 : 1)
        }
        .buttonStyle(TrailPressStyle(silent: true))
        .accessibilityHidden(true)
    }

    private func fittingHalo(elapsed: TimeInterval, scale: CGFloat) -> some View {
        let initial = min(1, elapsed / 0.16)
        let edge = min(1, max(0, (elapsed - 0.52) / 0.22))
        let width = max(54, part.width * scale * 1.45)
        return Circle()
            .stroke(Color.brass.opacity(initial * (1 - edge)), lineWidth: 2)
            .shadow(color: Color.brass, radius: 7)
            .frame(width: width, height: width)
            .scaleEffect(reduced ? 1 : 0.90 + edge * 0.25)
            .allowsHitTesting(false)
    }
}

/// A three-tile teaching strip. The numbers come from the first yard on
/// the branch. Its local cursor never opens or changes a game session.
private struct RepairLesson: View {
    @Environment(TrailRouter.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.scenePhase) private var scene

    let part: FarmPart
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    let rule: YardRule
    @State private var stage = 0
    @State private var automatic = true

    private var running: Bool {
        automatic && !voiceOver && !reduced && scene == .active && router.top == .repair
    }

    var body: some View {
        VStack(spacing: 8) {
            Text(part.rule)
                .font(.callout.weight(.medium))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                automatic = false
                router.dismissTip()
                TrailFeedback.play(.toggle)
                advance(to: (stage + 1) % 3)
            } label: {
                let arrangement = type >= .xxLarge
                    ? AnyLayout(VStackLayout(spacing: 8))
                    : AnyLayout(HStackLayout(spacing: 12))
                arrangement {
                    example
                    VStack(alignment: .leading, spacing: 5) {
                        Text(caption)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Color.cream)
                            .fixedSize(horizontal: false, vertical: true)
                            .contentTransition(.opacity)
                        Label(stage == 2 ? "Replay" : "Next step",
                              systemImage: stage == 2 ? "arrow.counterclockwise" : "arrow.right.circle")
                            .font(.caption.bold())
                            .foregroundStyle(Color.brass)
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(9)
                .frame(maxWidth: .infinity, minHeight: 61)
                .background(Color.ink, in: RoundedRectangle(cornerRadius: 13))
                .contentShape(Rectangle())
            }
            .buttonStyle(TrailPressStyle(silent: true))
            .accessibilityLabel("Example, \(part.ruleName)")
            .accessibilityValue("Step \(stage + 1) of 3. \(caption)")
            .accessibilityHint(stage == 2 ? "Restart the example." : "Show the next step.")
        }
        .task(id: running) {
            guard running else { return }
            for step in 1...2 where step > stage {
                try? await Task.sleep(for: .milliseconds(880))
                guard !Task.isCancelled, running else { return }
                advance(to: step)
            }
        }
    }

    private func advance(to next: Int) {
        withAnimation(reduced ? .easeOut(duration: 0.14) : .spring(duration: 0.23, bounce: 0.11)) {
            stage = next
        }
    }

    private var caption: String {
        let cues: [String]
        switch part {
        case .ladder:
            cues = ["Approach the rails.", "Hold your direction.", "Leave straight ahead."]
        case .nest:
            cues = ["Feather 1 first.", "Walk between marks.", "Then pick up 2."]
        case .wheel:
            cues = ["The bar is down.", "The drop opens it.", "Cross the open gate."]
        case .bridge:
            cues = ["Look for the arrow.", "Face the crossing.", "Travel with the arrow."]
        case .hive:
            let low = rule.values.first ?? 1
            let high = rule.values.last ?? low
            cues = ["Open on \(low)–\(high).", "Arrive at \(low).", "The flower is yours."]
        case .sails:
            cues = ["Approach the vane.", "Choose a side.", "Turn at the vane."]
        case .lookout:
            let count = rule.values.first ?? 1
            cues = ["Start at either flag.", "Count \(count) moves.", "Finish on the other flag."]
        case .sawmill:
            cues = ["The bar is raised.", "Cross the open seam.", "The notch lowers it."]
        case .boathouse:
            cues = ["I is open.", "The tide swaps sides.", "Now II is open."]
        case .beacon:
            cues = ["Find the light.", "Stand in the beam.", "Enter from the lit tile."]
        case .clock:
            let target = rule.values.first ?? 1
            cues = ["One tile early.", "Tile \(target). Right on time.", "Leave the clock."]
        case .bell:
            cues = ["First bell, 1 of 2.", "Both bells open the bar.", "Pass through."]
        }
        return cues[stage]
    }

    @ViewBuilder private var example: some View {
        if part == .lookout {
            flagInterval
        } else {
            let grid = BoardGrid(count: 3, side: 129)
            let row = part == .sails ? [11, 12, 22] : [11, 12, 13]
            let trail = Array(row.prefix(stage + 1))
            ZStack(alignment: .topLeading) {
                ForEach(row, id: \.self) { cell in
                    Image("hytTile")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 41, height: 41)
                        .brightness(trail.contains(cell) ? -0.18 : 0)
                        .position(grid.center(cell))
                }
                Path { path in
                    path.move(to: grid.center(row[0]))
                    for cell in trail.dropFirst() { path.addLine(to: grid.center(cell)) }
                }
                .stroke(Color.cream, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                YardSigns(rules: [sample], path: trail, grid: grid, emphasized: nil)
                    .frame(width: grid.side, height: grid.side)
                RoundedRectangle(cornerRadius: 7)
                    .strokeBorder(Color.lagoon, lineWidth: 2.3)
                    .frame(width: 41, height: 41)
                    .position(grid.center(row[stage]))
                if part == .clock || part == .hive {
                    let firstVisit = max(1, (rule.values.first ?? 2) - 1)
                    ForEach(row.indices, id: \.self) { index in
                        Text("\(firstVisit + index)")
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .foregroundStyle(index == stage ? Color.lagoon : Color.cream)
                            .position(x: grid.center(row[index]).x, y: 53)
                    }
                }
            }
            .frame(width: grid.side, height: diagramHeight, alignment: .topLeading)
            .clipped()
            .accessibilityHidden(true)
        }
    }

    private var diagramHeight: CGFloat {
        switch part {
        case .sails: 86
        case .clock, .hive: 63
        default: 44
        }
    }

    /// Keep the flag interval visible instead of implying adjacent flags.
    private var flagInterval: some View {
        HStack(spacing: 7) {
            Image(systemName: "flag.fill")
                .foregroundStyle(Color.lagoon)
            VStack(spacing: 3) {
                Text("\(rule.values.first ?? 1)")
                    .font(.headline.monospacedDigit())
                Image(systemName: "arrow.right")
                    .foregroundStyle(stage == 0 ? Color.cream : Color.lagoon)
            }
            Image(systemName: "flag.fill")
                .foregroundStyle(stage == 2 ? Color.lagoon : Color.cream)
        }
        .font(.title2)
        .frame(width: 129, height: 52)
        .accessibilityHidden(true)
    }

    private var sample: YardRule {
        let cells: [Int]
        switch part {
        case .ladder, .hive, .sails, .clock: cells = [12]
        case .nest, .lookout: cells = [11, 13]
        case .bridge, .beacon: cells = [12, 13]
        case .wheel: cells = [12, 12, 13]
        case .sawmill: cells = [13, 11, 12]
        case .boathouse: cells = [12, 11, 12, 12, 13]
        case .bell: cells = [11, 12, 12, 13]
        }
        return YardRule(kind: rule.kind, cells: cells, values: rule.values)
    }
}
