import SwiftUI

struct YardScreen: View {
    let yard: Yard
    let day: String?
    @Environment(TrailRouter.self) private var router
    @Environment(TrailStore.self) private var store
    @Environment(\.scenePhase) private var scene
    @Environment(\.accessibilityReduceMotion) private var quiet

    enum Sheet: Equatable {
        case pause, rules, pausedRules, result
    }

    private struct ResultEvent {
        let id = UUID()
        let won: Bool
        let first: Bool
        let created: Date
    }

    @Binding var sheet: Sheet?
    @State private var event: ResultEvent?
    @State private var displayWin: TrailWin?
    @State private var previewSteps: Int?
    @State private var loaded = false
    @State private var confirmRestart = false
    @State private var isTracing = false
    @State private var warning: Int?
    @State private var warningID = 0
    @State private var rejection: String?
    @State private var previousRejection: String?
    @State private var consecutiveRejections = 0
    @State private var showHint = false
    @State private var marked: Set<Int> = []
    @State private var highlightedRule: Int?
    @State private var lastMove = 0
    @State private var presentResult = false
    @State private var motionReady = false
    @State private var autoTipRequest = 0

    private var chapterName: String {
        store.chapters.first { $0.id == yard.chapterID }?.name ?? yard.title
    }

    private var heading: String {
        if day != nil { return "Daily Trail" }
        if yard.isSide { return "Side Trail" }
        return String(format: "Yard %02d", store.number(yard))
    }

    private var seed: [Int] {
        if let day { return store.dailyPrefix(day) }
        return [yard.start]
    }

    private var attempt: TrailAttempt? {
        if let day { return store.dailyAttempt(day) }
        return store.attempt(yard)
    }

    private var savedWin: TrailWin? {
        if let day { return store.dailyWin(day) }
        return store.win(yard)
    }

    private var attemptNumber: Int {
        if let day { return store.dailyAttempts(day) }
        return store.attempts(yard)
    }

    private var shouldWalkOpening: Bool {
        day != nil && attempt == nil && savedWin == nil && seed.count > 1 && !quiet
    }

    private var path: [Int] {
        if !loaded && shouldWalkOpening { return [yard.start] }
        if let previewSteps { return Array(seed.prefix(previewSteps)) }
        return displayWin?.path ?? attempt?.path ?? seed
    }

    private var failed: Bool { attempt?.failure != nil }
    private var completed: Bool { displayWin != nil }
    private var ended: Bool { failed || completed }
    private var feedbackBlocked: Bool { store.saving || store.saveError != nil }
    private var canUndo: Bool {
        !completed && path.count > seed.count && (!failed || !feedbackBlocked)
    }
    private var canRestart: Bool {
        previewSteps == nil && (completed || attempt?.hasStarted == true) && (!ended || !feedbackBlocked)
    }

    private var canDraw: Bool {
        loaded && !ended && previewSteps == nil && sheet == nil && !confirmRestart && router.top == .yard(yard.id, day)
        && scene == .active && store.saveError == nil
    }

    private var suggested: (cell: Int?, undos: Int) {
        TrailRules.hint(yard: yard, path: path)
    }

    private var focusCells: Set<Int> {
        if let highlightedRule, yard.rules.indices.contains(highlightedRule) {
            return Set(yard.rules[highlightedRule].cells)
        }
        if !marked.isEmpty { return marked }
        if failed {
            if let rule = yard.rules.first(where: { rule in
                guard let due = rule.pendingDeadline(path: path) else { return false }
                return path.count >= due
            }) {
                return Set(rule.cells.filter { !path.contains($0) })
            }
            return Set(BoardGrid(count: yard.size, side: 1).cells.filter {
                !yard.blocked.contains($0) && !path.contains($0)
            })
        }
        return []
    }

    private var goal: String {
        if let rejection { return rejection }
        if completed { return "Trail complete" }
        if let failure = attempt?.failure { return failure }
        if let chick = yard.chick, path.contains(chick.cell), day == nil {
            if savedWin != nil { return "\(chick.name) · Already home" }
            return "\(chick.name) is following you."
        }
        if path.count == seed.count {
            return day == nil ? "Visit each tile once." : "Pip started this trail. Finish it from here."
        }
        if path.count == yard.total - 1 { return "Reach the gate." }
        if let trigger = yard.rules.first(where: { $0.cells.contains(path.last ?? yard.start) }) {
            return TrailRules.tip(for: trigger, path: path)
        }
        if let timing = yard.rules.first(where: { $0.pendingDeadline(path: path) != nil }) {
            return TrailRules.tip(for: timing, path: path)
        }
        if let chick = yard.chick, !path.contains(chick.cell) {
            return "Pick up \(chick.name) on the way."
        }
        return day == nil ? "Leave a way back to the gate." : "Undo stops at the feather."
    }

    var body: some View {
        ZStack {
            YardBackdrop(chapter: yard.chapterID)
                .accessibilityHidden(true)
            stage
                .allowsHitTesting(sheet == nil)
                .accessibilityElement(children: .contain)
                .accessibilityHidden(sheet != nil)
            if let sheet {
                modal(sheet)
                    .transition(quiet ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                    .zIndex(2)
            }
        }
        .foregroundStyle(Color.cream)
        .onAppear(perform: open)
        .onChange(of: sheet) {
            if sheet != .rules && sheet != .pausedRules { highlightedRule = nil }
        }
        .onDisappear {
            previewSteps = nil
            router.dismissTip()
        }
        .onChange(of: scene) { _, phase in
            if phase != .active { resign() }
            else { finishIfReady() }
        }
        .onChange(of: store.saving) { _, writing in
            if !writing { finishIfReady() }
        }
        .onChange(of: store.saveError) { _, error in
            if error == nil { finishIfReady() }
            else { dismissAdvice() }
        }
        .onChange(of: router.tip?.id) { _, newID in
            if newID == nil, !showHint {
                marked.removeAll()
            }
        }
        .task(id: event?.id) { await waitForResult() }
        .task(id: warningID) { await clearRejection() }
        .task(id: autoTipRequest) { await autoGuide() }
        .task(id: loaded) {
            if loaded { await traceDailyOpening() }
        }
        .alert("Restart this yard?", isPresented: $confirmRestart) {
            Button("Cancel", role: .cancel) { TrailFeedback.play(.tap) }
            Button("Restart", role: .destructive, action: restart)
        } message: {
            Text("Only this unfinished trail will be cleared.")
        }
    }

    private var stage: some View {
        let accept: ((Int, Bool) -> Bool)? = canDraw ? { cell, drag in advance(cell, drag) } : nil
        let takeBack: (() -> Void)? = canDraw && canUndo ? { undo() } : nil
        return YardComposition(size: yard.size, expanded: showHint || day != nil) { compact in
            YardHeading(
                title: chapterName,
                number: heading,
                detail: compact ? nil : yard.title,
                paused: ended,
                onBack: leave,
                onPause: pause
            )
            .disabled(ended && feedbackBlocked)
        } ribbon: {
            YardRibbon(yard: yard, path: path) {
                dismissAdvice()
                setSheet(.rules)
            }
            .disabled(previewSteps != nil || (ended && !presentResult))
        } board: {
            YardBoard(
                yard: yard,
                path: path,
                available: ended || previewSteps != nil ? [] : Set(TrailRules.moves(yard: yard, path: path)),
                highlighted: focusCells,
                fixedCount: seed.count,
                warning: warning,
                warningID: warningID,
                emphasizedRule: highlightedRule,
                dragging: isTracing,
                isolateHighlights: showHint || highlightedRule != nil,
                paused: sheet != nil || store.saveError != nil,
                pipWalking: previewSteps != nil || (!loaded && shouldWalkOpening),
                showFinishEffect: completed && !feedbackBlocked,
                onUndo: takeBack,
                onStep: accept
            )
            .opacity(failed ? 0.88 : 1)
            .animation(.easeOut(duration: 0.18), value: failed)
        } footer: {
            YardStatus(
                message: goal, warning: rejection != nil || failed,
                fixedTrail: day != nil,
                advice: showHint ? TrailRules.hintText(yard: yard, path: path) : nil,
                showStep: showStep,
                close: dismissAdvice
            )
            YardControls(
                undos: displayWin?.undoCount ?? attempt?.undoCount ?? 0,
                canUndo: canUndo,
                canRestart: canRestart,
                ended: ended,
                undo: undo,
                middle: hintOrResult,
                restart: requestRestart
            )
            .disabled(previewSteps != nil || (ended && (feedbackBlocked || !presentResult)))
        }
    }

    @ViewBuilder
    private func modal(_ sheet: Sheet) -> some View {
        switch sheet {
        case .rules, .pausedRules:
            RuleBook(
                yard: yard, path: path, day: day,
                selection: $highlightedRule,
                close: {
                    highlightedRule = nil
                    setSheet(sheet == .pausedRules ? .pause : nil)
                }
            )
        case .pause:
            YardPause(
                yard: yard,
                canRestart: canRestart,
                resume: { setSheet(nil) },
                rules: { setSheet(.pausedRules) },
                restart: requestRestart,
                home: { router.home() }
            )
        case .result:
            YardResult(
                yard: yard, day: day,
                failure: attempt?.failure,
                path: path,
                attempt: attemptNumber,
                undos: displayWin?.undoCount ?? attempt?.undoCount ?? 0,
                first: event?.first ?? false,
                undo: undo,
                restart: requestRestart,
                playAgain: restart,
                inspect: {
                    dismissAdvice()
                    setSheet(nil)
                },
                ask: explainFailure,
                replay: {
                    router.dismissTip()
                    router.push(.replay(yard.id, day))
                }
            )
            .disabled(feedbackBlocked)
        }
    }

    private func open() {
        guard !loaded else { return }
        loaded = true
        if failed {
            presentResult = true
            setSheet(.result)
        } else if shouldWalkOpening {
            previewSteps = 1
        } else {
            autoTipRequest += 1
        }
    }

    private func traceDailyOpening() async {
        guard previewSteps != nil, seed.count > 1 else { return }
        for step in 2...seed.count {
            do {
                try await Task.sleep(for: .milliseconds(122))
            } catch { return }
            guard !Task.isCancelled, previewSteps != nil else { return }
            previewSteps = step
        }
        do {
            try await Task.sleep(for: .milliseconds(146))
        } catch { return }
        guard !Task.isCancelled, previewSteps != nil else { return }
        previewSteps = nil
        autoTipRequest += 1
    }

    private func setSheet(_ value: Sheet?) {
        router.dismissTip()
        withAnimation(.easeInOut(duration: quiet ? 0.14 : 0.24)) { sheet = value }
    }

    private func pause() {
        guard !ended else { return }
        previewSteps = nil
        isTracing = false
        dismissAdvice()
        setSheet(.pause)
    }

    private func resign() {
        guard router.top == .yard(yard.id, day) else { return }
        isTracing = false
        previewSteps = nil
        dismissAdvice()
        if !ended {
            confirmRestart = false
            setSheet(.pause)
        }
    }

    private func leave() {
        guard !ended || !feedbackBlocked else { return }
        dismissAdvice()
        isTracing = false
        router.back()
    }

    /// The gesture recognizer feeds cells one at a time, including cells
    /// crossed between successive UIKit touch samples.
    private func advance(_ cell: Int, _ drag: Bool) -> Bool {
        guard canDraw else { return false }
        let firstWin = savedWin == nil
        isTracing = drag
        dismissAdvice()
        if let error = store.step(cell, in: yard, day: day) {
            reject(cell, reason: error)
            return false
        }
        rejection = nil
        warning = nil
        previousRejection = nil
        consecutiveRejections = 0
        lastMove += 1

        // Winning moves replace the attempt with a win inside the store.
        // Keep displaying that path until Play Again starts a fresh board.
        if attempt == nil, let completedTrail = savedWin {
            displayWin = completedTrail
            queueResult(won: true, first: firstWin)
            return false
        }
        if failed {
            queueResult(won: false, first: false)
            return false
        }
        if yard.chick?.cell == cell {
            TrailFeedback.play(.chick)
        } else if yard.rules.contains(where: {
            switch $0.kind {
            case "bell": return $0.cells.prefix(2).contains(cell)
            case "switch", "fork", "latch": return $0.cells.first == cell
            default: return false
            }
        }) {
            TrailFeedback.play(.mechanism)
        } else {
            TrailFeedback.play(.step)
        }
        return true
    }

    private func reject(_ cell: Int, reason: String) {
        rejection = reason
        warning = cell
        warningID += 1
        TrailFeedback.play(.blocked)
        consecutiveRejections = previousRejection == reason ? consecutiveRejections + 1 : 1
        previousRejection = reason
        if consecutiveRejections == 2, store.guideTips {
            router.explain("yard.hint", text: "Ask for a hint whenever you need one.")
        }
    }

    private func clearRejection() async {
        guard rejection != nil else { return }
        do {
            try await Task.sleep(for: .seconds(1.4))
        } catch { return }
        withAnimation(.easeOut(duration: 0.14)) {
            rejection = nil
            warning = nil
        }
    }

    private func queueResult(won: Bool, first: Bool) {
        presentResult = false
        motionReady = false
        event = ResultEvent(won: won, first: first, created: Date())
    }

    private func waitForResult() async {
        guard let event, !presentResult else { return }
        let interval = event.won ? 0.78 : 0.25
        let remaining = max(0, interval - Date().timeIntervalSince(event.created))
        do {
            try await Task.sleep(for: .seconds(remaining))
        } catch { return }
        guard !Task.isCancelled, self.event?.id == event.id else { return }
        motionReady = true
        finishIfReady()
    }

    private func finishIfReady() {
        guard let event, motionReady, !presentResult,
              scene == .active, !feedbackBlocked, router.top == .yard(yard.id, day) else { return }
        let stillValid = event.won ? (displayWin == savedWin && savedWin != nil) : failed
        if !stillValid {
            self.event = nil
            displayWin = nil
            if failed {
                presentResult = true
                setSheet(.result)
            }
            return
        }
        presentResult = true
        TrailFeedback.play(event.won ? .finish : .fail)
        setSheet(.result)
    }

    private func undo() {
        guard canUndo, !feedbackBlocked || !ended else { return }
        isTracing = false
        dismissAdvice()
        event = nil
        motionReady = false
        presentResult = false
        rejection = nil
        warning = nil
        previousRejection = nil
        consecutiveRejections = 0
        store.undo(yard, day: day)
        setSheet(nil)
        TrailFeedback.play(.undo)
    }

    private func requestRestart() {
        guard canRestart else { return }
        dismissAdvice()
        if completed {
            restart()
        } else {
            TrailFeedback.play(.caution)
            confirmRestart = true
        }
    }

    private func restart() {
        guard !feedbackBlocked || !ended else { return }
        dismissAdvice()
        store.restart(yard, day: day)
        isTracing = false
        displayWin = nil
        event = nil
        motionReady = false
        presentResult = false
        warning = nil
        rejection = nil
        previousRejection = nil
        consecutiveRejections = 0
        setSheet(nil)
        TrailFeedback.play(.tap)
    }

    private func hintOrResult() {
        guard !ended else {
            if presentResult { setSheet(.result) }
            return
        }
        guard canDraw else { return }
        dismissAdvice()
        let guidance = TrailRules.guidance(yard: yard, path: path)
        if suggested.undos > 0 {
            if let position = suggested.cell { marked = [position] }
            router.explain("yard.undo", text: guidance.text, secondary: suggested.cell.map { "cell.\($0)" })
            return
        }
        withAnimation(.easeOut(duration: 0.18)) {
            marked = Set(guidance.cells)
            showHint = true
        }
    }

    private func showStep() {
        guard canDraw, let target = suggested.cell else { return }
        dismissAdvice()
        marked = [target]
        router.explain("cell.\(target)", text: TrailRules.stepText(yard: yard, path: path))
    }

    private func explainFailure() {
        guard failed, let position = suggested.cell else { return }
        marked = [position]
        router.explain("result.undo", text: TrailRules.stepText(yard: yard, path: path),
                       secondary: "cell.\(position)")
    }

    private func dismissAdvice() {
        router.dismissTip()
        if showHint || highlightedRule != nil || !marked.isEmpty {
            withAnimation(.easeOut(duration: 0.16)) {
                highlightedRule = nil
                marked = []
                showHint = false
            }
        }
    }

    private func autoGuide() async {
        guard autoTipRequest > 0, store.guideTips else { return }
        do {
            try await Task.sleep(for: .milliseconds(520))
        } catch { return }
        guard !Task.isCancelled, canDraw, lastMove == 0, !showHint, store.guideTips,
              router.tip == nil, rejection == nil, marked.isEmpty else { return }
        if day != nil, !store.hasSeen("daily.boundary") {
            store.markSeen("daily.boundary")
            if let boundary = seed.last {
                router.explain("cell.\(boundary)", text: "I started here. The next step is yours.")
            }
        } else if let newRule = yard.rules.first(where: { !store.hasSeen("board." + $0.kind) }),
                  let tile = newRule.cells.first {
            store.markSeen("board." + newRule.kind)
            let other = newRule.cells.dropFirst().first.map { "cell.\($0)" }
            router.explain("cell.\(tile)", text: TrailRules.tip(for: newRule, path: path), secondary: other)
        }
    }
}
