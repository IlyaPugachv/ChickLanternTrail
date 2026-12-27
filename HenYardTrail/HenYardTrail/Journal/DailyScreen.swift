import SwiftUI
import Combine
import UIKit

struct LocalDayRefresh: ViewModifier {
    let active: Bool
    let refresh: @MainActor () -> Void
    @State private var midnight: Date?

    func body(content: Content) -> some View {
        content
            .onChange(of: active, initial: true) { update() }
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
                update()
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
                update()
            }
            .task(id: midnight) {
                guard let midnight else { return }
                // System day-change notifications can arrive after the local day has ended.
                while midnight > Date() {
                    do {
                        try await Task.sleep(for: .seconds(midnight.timeIntervalSinceNow))
                    } catch { return }
                }
                guard !Task.isCancelled else { return }
                update()
            }
    }

    private func update() {
        guard active else {
            midnight = nil
            return
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        midnight = calendar.dateInterval(of: .day, for: Date())?.end
        refresh()
    }
}

struct DailyScreen: View {
    @Environment(TrailRouter.self) private var router
    @Environment(TrailStore.self) private var store
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var key = ""
    @State private var seedVisible = false
    @State private var helpRequest = 0
    @State private var replacing: String?
    @State private var pendingDay: String?

    private var active: Bool { router.top == .daily && phase == .active }
    private var prefix: [Int] { store.dailyPrefix(key) }
    private var previous: String? {
        guard let day = store.activeDay, day != key else { return nil }
        return day
    }

    var body: some View {
        ScrollViewReader { reader in
            VStack(spacing: 0) {
                JournalHeading(title: "Daily Trail", icon: "hytFeather", help: { helpRequest += 1 })
                ScrollView {
                    VStack(spacing: 16) {
                        if store.completed == 0 {
                            locked
                        } else {
                            SevenDayStrip(key: key, stamped: store.stamps)
                            if let previous, let yard = store.dailyYard(previous) {
                                unfinished(day: previous, yard: yard)
                            }
                            if let level = store.dailyYard(key) {
                                challenge(level)
                            } else if !key.isEmpty {
                                ProgressView("Opening today’s trail…")
                                    .tint(Color.brass)
                                    .padding(.top, 40)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 30)
                    .animation(.easeOut(duration: 0.18), value: key)
                }
                .scrollIndicators(.hidden)
            }
            .task(id: helpRequest) {
                guard active, helpRequest > 0 else { return }
                withAnimation(.easeOut(duration: reduced ? 0 : 0.18)) {
                    reader.scrollTo("seed", anchor: .center)
                }
                try? await Task.sleep(for: .milliseconds(230))
                guard !Task.isCancelled, active else { return }
                let message = store.completed == 0
                    ? "Complete your first yard to follow my trail."
                    : "I started here. The next step is yours."
                router.explain("daily", text: message)
                if store.completed > 0 { store.markSeen("daily") }
            }
        }
        .frame(maxWidth: 620, maxHeight: .infinity)
        .foregroundStyle(Color.cream)
        .frame(maxWidth: .infinity)
        .background { JournalBinding() }
        .modifier(LocalDayRefresh(active: active, refresh: refresh))
        .onChange(of: active) {
            if !active {
                helpRequest = 0
                pendingDay = nil
            }
        }
        .onChange(of: store.saving) { _, saving in
            guard !saving, active, let pending = pendingDay else { return }
            pendingDay = nil
            if store.saveError == nil && pending == key && store.activeDay == nil {
                play(pending)
            }
        }
        .onChange(of: store.saveError) { _, error in
            if active && error == nil && store.dailyYard(key) == nil { refresh() }
        }
        .task(id: active ? "\(key).\(prefix.count)" : "") {
            guard active, !prefix.isEmpty else { return }
            withAnimation(.easeOut(duration: reduced ? 0.15 : 0.29)) { seedVisible = true }
            if store.guideTips && !store.hasSeen("daily") && store.activeDay == nil {
                helpRequest += 1
            }
        }
        .alert("Replace the previous trail?", isPresented: Binding(
            get: { replacing != nil },
            set: { if !$0 { replacing = nil } }
        ), presenting: replacing) { oldKey in
            Button("Cancel", role: .cancel) { TrailFeedback.play(.tap) }
            Button("Replace", role: .destructive) {
                guard active, key == store.today, store.activeDay == oldKey, !store.saving else {
                    refresh()
                    return
                }
                pendingDay = key
                store.abandonDaily()
                TrailFeedback.play(.tap)
            }
        } message: { oldKey in
            Text("This removes your unfinished path from \(DailyDateTitle.full(oldKey)). Your stamps and completed routes stay saved.")
        }
    }

    private func refresh() {
        guard active else { return }
        if key != store.today {
            seedVisible = false
            key = store.today
            replacing = nil
        }
        if store.completed > 0 { store.prepareToday() }
    }

    private var locked: some View {
        VStack(spacing: 18) {
            Image("hytPip")
                .resizable()
                .scaledToFit()
                .frame(width: 142, height: 142)
                .shadow(color: .black.opacity(0.3), radius: 5, y: 3)
                .accessibilityHidden(true)
            Label("Finish your first yard to unlock Daily Trail.", systemImage: "lock.fill")
                .font(.system(.title3, design: .serif, weight: .semibold))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if let first = store.yards.first {
                TrailButton("Yard 01", icon: "hytPlay") { router.push(.yard(first.id, nil)) }
                    .pipTarget("daily")
                    .id("seed")
            }
        }
        .padding(22)
        .modifier(JournalLeaf())
        .padding(.top, 28)
    }

    private func unfinished(day: String, yard: Yard) -> some View {
        VStack(spacing: 9) {
            Text(DailyDateTitle.full(day))
                .font(.subheadline)
            Text(yard.title)
                .font(.system(.title3, design: .serif, weight: .bold))
            if let session = store.dailyAttempt(day) {
                Text(session.failure ?? "\(session.path.count) of \(yard.total) tiles visited")
                    .font(.callout)
            }
            TrailButton("Finish Previous") { play(day) }
                .disabled(store.saving)
            if store.dailyWin(day) != nil {
                JournalReplayButton(yard: yard, day: day)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(16)
        .background(Color.midnight, in: RoundedRectangle(cornerRadius: 19))
        .overlay {
            RoundedRectangle(cornerRadius: 19).stroke(Color.brass.opacity(0.65))
        }
    }

    private func challenge(_ yard: Yard) -> some View {
        let session = store.dailyAttempt(key)
        let solved = store.dailyWin(key) != nil
        let shown = session?.path ?? prefix
        return VStack(spacing: 13) {
            Text(DailyDateTitle.full(key))
                .font(.subheadline.weight(.medium))
            Text(yard.title)
                .font(.system(.title, design: .serif, weight: .bold))
                .accessibilityAddTraits(.isHeader)
            if solved {
                Label("Stamped", systemImage: "checkmark.seal.fill")
                    .font(.headline)
                    .foregroundStyle(JournalPaper.spruce)
                    .transition(.opacity)
            }
            YardThumbnail(
                yard: yard, path: shown, dailyBoundary: prefix.last, dailyGuide: true,
                showsPip: session == nil
            )
            .frame(maxWidth: 225)
            .opacity(seedVisible ? 1 : 0)
            .scaleEffect(seedVisible || reduced ? 1 : 0.95)
            .id("seed")
            Text("Visited \(shown.count)/\(yard.total)")
                .font(.headline.monospacedDigit())
                .contentTransition(reduced ? .opacity : .numericText())
            VStack(spacing: 4) {
                Text("Pip started this trail. Finish it from here.")
                Text("Undo stops at the feather.")
                    .font(.callout.weight(.medium))
                    .foregroundStyle(JournalPaper.sienna)
            }
            if let failure = session?.failure {
                Text(failure + " Undo is available.")
                    .font(.callout.bold())
            }
            TrailButton(actionLabel, icon: "hytPlay", silent: previous != nil) {
                guard key == store.today else {
                    refresh()
                    return
                }
                if let previous {
                    TrailFeedback.play(.caution)
                    replacing = previous
                } else {
                    play(key)
                }
            }
            .disabled(store.saving || prefix.isEmpty || pendingDay != nil)
            if solved { JournalReplayButton(yard: yard, day: key) }
        }
        .multilineTextAlignment(.center)
        .padding(20)
        .frame(maxWidth: .infinity)
        .modifier(JournalLeaf())
    }

    private var actionLabel: String {
        if let attempt = store.dailyAttempt(key) {
            return attempt.failure == nil ? "Continue" : "Try Again"
        }
        return store.dailyWin(key) == nil ? "Start" : "Play Again"
    }

    private func play(_ day: String) {
        guard active, !store.saving, store.saveError == nil, let level = store.dailyYard(day),
              store.activeDay == nil || store.activeDay == day else { return }
        router.push(.yard(level.id, day))
    }
}

private enum DailyDateTitle {
    static func full(_ key: String) -> String {
        guard let day = TrailDay(key: key) else { return key }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        guard let date = calendar.date(
            byAdding: .day, value: day.ordinal, to: Date(timeIntervalSinceReferenceDate: 0)
        ) else { return key }
        let style = Date.FormatStyle(
            date: .long, time: .omitted, locale: Locale(identifier: "en_US"),
            calendar: calendar, timeZone: .gmt
        )
        return date.formatted(style)
    }
}

private struct SevenDayStrip: View {
    let key: String
    let stamped: Set<String>
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.accessibilityReduceMotion) private var reduced

    private var days: [String] {
        var days = [key]
        while days.count < 7, let first = days.first, let previous = TrailDay(key: first)?.yesterday {
            days.insert(previous, at: 0)
        }
        return days
    }

    var body: some View {
        let layout = type.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 5))
            : AnyLayout(HStackLayout(spacing: 2))
        layout {
            ForEach(days, id: \.self) { date in
                let earned = stamped.contains(date)
                dayCell(for: date, earned: earned)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(DailyDateTitle.full(date))
                    .accessibilityValue(earned ? "Stamped" : "No stamp")
            }
        }
        .padding(.vertical, 9)
        .background(Color.midnight, in: RoundedRectangle(cornerRadius: 18))
    }

    private func dayCell(for date: String, earned: Bool) -> some View {
        let layout = type.isAccessibilitySize
            ? AnyLayout(HStackLayout(spacing: 12))
            : AnyLayout(VStackLayout(spacing: 5))
        return layout {
            Text(type.isAccessibilitySize ? DailyDateTitle.full(date) : String(date.suffix(2)))
                .font(.footnote.weight(.bold).monospacedDigit())
                .foregroundStyle(date == key ? Color.brass : Color.cream)
                .multilineTextAlignment(.center)
            ZStack {
                Circle().stroke(date == key ? Color.brass : Color.cream.opacity(0.55), lineWidth: 1.4)
                if earned {
                    Image("hytFeather")
                        .resizable()
                        .scaledToFit()
                        .padding(3)
                        .transition(reduced ? .opacity : .scale.combined(with: .opacity))
                }
            }
            .frame(width: 29, height: 29)
            .animation(.easeOut(duration: reduced ? 0.14 : 0.3), value: earned)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, type.isAccessibilitySize ? 10 : 0)
    }
}
