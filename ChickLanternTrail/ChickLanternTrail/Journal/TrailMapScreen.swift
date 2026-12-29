import SwiftUI

struct TrailMapScreen: View {
    @Environment(TrailStore.self) private var store
    let chapterID: String?

    var body: some View {
        Group {
            if let chapter = store.chapters.first(where: { $0.id == chapterID }) {
                ChapterPage(chapter: chapter)
            } else {
                FarmAtlas()
            }
        }
        .frame(maxWidth: 690, maxHeight: .infinity)
        .foregroundStyle(Color.cream)
        .frame(maxWidth: .infinity)
        .background { JournalBinding() }
    }
}

private struct FarmAtlas: View {
    @Environment(TrailStore.self) private var store
    @Environment(TrailRouter.self) private var router
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var type
    @State private var section = JournalFilter.overview
    @State private var preview: String?
    @State private var inspected: String?
    @State private var initialFocus = false
    @State private var unrolled = false
    @State private var helpRequest = 0
    @State private var dayKey = ""

    private var active: Bool { router.top == .map(nil) && phase == .active }

    private var current: String {
        store.currentChapter?.id ?? store.chapters.last?.id ?? "C1"
    }

    private var filtered: [Yard] {
        switch section {
        case .playing:
            return store.yards.filter { store.attempt($0) != nil }.sorted {
                (store.attempt($0)?.revision ?? 0) > (store.attempt($1)?.revision ?? 0)
            }
        case .side:
            return store.yards.filter(\.isSide).sorted { lhs, rhs in
                let a = rank(lhs)
                let b = rank(rhs)
                return a == b ? lhs.id < rhs.id : a < b
            }
        default:
            return []
        }
    }

    private func rank(_ yard: Yard) -> Int {
        if store.win(yard) != nil { return 1 }
        return store.isOpen(yard) ? 0 : 2
    }

    private var tipID: String {
        if section == .overview { return current }
        return filtered.first?.id ?? "empty"
    }

    private var explanation: String {
        switch section {
        case .side: store.completed == 90
            ? "All 18 feathers are yours. Open a trail to watch your route."
            : "Open a side trail to earn an engraved feather."
        case .playing: filtered.isEmpty
            ? "Return to the map to start your next trail."
            : "Open an unfinished yard to pick up where you left off."
        default:
            if store.storyCount == 72 {
                "Open this chapter to revisit a yard or a side trail."
            } else if store.needsRepair {
                "Open this chapter to choose a repair."
            } else {
                "Open this chapter to find your next yard."
            }
        }
    }

    var body: some View {
        ScrollViewReader { reader in
            VStack(spacing: 0) {
                JournalHeading(title: "Map", icon: "cltMap", help: { helpRequest += 1 })
                ScrollView {
                    VStack(spacing: 14) {
                        summary
                        JournalTabs(tabs: [.overview, .side, .playing], selection: $section)
                            .id("tabs")
                        if section == .overview {
                            itinerary.transition(.opacity)
                        } else {
                            listings.transition(.opacity)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 30)
                }
                .scrollIndicators(.hidden)
            }
            .onAppear {
                if !initialFocus {
                    initialFocus = true
                    if store.storyCount == 72 && store.completed < 90 && router.helpRequest != "map" {
                        section = .side
                    }
                    if section == .overview && current != "C1" {
                        reader.scrollTo(current, anchor: .center)
                    }
                }
                withAnimation(.easeOut(duration: reduced ? 0.16 : 0.42)) { unrolled = true }
                let requested = router.helpRequest == "map"
                if requested { router.helpRequest = nil }
                if requested || (store.guideTips && !store.hasSeen("map")) {
                    helpRequest += 1
                }
            }
            .task(id: helpRequest) {
                guard helpRequest > 0 else { return }
                if section == .overview && current == "C1" {
                    reader.scrollTo(current, anchor: .center)
                } else {
                    withAnimation(.easeInOut(duration: reduced ? 0 : 0.22)) {
                        reader.scrollTo(tipID, anchor: .center)
                    }
                }
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled, router.top == .map(nil) else { return }
                router.explain("map", text: explanation)
                if !store.hasSeen("map") { store.markSeen("map") }
            }
            .modifier(LocalDayRefresh(active: active) { dayKey = store.today })
            .onChange(of: section) {
                preview = nil
                inspected = nil
                helpRequest = 0
            }
            .onChange(of: preview) { _, selected in
                if let selected {
                    withAnimation(.easeOut(duration: reduced ? 0 : 0.25)) {
                        reader.scrollTo("detail-\(selected)", anchor: .center)
                    }
                }
            }
        }
    }

    private var summary: some View {
        let stamped = store.stamps.contains(dayKey)
        let layout = type >= .xxLarge
            ? AnyLayout(VStackLayout(spacing: 12))
            : AnyLayout(HStackLayout(spacing: 6))
        return layout {
            JournalMetric(title: "Story", value: store.storyCount, total: 72, dark: true)
            JournalMetric(title: "Side Trails", value: store.completed - store.storyCount, total: 18, dark: true)
            Button {
                router.push(.daily)
            } label: {
                VStack(spacing: 4) {
                    Image(systemName: stamped ? "checkmark.seal.fill" : "calendar")
                        .foregroundStyle(Color.brass)
                        .font(.title2)
                        .accessibilityHidden(true)
                    Text("Daily Trail")
                        .font(.subheadline.bold())
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(Color.midnight, in: RoundedRectangle(cornerRadius: 16))
                .overlay {
                    RoundedRectangle(cornerRadius: 16).stroke(Color.brass.opacity(0.75))
                }
            }
            .accessibilityValue(stamped ? "Stamped" : "")
        }
    }

    private var itinerary: some View {
        VStack(spacing: 26) {
            ForEach(store.chapters.indices, id: \.self) { index in
                let chapter = store.chapters[index]
                let alternate = index.isMultiple(of: 2)
                let message = store.journalRequirement(for: chapter)
                VStack(spacing: 9) {
                    Button {
                        helpRequest = 0
                        router.dismissTip()
                        if message != nil {
                            TrailFeedback.play(.blocked)
                            withAnimation(.easeOut(duration: 0.18)) {
                                inspected = inspected == chapter.id ? nil : chapter.id
                            }
                        } else {
                            TrailFeedback.play(.tap)
                            router.push(.map(chapter.id))
                        }
                    } label: {
                        AtlasStop(chapter: chapter, current: chapter.id == current,
                                  locked: message != nil, inspecting: inspected == chapter.id,
                                  mirrored: !alternate)
                    }
                    .buttonStyle(TrailPressStyle(silent: true))
                    .accessibilityHint(message ?? "Open this chapter.")
                    .journalTipTarget("map", when: chapter.id == current)
                    .trailAnchor(chapter.id)

                    if let message, inspected == chapter.id {
                        Label(message, systemImage: "lock.fill")
                            .font(.callout.weight(.medium))
                            .foregroundStyle(Color.cream)
                            .padding(12)
                            .background(Color.ink, in: RoundedRectangle(cornerRadius: 15))
                            .fixedSize(horizontal: false, vertical: true)
                            .transition(.opacity)
                    }
                }
                .padding(alternate ? .trailing : .leading, type >= .xxLarge ? 0 : 26)
                .id(chapter.id)
            }
        }
        .backgroundPreferenceValue(TrailAnchorKey.self) { points in
            GeometryReader { proxy in
                let centers = store.chapters.compactMap { chapter -> CGPoint? in
                    guard let anchor = points[chapter.id] else { return nil }
                    let box = proxy[anchor]
                    return CGPoint(x: box.midX, y: box.midY)
                }
                let active = store.chapters.firstIndex(where: { $0.id == current }) ?? 0
                let whole = windingRoad(centers)
                let travelled = windingRoad(Array(centers.prefix(active + 1)))
                whole.stroke(Color.ink, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                whole.stroke(Color.brass.opacity(0.48), style: StrokeStyle(
                    lineWidth: 3, lineCap: .round, dash: [4, 6]
                ))
                travelled.trim(from: 0, to: reduced || unrolled ? 1 : 0)
                    .stroke(Color.brass, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .shadow(color: Color.brass, radius: 3)
            }
            .accessibilityHidden(true)
        }
        .rotation3DEffect(
            .degrees(reduced || unrolled ? 0 : -14),
            axis: (x: 0, y: 1, z: 0), anchor: .leading
        )
        .opacity(reduced || unrolled ? 1 : 0.3)
    }

    private func windingRoad(_ points: [CGPoint]) -> Path {
        Path { route in
            if let start = points.first { route.move(to: start) }
            for (last, next) in zip(points, points.dropFirst()) {
                let midway = (last.y + next.y) / 2
                route.addCurve(to: next,
                    control1: CGPoint(x: last.x, y: midway),
                    control2: CGPoint(x: next.x, y: midway))
            }
        }
    }

    @ViewBuilder private var listings: some View {
        let entries = filtered
        if entries.isEmpty {
            VStack(spacing: 18) {
                Image("cltMap")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 94)
                    .accessibilityHidden(true)
                Text("No unfinished yards.")
                    .font(.system(.title3, design: .serif, weight: .semibold))
                TrailButton("Show Map") {
                    withAnimation(.easeInOut(duration: 0.2)) { section = .overview }
                }
                .pipTarget("map")
            }
            .padding(.top, 36)
            .id("empty")
        } else {
            LazyVStack(spacing: 14) {
                ForEach(entries, id: \.id) { yard in
                    let chapter = store.chapters.first(where: { $0.id == yard.chapterID })
                    Button {
                        router.dismissTip()
                        withAnimation(.easeOut(duration: 0.2)) {
                            preview = preview == yard.id ? nil : yard.id
                        }
                    } label: {
                        HStack(spacing: 12) {
                            if !type.isAccessibilitySize {
                                YardThumbnail(yard: yard, path: store.attempt(yard)?.path ?? [])
                                    .frame(width: 68)
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                Text(chapter?.name ?? store.journalLabel(yard))
                                    .font(.subheadline)
                                Text(yard.title)
                                    .font(.system(.headline, design: .serif))
                                Text(store.journalStatus(yard))
                                    .font(.subheadline.weight(.medium))
                                    .monospacedDigit()
                            }
                            .multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                            Image(systemName: preview == yard.id ? "chevron.up" : "chevron.down")
                                .font(.headline)
                                .contentTransition(.symbolEffect(.replace))
                        }
                        .padding(16)
                        .modifier(JournalLeaf(radius: 17))
                    }
                    .journalTipTarget("map", when: entries.first?.id == yard.id)
                    .id(yard.id)

                    if preview == yard.id {
                        YardPreview(level: yard) {
                            withAnimation(.easeOut(duration: 0.18)) { preview = nil }
                        }
                        .transition(.opacity)
                        .id("detail-\(yard.id)")
                    }
                }
            }
        }
    }
}

private struct AtlasStop: View {
    @Environment(TrailStore.self) private var store
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.accessibilityReduceMotion) private var reduced
    let chapter: Chapter
    let current: Bool
    let locked: Bool
    let inspecting: Bool
    let mirrored: Bool

    private var finished: Bool {
        guard let last = store.yard("\(chapter.id)-F2") else { return false }
        return store.win(last) != nil
    }

    private var status: String {
        if locked { return "Locked" }
        if finished { return "Complete" }
        return current ? "Current" : "Open"
    }

    var body: some View {
        let layout = type >= .xxLarge
            ? AnyLayout(VStackLayout(spacing: 10))
            : AnyLayout(HStackLayout(spacing: 9))
        layout {
            if !mirrored { buildings }
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    Image(systemName: locked ? "lock.fill" : finished ? "checkmark.seal.fill" : "location.fill")
                        .rotationEffect(.degrees(!reduced && inspecting ? -12 : 0))
                        .accessibilityHidden(true)
                    Text(status)
                }
                .foregroundStyle(current && !finished ? JournalPaper.spruce : JournalPaper.sienna)
                .font(.subheadline.bold())
                Text(chapter.name)
                    .font(.system(.title3, design: .serif, weight: .bold))
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 5) {
                    ForEach(["XA", "XB", "XF"], id: \.self) { code in
                        let collected = store.yard("\(chapter.id)-\(code)").flatMap { store.win($0) } != nil
                        Image("cltFeather")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 19, height: 19)
                            .saturation(collected ? 1 : 0)
                            .opacity(collected ? 1 : 0.4)
                            .accessibilityLabel(collected ? "Feather collected" : "Feather missing")
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .multilineTextAlignment(.leading)
            if mirrored { buildings }
        }
        .padding(15)
        .modifier(JournalLeaf(radius: 20))
        .overlay {
            if current && !finished {
                RoundedRectangle(cornerRadius: 20).stroke(Color.brass, lineWidth: 3)
                    .shadow(color: Color.brass.opacity(0.8), radius: 6)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var buildings: some View {
        ZStack {
            Circle()
                .fill(Color.midnight)
                .overlay { Circle().stroke(Color.brass, lineWidth: 2) }
            Image("clt" + chapter.buildingA)
                .resizable()
                .scaledToFit()
                .frame(width: 59, height: 58)
                .offset(x: -13, y: -7)
            Image("clt" + chapter.buildingB)
                .resizable()
                .scaledToFit()
                .frame(width: 48, height: 50)
                .offset(x: 19, y: 13)
                .shadow(color: .black, radius: 2)
        }
        .frame(width: 86, height: 86)
        .saturation(locked ? 0.22 : 1)
        .accessibilityHidden(true)
    }
}

nonisolated struct TrailAnchorKey: PreferenceKey {
    static var defaultValue: [String: Anchor<CGRect>] { [:] }

    static func reduce(value: inout [String: Anchor<CGRect>], nextValue: () -> [String: Anchor<CGRect>]) {
        value.merge(nextValue()) { _, newer in newer }
    }
}

extension View {
    func trailAnchor(_ id: String) -> some View {
        anchorPreference(key: TrailAnchorKey.self, value: .bounds) { [id: $0] }
    }
}
