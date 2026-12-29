import SwiftUI

struct FlockScreen: View {
    @Environment(TrailRouter.self) private var router
    @Environment(TrailStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var type
    @Binding var portrait: Yard?
    @State private var leafOpened = false
    @State private var request = 0
    @Namespace private var pictures
    @AccessibilityFocusState private var focus: String?

    private var rescued: [Yard] {
        store.yards
            .filter { $0.chick != nil && store.win($0) != nil }
            .sorted { (store.win($0)?.firstAt ?? .distantFuture) < (store.win($1)?.firstAt ?? .distantFuture) }
    }

    private var focusID: String { rescued.first?.id ?? "C1-A3" }

    var body: some View {
        ZStack {
            album
                .allowsHitTesting(portrait == nil)
                .accessibilityHidden(portrait != nil)
            if let portrait, let chapter = store.chapters.first(where: { $0.id == portrait.chapterID }) {
                FlockPortrait(chapter: chapter, level: portrait, pictures: pictures) {
                    router.dismissTip()
                    withAnimation(pageTurn) {
                        self.portrait = nil
                    }
                }
                .transition(.opacity)
                .zIndex(2)
            }
        }
        .foregroundStyle(Color.cream)
        .frame(maxWidth: 660, maxHeight: .infinity)
        .frame(maxWidth: .infinity)
        .background { JournalBinding() }
        .onChange(of: portrait?.id) { previous, current in
            if current == nil { focus = previous }
        }
    }

    private var pageTurn: Animation {
        reduced ? .easeOut(duration: 0.15) : .spring(duration: 0.36, bounce: 0.06)
    }

    private var album: some View {
        ScrollViewReader { reader in
            VStack(spacing: 0) {
                JournalHeading(title: "Flock \(rescued.count)/12", icon: "cltFlock", help: { request += 1 })
                ScrollView {
                    VStack(spacing: 18) {
                        if rescued.isEmpty {
                            Text("Find your first chick in a repaired yard.")
                                .font(.callout.weight(.medium))
                                .multilineTextAlignment(.center)
                                .foregroundStyle(Color.cream)
                                .padding(.horizontal)
                        }
                        if store.completed == 90 { FeatherWreath() }
                        ForEach(store.chapters, id: \.id) { chapter in
                            chapterSpread(chapter)
                        }
                        if store.storyCount == 72 {
                            TrailButton("Replay Sunrise", icon: "cltPlay") { router.push(.sunrise) }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 6)
                    .padding(.bottom, 22)
                    .rotation3DEffect(
                        .degrees(reduced || leafOpened ? 0 : -27),
                        axis: (x: 0, y: 1, z: 0), anchor: .leading
                    )
                    .opacity(leafOpened ? 1 : 0.1)
                }
                .scrollIndicators(.hidden)
                TrailButton("Progress", icon: "cltFlock") { router.push(.progress) }
                    .padding(.vertical, 8)
            }
            .onAppear {
                withAnimation(.easeOut(duration: reduced ? 0.16 : 0.42)) { leafOpened = true }
                let requested = router.helpRequest == "flock"
                if requested { router.helpRequest = nil }
                let seen = rescued.isEmpty ? "flock.empty" : "flock"
                if requested || (store.guideTips && !store.hasSeen(seen)) { request += 1 }
            }
            .task(id: request) {
                guard request > 0 else { return }
                let initiallyEmpty = rescued.isEmpty
                withAnimation(.easeOut(duration: reduced ? 0 : 0.23)) {
                    reader.scrollTo(focusID, anchor: .center)
                }
                try? await Task.sleep(for: .milliseconds(430))
                guard !Task.isCancelled, router.top == .flock, portrait == nil else { return }
                let tip = initiallyEmpty
                    ? "Tap a silhouette to find the building that leads to this chick."
                    : "Tap a chick to see its journey."
                router.explain("flock", text: tip)
                store.markSeen(initiallyEmpty ? "flock.empty" : "flock")
            }
        }
    }

    private func chapterSpread(_ chapter: Chapter) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Rectangle().fill(JournalPaper.sienna.opacity(0.5)).frame(height: 1)
                Text(chapter.name)
                    .font(.system(.title3, design: .serif, weight: .bold))
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.center)
                    .layoutPriority(1)
                    .accessibilityAddTraits(.isHeader)
                Rectangle().fill(JournalPaper.sienna.opacity(0.5)).frame(height: 1)
            }
            let layout = type.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: 16))
                : AnyLayout(HStackLayout(alignment: .top, spacing: 18))
            layout {
                chickEntry(chapter, node: "A3")
                chickEntry(chapter, node: "B3")
            }
            .background {
                if !type.isAccessibilitySize {
                    StitchedSpine()
                        .frame(width: 8)
                        .accessibilityHidden(true)
                }
            }
            JournalRuleLine()
            HStack(spacing: 13) {
                ForEach(["XA", "XF", "XB"], id: \.self) { code in
                    if let level = store.yard("\(chapter.id)-\(code)") {
                        feather(level)
                    }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Side trails")
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .modifier(JournalLeaf())
    }

    @ViewBuilder private func chickEntry(_ chapter: Chapter, node: String) -> some View {
        if let level = store.yard("\(chapter.id)-\(node)"), let chick = level.chick {
            let found = store.win(level) != nil
            let building = node == "A3" ? chapter.buildingA : chapter.buildingB
            Button {
                router.dismissTip()
                request = 0
                TrailFeedback.play(found ? .chick : .blocked)
                withAnimation(pageTurn) { portrait = level }
            } label: {
                VStack(spacing: 4) {
                    if portrait?.id == level.id && !reduced {
                        Color.clear
                            .aspectRatio(1, contentMode: .fit)
                            .frame(maxWidth: 124)
                    } else if reduced {
                        ChickMedallion(level: level, found: found).frame(maxWidth: 124)
                    } else {
                        ChickMedallion(level: level, found: found)
                            .matchedGeometryEffect(id: level.id, in: pictures)
                            .frame(maxWidth: 124)
                    }
                    Text(found ? chick.name : building)
                        .font(.system(.headline, design: .serif))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .foregroundStyle(found ? JournalPaper.umber : JournalPaper.sienna)
                }
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(TrailPressStyle(silent: true))
            .accessibilityLabel(found ? "\(chick.name), \(chapter.name)" : "Missing chick, \(building)")
            .accessibilityHint(found ? "See this chick’s journey." : "Find this chick on the map.")
            .accessibilityFocused($focus, equals: level.id)
            .journalTipTarget("flock", when: portrait == nil && level.id == focusID)
            .id(level.id)
        }
    }

    private func feather(_ level: Yard) -> some View {
        let earned = store.win(level) != nil
        let isOpen = store.isOpen(level)
        return Button {
            TrailFeedback.play(earned ? .feather : isOpen ? .tap : .blocked)
            router.focusYardID = level.id
            router.push(.map(level.chapterID))
        } label: {
            ZStack {
                Circle()
                    .fill(earned ? Color.midnight : JournalPaper.edge)
                    .overlay { Circle().stroke(JournalPaper.sienna.opacity(0.5), lineWidth: 1.4) }
                Image("cltFeather")
                    .resizable()
                    .scaledToFit()
                    .padding(8)
                    .saturation(earned ? 1 : 0)
                    .opacity(earned ? 1 : 0.36)
                if !isOpen {
                    Image(systemName: "lock.fill")
                        .font(.caption.bold())
                        .foregroundStyle(Color.cream)
                        .padding(5)
                        .background(JournalPaper.umber, in: Circle())
                }
            }
            .frame(width: 45, height: 45)
        }
        .buttonStyle(TrailPressStyle(silent: true))
        .accessibilityLabel("Side Trail, \(level.title)")
        .accessibilityValue(earned ? "Feather collected" : isOpen ? "Open" : "Locked")
        .accessibilityHint("Show on Map")
    }
}

private struct StitchedSpine: View {
    var body: some View {
        GeometryReader { proxy in
            let x = proxy.size.width * 0.5
            Path { fold in
                fold.move(to: CGPoint(x: x, y: 0))
                fold.addLine(to: CGPoint(x: x, y: proxy.size.height))
            }
            .stroke(JournalPaper.sienna.opacity(0.4), style: StrokeStyle(
                lineWidth: 1.5, lineCap: .round, dash: [4, 5]
            ))
            .shadow(color: JournalPaper.umber.opacity(0.34), radius: 2, x: -1)
        }
    }
}

private struct ChickMedallion: View {
    let level: Yard
    let found: Bool

    var body: some View {
        let branchA = level.node == "A3"
        let ribbon = ChapterAccent.tint(level.chapterID)
        GeometryReader { proxy in
            let edge = min(proxy.size.width, proxy.size.height)
            ZStack {
                Circle()
                    .fill(.radialGradient(
                        colors: found ? [Color.cream, JournalPaper.edge] : [JournalPaper.edge, Color.cream],
                        center: .center, startRadius: 0, endRadius: edge * 0.52
                    ))
                    .overlay { Circle().stroke(JournalPaper.sienna.opacity(0.52), lineWidth: 1.5) }
                if found {
                    Image("cltChick")
                        .resizable()
                        .scaledToFit()
                        .shadow(color: JournalPaper.umber.opacity(0.4), radius: 3, y: 3)
                } else {
                    Image("cltChick")
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                        .foregroundStyle(JournalPaper.umber.opacity(0.52))
                    Image(systemName: "questionmark")
                        .font(.system(size: edge * 0.25, weight: .semibold, design: .serif))
                        .foregroundStyle(Color.cream)
                        .offset(y: -edge * 0.09)
                }
                if found {
                    Capsule()
                        .fill(ribbon.gradient)
                        .frame(width: edge * 0.36, height: edge * 0.062)
                        .rotationEffect(.degrees(-8))
                        .offset(x: edge * 0.035, y: edge * 0.095)
                    Circle()
                        .fill(ribbon)
                        .overlay {
                            Circle().stroke(Color.cream, lineWidth: max(1, edge * 0.01))
                            Image(systemName: branchA ? "leaf.fill" : "star.fill")
                                .font(.system(size: edge * 0.098, weight: .bold))
                                .foregroundStyle(level.chapterID == "C3" ? JournalPaper.umber : Color.cream)
                        }
                        .frame(width: edge * 0.19, height: edge * 0.19)
                        .offset(x: edge * 0.12, y: edge * 0.14)
                }
            }
            .frame(width: edge, height: edge)
            .scaleEffect(x: branchA ? 1 : -1, y: 1)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

private struct FlockPortrait: View {
    @Environment(TrailRouter.self) private var router
    @Environment(TrailStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduced
    let chapter: Chapter
    let level: Yard
    let pictures: Namespace.ID
    let close: () -> Void
    @AccessibilityFocusState private var reading: Bool
    @State private var helpRequest = 0

    private var name: String { level.chick?.name ?? "Chick" }
    private var building: String { level.node == "A3" ? chapter.buildingA : chapter.buildingB }
    private var found: Bool { store.win(level) != nil }

    var body: some View {
        ScrollViewReader { reader in
            VStack(spacing: 0) {
                JournalHeading(title: found ? name : "Missing Chick", help: {
                    helpRequest += 1
                }, close: close)
                ScrollView { detail }
            }
            .task(id: helpRequest) {
                guard helpRequest > 0 else { return }
                withAnimation(.easeOut(duration: reduced ? 0 : 0.21)) {
                    reader.scrollTo("portraitAction", anchor: .center)
                }
                try? await Task.sleep(for: .milliseconds(260))
                guard !Task.isCancelled, router.top == .flock else { return }
                router.explain("flock", text: found
                    ? "Watch the last journey that brought \(name) home."
                    : "Open the map to find the \(building).")
            }
        }
        .background(Color.ink)
        .accessibilityAction(.escape, close)
        .onAppear { reading = true }
    }

    private var detail: some View {
        VStack(spacing: 16) {
            Text(chapter.name)
                .font(.system(.title2, design: .serif, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($reading)
            if reduced {
                ChickMedallion(level: level, found: found).frame(maxWidth: 214)
            } else {
                ChickMedallion(level: level, found: found)
                    .matchedGeometryEffect(id: level.id, in: pictures)
                    .frame(maxWidth: 214)
            }
            if let win = store.win(level) {
                Text(JournalPaper.note(for: name))
                    .font(.system(.title3, design: .serif).italic())
                JournalRuleLine()
                Text("Found in \(level.title)").font(.headline)
                if win.firstAt != win.lastAt {
                    Text("Latest route").font(.callout.weight(.medium))
                }
                YardThumbnail(yard: level, path: win.path)
                    .frame(maxWidth: 110)
                JournalReplayButton(yard: level)
                    .pipTarget("flock")
                    .id("portraitAction")
            } else {
                Image("clt" + building)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 84, height: 77)
                    .accessibilityHidden(true)
                Text("Follow the \(building) path.")
                    .font(.headline)
                Text(store.journalRequirement(for: level) ?? "Finish \(level.title) to bring this chick home.")
                    .font(.callout)
                TrailButton("Show on Map", icon: "cltMap") {
                    router.focusYardID = level.id
                    router.push(.map(chapter.id))
                }
                .pipTarget("flock")
                .id("portraitAction")
            }
        }
        .multilineTextAlignment(.center)
        .padding(20)
        .frame(maxWidth: .infinity)
        .modifier(JournalLeaf())
        .padding(16)
    }
}

private struct FeatherWreath: View {
    @Environment(TrailRouter.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var type
    @State private var arrived = false

    var body: some View {
        VStack(spacing: 9) {
            ZStack {
                ForEach(0..<18, id: \.self) { index in
                    Image("cltFeather")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 32, height: 32)
                        .rotationEffect(.degrees(47))
                        .offset(y: -86)
                        .rotationEffect(.degrees(20 * Double(index)))
                        .opacity(arrived ? 1 : 0)
                        .scaleEffect(arrived || reduced ? 1 : 0.86)
                        .animation(.easeOut(duration: reduced ? 0.15 : 0.3)
                            .delay(reduced ? 0 : Double(index) * 0.022), value: arrived)
                }
                Text(type.isAccessibilitySize ? "90" : ChickLanternTrailApp.displayName.replacingOccurrences(of: " ", with: "\n"))
                    .font(.system(.title2, design: .serif, weight: .semibold))
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .minimumScaleFactor(0.65)
                    .frame(width: 112, height: 108)
            }
            .frame(width: 210, height: 210)
            .accessibilityHidden(true)
            Text("All 90 yards complete")
                .font(.headline)
                .multilineTextAlignment(.center)
            TrailButton("View Farm") { router.push(.panorama) }
        }
        .onAppear { arrived = true }
    }
}
