import SwiftUI

struct ChapterPage: View {
    @Environment(TrailRouter.self) private var router
    @Environment(TrailStore.self) private var store
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.accessibilityReduceMotion) private var reduced
    let chapter: Chapter

    @State private var selected: String?
    @State private var visitStarted = false
    @State private var introducing = false
    @State private var entrance = false
    @State private var helpRequest = 0

    private var chapterMessage: String? { store.journalRequirement(for: chapter) }
    private var repairReady: Bool { store.needsRepair && store.currentChapter?.id == chapter.id }

    private var guideNode: String {
        if let next = store.nextYard, next.chapterID == chapter.id { return next.node }
        if repairReady { return "repair" }
        if chapterMessage != nil { return "return" }
        for code in ["XA", "XB", "XF"] {
            if let level = yard(code), store.isOpen(level), store.win(level) == nil { return code }
        }
        return "I1"
    }

    private func yard(_ code: String) -> Yard? { store.yard("\(chapter.id)-\(code)") }

    private var tip: String {
        if let chapterMessage { return chapterMessage }
        if repairReady { return "Choose a repair to open your next path." }
        if guideNode == "I4" { return "Finish this yard to reach the fork." }
        if guideNode.hasPrefix("X") { return "A side trail earns a feather for your flock." }
        return "Tap this yard to see its route and rules."
    }

    var body: some View {
        GeometryReader { bounds in
            let linear = type >= .xxLarge || bounds.size.width < 345
            ScrollViewReader { reader in
                VStack(spacing: 0) {
                    JournalHeading(title: chapter.name, help: { helpRequest += 1 })
                    ScrollView {
                        VStack(spacing: 17) {
                            if let chapterMessage {
                                lockedChapter(chapterMessage)
                            }
                            if repairReady {
                                TrailButton("Repair") { router.push(.repair) }
                                    .disabled(store.saving)
                                    .pipTarget("map")
                                    .id("repair")
                            }
                            if linear {
                                accessibleSections
                            } else {
                                route
                            }
                        }
                        .padding(.horizontal, 15)
                        .padding(.top, 8)
                        .padding(.bottom, 28)
                    }
                    .scrollIndicators(.hidden)
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        if let selected, let level = store.yard(selected) {
                            preview(level, height: bounds.size.height)
                        }
                    }
                }
                .opacity(entrance ? 1 : 0.1)
                .offset(y: reduced || entrance ? 0 : 16)
                .overlay {
                    if introducing { ChapterArrival(chapter: chapter, skip: hideIntro) }
                }
                .onAppear {
                    withAnimation(.easeOut(duration: reduced ? 0.15 : 0.32)) { entrance = true }
                    if let id = router.focusYardID, let focus = store.yard(id), focus.chapterID == chapter.id {
                        router.focusYardID = nil
                        selected = id
                    }
                    guard !visitStarted else { return }
                    visitStarted = true
                    let key = "chapter." + chapter.id
                    if chapterMessage == nil && !store.hasSeen(key) && selected == nil {
                        introducing = true
                        store.markSeen(key)
                    } else if selected == nil && !guideNode.hasPrefix("I") {
                        reader.scrollTo(guideNode, anchor: .center)
                    }
                }
                .task(id: introducing) {
                    guard introducing else { return }
                    try? await Task.sleep(for: .milliseconds(1010))
                    if !Task.isCancelled { hideIntro() }
                }
                .task(id: selected) {
                    guard let selected, let level = store.yard(selected) else { return }
                    try? await Task.sleep(for: .milliseconds(50))
                    guard !Task.isCancelled else { return }
                    withAnimation(.easeOut(duration: reduced ? 0 : 0.2)) {
                        reader.scrollTo(level.node, anchor: .center)
                    }
                }
                .task(id: helpRequest) {
                    guard helpRequest > 0 else { return }
                    selected = nil
                    withAnimation(.easeOut(duration: reduced ? 0 : 0.2)) {
                        reader.scrollTo(guideNode, anchor: .center)
                    }
                    try? await Task.sleep(for: .milliseconds(240))
                    guard !Task.isCancelled, router.top == .map(chapter.id) else { return }
                    router.explain("map", text: tip)
                }
                .onDisappear { helpRequest = 0 }
            }
        }
    }

    private func hideIntro() {
        withAnimation(.easeOut(duration: 0.16)) { introducing = false }
    }

    private func lockedChapter(_ reason: String) -> some View {
        VStack(spacing: 8) {
            Label(reason, systemImage: "lock.fill")
                .font(.body.weight(.medium))
            Button {
                selected = nil
                router.replace(.map(nil))
            } label: {
                Text("Return to Map")
                    .frame(minHeight: 44)
            }
            .font(.headline)
            .foregroundStyle(Color.brass)
            .pipTarget("map")
            .id("return")
        }
        .padding(14)
        .frame(maxWidth: .infinity)
        .background(Color.midnight, in: RoundedRectangle(cornerRadius: 16))
    }

    private func preview(_ level: Yard, height: CGFloat) -> some View {
        ScrollView {
            YardPreview(level: level) {
                withAnimation(.easeOut(duration: 0.16)) { selected = nil }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxHeight: min(height * 0.52, type.isAccessibilitySize ? 530 : 392))
        .background(Color.ink.opacity(0.94))
        .transition(reduced ? .opacity : .move(edge: .bottom).combined(with: .opacity))
        .id(level.id)
    }

    private var route: some View {
        VStack(spacing: 31) {
            HStack(spacing: 0) {
                ForEach(["I1", "I2", "I3", "I4"], id: \.self) { code in
                    node(code)
                        .frame(maxWidth: .infinity)
                }
            }
            HStack(alignment: .top, spacing: 12) {
                branch("A", name: chapter.buildingA)
                branch("B", name: chapter.buildingB)
            }
            node("F1")
            ZStack {
                node("F2")
                HStack { Spacer(); node("XF").padding(.trailing, 22) }
            }
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 20)
        .backgroundPreferenceValue(TrailAnchorKey.self) { points in
            GeometryReader { proxy in
                let centers = points.mapValues { anchor in
                    let rect = proxy[anchor]
                    return CGPoint(x: rect.midX, y: rect.midY)
                }
                ChapterTracks(points: centers, lit: openNodes, revealed: entrance)
            }
            .accessibilityHidden(true)
        }
    }

    private var openNodes: Set<String> {
        Set(store.yards.filter {
            $0.chapterID == chapter.id && store.isOpen($0)
        }.map(\.node))
    }

    private func branch(_ letter: String, name: String) -> some View {
        VStack(spacing: 26) {
            building(letter, name: name)
            node(letter + "1")
            node(letter + "2")
            ZStack {
                node(letter + "3")
                HStack(spacing: 0) {
                    if letter == "A" { node("X" + letter) }
                    Spacer()
                    if letter == "B" { node("X" + letter) }
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func building(_ code: String, name: String) -> some View {
        let repaired = store.repairs(chapter.id).contains(code)
        let available = repairReady && !repaired
        return Button {
            if available {
                TrailFeedback.play(.tap)
                router.repairBranch = code
                router.push(.repair)
            } else if let level = yard(code + "1") {
                inspect(level)
            }
        } label: {
            VStack(spacing: 4) {
                Image("clt" + name)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 68, height: 57)
                    .saturation(repaired || available ? 1 : 0.35)
                    .accessibilityHidden(true)
                Text(name)
                    .font(.system(.headline, design: .serif))
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.center)
                Label(repaired ? "Repaired" : available ? "Repair" : "Locked",
                      systemImage: repaired ? "checkmark.circle.fill" : available ? "hammer.fill" : "lock.fill")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(repaired ? JournalPaper.spruce : JournalPaper.sienna)
            }
            .padding(11)
            .frame(maxWidth: .infinity)
            .modifier(JournalLeaf(radius: 18))
            .trailAnchor(code)
        }
        .buttonStyle(TrailPressStyle(silent: true))
        .disabled(available && store.saving)
    }

    private var accessibleSections: some View {
        VStack(spacing: 18) {
            listGroup("The approach", ["I1", "I2", "I3", "I4"])
            building("A", name: chapter.buildingA)
            listGroup(chapter.buildingA, ["A1", "A2", "A3", "XA"])
            building("B", name: chapter.buildingB)
            listGroup(chapter.buildingB, ["B1", "B2", "B3", "XB"])
            listGroup("The home stretch", ["F1", "F2", "XF"])
        }
    }

    private func listGroup(_ title: String, _ codes: [String]) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(title)
                .font(.system(.title2, design: .serif, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            ForEach(codes, id: \.self) { code in
                if let level = yard(code) {
                    Button {
                        inspect(level)
                    } label: {
                        HStack(spacing: 12) {
                            AtlasSeal(level: level, selected: selected == level.id)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(store.journalLabel(level)).font(.caption.bold())
                                Text(level.title).font(.headline)
                                Text(store.journalStatus(level))
                                    .font(.callout)
                                    .foregroundStyle(Color.brass)
                            }
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .padding(10)
                        .background(Color.midnight, in: RoundedRectangle(cornerRadius: 16))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(TrailPressStyle(silent: true))
                    .journalTipTarget("map", when: code == guideNode)
                    .id(code)
                }
            }
        }
    }

    @ViewBuilder private func node(_ code: String) -> some View {
        if let level = yard(code) {
            Button { inspect(level) } label: {
                AtlasSeal(level: level, selected: level.id == selected)
                    .trailAnchor(code)
            }
            .buttonStyle(TrailPressStyle(silent: true))
            .accessibilityLabel("\(store.journalLabel(level)), \(level.title)")
            .accessibilityValue(store.journalStatus(level))
            .accessibilityHint("Show yard details.")
            .journalTipTarget("map", when: code == guideNode)
            .id(code)
        }
    }

    private func inspect(_ level: Yard) {
        router.dismissTip()
        helpRequest = 0
        TrailFeedback.play(store.isOpen(level) ? .tap : .blocked)
        withAnimation(reduced ? .easeOut(duration: 0.15) : .spring(duration: 0.24, bounce: 0.1)) {
            selected = level.id == selected ? nil : level.id
        }
    }
}

private struct AtlasSeal: View {
    @Environment(TrailStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduced
    let level: Yard
    let selected: Bool

    private var available: Bool { store.isOpen(level) }
    private var current: Bool { store.nextYard?.id == level.id }
    private var complete: Bool { store.win(level) != nil }

    var body: some View {
        let number = store.number(level)
        let tint = current ? Color.lagoon : available ? Color.brass : Color.cream.opacity(0.58)
        ZStack {
            Circle()
                .fill(.linearGradient(colors: [.midnight, .ink], startPoint: .top, endPoint: .bottom))
                .overlay { Circle().stroke(tint, lineWidth: current || selected ? 3 : 1.5) }
                .shadow(color: current || selected ? tint.opacity(0.6) : .black, radius: 5)
            if level.isSide {
                Image("cltFeather")
                    .resizable()
                    .scaledToFit()
                    .padding(9)
                    .saturation(complete ? 1 : 0)
                    .opacity(available ? 1 : 0.56)
            } else if number > 0 {
                Text(String(format: "%02d", number))
                    .font(.system(size: 19, weight: .bold, design: .serif))
                    .foregroundStyle(tint)
            } else {
                Image(systemName: "lock.fill")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(tint)
                    .rotationEffect(.degrees(!reduced && selected ? -13 : 0))
            }
        }
        .frame(width: level.isSide ? 45 : 52, height: level.isSide ? 45 : 52)
        .overlay(alignment: .topTrailing) {
            if complete {
                stamp("checkmark", tint: Color.brass)
            } else if !available && (number > 0 || level.isSide) {
                stamp("lock.fill", tint: Color.cream)
                    .rotationEffect(.degrees(!reduced && selected ? -12 : 0))
            } else if current {
                stamp("location.fill", tint: Color.lagoon)
            }
        }
        .overlay(alignment: .bottomLeading) {
            if let attempt = store.attempt(level) {
                stamp(attempt.failure == nil ? "pause.fill" : "arrow.uturn.backward",
                      tint: attempt.failure == nil ? Color.lagoon : Color.coral)
            }
        }
        .scaleEffect(!reduced && selected ? 1.06 : 1)
        .contentShape(Rectangle())
    }

    private func stamp(_ symbol: String, tint: Color) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 10, weight: .black))
            .foregroundStyle(Color.ink)
            .frame(width: 19, height: 19)
            .background(tint, in: Circle())
            .overlay { Circle().stroke(Color.ink) }
    }
}

private struct ChapterTracks: View {
    let points: [String: CGPoint]
    let lit: Set<String>
    let revealed: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced

    private let segments = [
        ["I1", "I2", "I3", "I4"], ["I4", "A", "A1", "A2", "A3"],
        ["I4", "B", "B1", "B2", "B3"], ["A3", "XA"], ["B3", "XB"],
        ["A3", "F1"], ["B3", "F1"], ["F1", "F2", "XF"]
    ]

    var body: some View {
        ZStack {
            forPaths(onlyLit: false)
                .stroke(Color.cream.opacity(0.5), style: StrokeStyle(
                    lineWidth: 2, lineCap: .round, dash: [4, 5]
                ))
            forPaths(onlyLit: true)
                .trim(from: 0, to: revealed || reduced ? 1 : 0)
                .stroke(Color.brass, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .shadow(color: Color.brass.opacity(0.7), radius: 4)
        }
    }

    private func forPaths(onlyLit: Bool) -> Path {
        Path { path in
            for segment in segments {
                for (from, to) in zip(segment, segment.dropFirst()) {
                    let isBuilding = to == "A" || to == "B"
                    guard let begin = points[from], let end = points[to],
                          !onlyLit || lit.contains(isBuilding ? to + "1" : to) else { continue }
                    path.move(to: begin)
                    if isBuilding || to == "F1" {
                        let junctionY = begin.y + (isBuilding ? 42 : 40)
                        path.addCurve(to: end,
                            control1: CGPoint(x: begin.x, y: junctionY),
                            control2: CGPoint(x: end.x, y: junctionY))
                    } else {
                        path.addLine(to: end)
                    }
                }
            }
        }
    }
}

private struct ChapterArrival: View {
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(TrailStore.self) private var store
    let chapter: Chapter
    let skip: () -> Void
    @State private var zoomed = false

    private var camera: UnitPoint {
        switch chapter.id {
        case "C1": .leading
        case "C2", "C4", "C5": .topLeading
        case "C3": .trailing
        default: .topTrailing
        }
    }

    var body: some View {
        Button(action: skip) {
            ZStack {
                Color.ink
                GeometryReader { proxy in
                    Image("cltFarm")
                        .resizable()
                        .scaledToFill()
                        .scaleEffect(reduced ? 1 : zoomed ? 1.28 : 1, anchor: camera)
                        .opacity(0.64)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
                }
                VStack(spacing: 12) {
                    Text(chapter.name)
                        .font(.system(.title, design: .serif, weight: .bold))
                    HStack(spacing: 24) {
                        ForEach([chapter.buildingA, chapter.buildingB], id: \.self) { name in
                            Image("clt" + name)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 79, height: 79)
                                .shadow(color: .black, radius: 5)
                        }
                    }
                    if store.guideTips {
                        HStack(spacing: 10) {
                            Image("cltPip")
                                .resizable()
                                .scaledToFit()
                                .frame(width: 54, height: 54)
                            Text(ChapterAccent.introduction(chapter.id))
                                .font(.headline)
                                .multilineTextAlignment(.leading)
                        }
                    }
                }
                .padding(18)
                .background(Color.midnight, in: RoundedRectangle(cornerRadius: 22))
                .padding(.horizontal, 20)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(TrailPressStyle())
        .accessibilityLabel("\(chapter.name). Skip introduction.")
        .onAppear {
            withAnimation(.easeOut(duration: 1.0)) { zoomed = true }
        }
    }
}
