import SwiftUI

struct ProgressScreen: View {
    @Environment(TrailRouter.self) private var router
    @Environment(TrailStore.self) private var store
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var section = JournalFilter.all
    @State private var helpRequest = 0

    private var levels: [Yard] {
        switch section {
        case .playing: store.yards.filter { store.attempt($0) != nil }
        case .completed: store.yards.filter { store.win($0) != nil }
        default: store.yards
        }
    }

    private var chapters: [Chapter] {
        let visible = Set(levels.map(\.chapterID))
        return store.chapters.filter { visible.contains($0.id) }
    }

    private var guideID: String? {
        levels.first(where: { store.win($0) != nil })?.id
    }

    var body: some View {
        ScrollViewReader { reader in
            VStack(spacing: 0) {
                JournalHeading(title: "Progress", icon: "cltFlock", help: { helpRequest += 1 })
                ScrollView {
                    VStack(spacing: 16) {
                        totals
                        JournalTabs(tabs: [.all, .playing, .completed], selection: $section)
                            .journalTipTarget("progress", when: guideID == nil)
                            .id("filters")
                        if levels.isEmpty {
                            empty.transition(.opacity)
                        } else {
                            records.transition(.opacity)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 30)
                }
                .scrollIndicators(.hidden)
            }
            .onAppear {
                if store.guideTips && !store.hasSeen("progress") && guideID != nil {
                    helpRequest += 1
                }
            }
            .task(id: helpRequest) {
                guard helpRequest > 0 else { return }
                let destination = guideID ?? "filters"
                withAnimation(.easeOut(duration: reduced ? 0 : 0.22)) {
                    reader.scrollTo(destination, anchor: .center)
                }
                try? await Task.sleep(for: .milliseconds(285))
                guard !Task.isCancelled, router.top == .progress, destination == (guideID ?? "filters") else { return }
                router.explain("progress", text: guideID == nil
                    ? "Use these tabs to find unfinished and completed yards."
                    : "Open Route Replay to review your latest solution.")
                if guideID != nil { store.markSeen("progress") }
            }
        }
        .foregroundStyle(Color.cream)
        .frame(maxWidth: 650, maxHeight: .infinity)
        .frame(maxWidth: .infinity)
        .background { JournalBinding() }
    }

    private var totals: some View {
        let count = type.isAccessibilitySize ? 1 : 2
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: count)
        return VStack(spacing: 14) {
            LazyVGrid(columns: columns, spacing: 14) {
                JournalMetric(title: "Completed", value: store.completed, total: 90)
                JournalMetric(title: "Story", value: store.storyCount, total: 72)
                JournalMetric(title: "Side Trails", value: store.completed - store.storyCount, total: 18)
                JournalMetric(title: "Days solved", value: store.stamps.count)
            }
            JournalRuleLine()
            Text("Playing a yard again counts as another attempt. Watching a route doesn’t. Undo counts are from your latest win.")
                .font(.footnote.weight(.medium))
                .foregroundStyle(JournalPaper.sienna)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(17)
        .modifier(JournalLeaf())
    }

    private var empty: some View {
        VStack(spacing: 14) {
            Image("cltFeather")
                .resizable()
                .scaledToFit()
                .frame(width: 50, height: 50)
                .accessibilityHidden(true)
            Text(section == .playing ? "No unfinished yards." : "No completed yards yet.")
                .font(.system(.title3, design: .serif, weight: .semibold))
            Text(section == .playing
                 ? "A trail appears here after your first move."
                 : "Finish a yard to save a route you can replay.")
                .font(.callout)
            TrailButton("Show Map", icon: "cltMap") { router.push(.map(nil)) }
        }
        .multilineTextAlignment(.center)
        .padding(.top, 22)
    }

    private var records: some View {
        let visible = levels
        let first = guideID
        return LazyVStack(alignment: .leading, spacing: 12, pinnedViews: [.sectionHeaders]) {
            ForEach(chapters, id: \.id) { chapter in
                let rows = visible.filter { $0.chapterID == chapter.id }
                Section {
                    ForEach(ordered(rows), id: \.id) { level in
                        YardLedgerEntry(level: level, highlighted: first == level.id)
                            .id(level.id)
                    }
                } header: {
                    HStack {
                        Text(chapter.name)
                            .font(.system(.title3, design: .serif, weight: .semibold))
                            .accessibilityAddTraits(.isHeader)
                        Spacer(minLength: 3)
                        Text("\(rows.count)")
                            .font(.headline.monospacedDigit())
                            .foregroundStyle(Color.brass)
                            .accessibilityLabel(rows.count == 1 ? "1 yard shown" : "\(rows.count) yards shown")
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 11)
                    .background(Color.ink)
                }
            }
        }
    }

    private func ordered(_ yards: [Yard]) -> [Yard] {
        let progress = store.progress
        return yards.sorted { lhs, rhs in
            func position(_ level: Yard) -> Int {
                if level.isSide { return 13 }
                let number = progress.displayNumber(for: level)
                return number > 0 ? number : 5
            }
            let left = position(lhs)
            let right = position(rhs)
            return left == right ? lhs.id < rhs.id : left < right
        }
    }
}

private struct YardLedgerEntry: View {
    @Environment(TrailStore.self) private var store
    @Environment(TrailRouter.self) private var router
    @Environment(\.dynamicTypeSize) private var type
    let level: Yard
    let highlighted: Bool

    var body: some View {
        let layout = type >= .xxLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 9))
        layout {
            VStack(alignment: .leading, spacing: 6) {
                Label(store.journalLabel(level), systemImage: badge)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(JournalPaper.sienna)
                Text(level.title)
                    .font(.system(.title3, design: .serif, weight: .bold))
                    .fixedSize(horizontal: false, vertical: true)
                Text(store.journalStatus(level))
                    .font(.callout.bold())
                    .foregroundStyle(JournalPaper.spruce)
                stats
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            if let attempt = store.attempt(level) {
                navigation(attempt)
            } else if store.win(level) != nil {
                replay
            }
        }
        .padding(16)
        .modifier(JournalLeaf(radius: 17))
    }

    private var stats: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Attempts: \(store.attempts(level))")
            if let win = store.win(level) {
                Text("Last win • \(win.undoCount) \(win.undoCount == 1 ? "undo" : "undos")")
            }
        }
        .font(.subheadline.monospacedDigit())
    }

    private var badge: String {
        if store.win(level) != nil { return "checkmark.seal.fill" }
        if store.attempt(level) != nil { return "pause.circle.fill" }
        return store.isOpen(level) ? "circle" : "lock.fill"
    }

    private var replay: some View {
        JournalReplayButton(yard: level, compact: type < .xxLarge)
            .journalTipTarget("progress", when: highlighted)
    }

    private func navigation(_ attempt: TrailAttempt) -> some View {
        let label = attempt.failure == nil ? "Continue" : "Try Again"
        return VStack(alignment: .leading, spacing: 8) {
            Button {
                router.push(.yard(level.id, nil))
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: attempt.failure == nil ? "play.fill" : "arrow.uturn.backward")
                    Text(label)
                        .font(type >= .xxLarge ? .headline : .caption.bold())
                }
                .foregroundStyle(Color.cream)
                .padding(.horizontal, 9)
                .frame(minWidth: 46, minHeight: 46)
                .background(JournalPaper.spruce, in: Capsule())
            }
            .accessibilityLabel("\(label) \(level.title)")
            .disabled(store.saving)
            if store.win(level) != nil { replay }
        }
    }
}
