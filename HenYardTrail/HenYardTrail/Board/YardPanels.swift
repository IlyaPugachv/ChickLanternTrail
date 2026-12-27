import SwiftUI

/// The panel keeps the board in place. A low target can move the action
/// panel to the top without moving the board under the player's finger.
private struct YardPanel<Content: View>: View {
    @Environment(TrailRouter.self) private var router
    var top = false
    var centered = false
    var prominent = false
    @ViewBuilder var content: () -> Content

    var body: some View {
        GeometryReader { proxy in
            let topSpace = max(0, proxy.size.height - 20)
            let height = topSpace * (centered ? 0.96 : prominent ? 0.61 : 0.48)
            let width = min(500, max(1, proxy.size.width - 24))
            ZStack(alignment: centered ? .center : top ? .top : .bottom) {
                Color.black.opacity(centered ? 0.56 : 0.17)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                ViewThatFits(in: .vertical) {
                    panelBody.fixedSize(horizontal: false, vertical: true)
                    ScrollView {
                        panelBody
                    }
                    .scrollBounceBehavior(.basedOnSize)
                }
                .frame(width: width)
                .frame(maxHeight: height, alignment: centered ? .center : top ? .top : .bottom)
                .padding(.vertical, 10)
            }
        }
        .accessibilityElement(children: .contain)
        // Pip is drawn above the sheet, outside its accessibility subtree.
        .accessibilityAddTraits(router.tip == nil ? .isModal : [])
    }

    private var panelBody: some View {
        VStack(spacing: 10, content: content)
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity)
            .nightPanel()
            .padding(1)
    }
}

struct YardPause: View {
    let yard: Yard
    let canRestart: Bool
    let resume: () -> Void
    let rules: () -> Void
    let restart: () -> Void
    let home: () -> Void
    @Environment(TrailRouter.self) private var router

    var body: some View {
        YardPanel(centered: true) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Paused")
                        .font(.system(.title, design: .serif, weight: .semibold))
                        .accessibilityAddTraits(.isHeader)
                    Text(yard.title)
                        .font(.subheadline)
                        .foregroundStyle(Color.brass)
                }
                Spacer()
                BoardIconButton(symbol: "questionmark", label: "Ask Pip") {
                    router.explain("pause.sound", text: "Sounds and haptics work separately.",
                                   secondary: "pause.haptics")
                }
            }
            Divider().overlay(Color.brass.opacity(0.35))
            FeedbackSwitches(context: "pause")
            Divider().overlay(Color.brass.opacity(0.35))
            TrailButton("Resume", icon: "hytPlay", action: resume)
            PanelFlow {
                Button(action: rules) {
                    Label("Rules", systemImage: "book.closed")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                Button(action: restart) {
                    Label("Restart", systemImage: "arrow.clockwise")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(TrailPressStyle(silent: true))
                .disabled(!canRestart)
            }
            Button(action: home) {
                Label("Return Home", systemImage: "house")
                    .foregroundStyle(Color.brass)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
        }
    }
}

private struct PanelFlow<Content: View>: View {
    @ViewBuilder var content: () -> Content
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        Group {
            if type.isAccessibilitySize {
                VStack(spacing: 0, content: content)
            } else {
                HStack(spacing: 8, content: content)
            }
        }
        .font(.callout.weight(.semibold))
        .multilineTextAlignment(.center)
    }
}

struct RuleBook: View {
    let yard: Yard
    let path: [Int]
    let day: String?
    @Binding var selection: Int?
    let close: () -> Void
    @Environment(TrailRouter.self) private var router
    @Environment(\.accessibilityReduceMotion) private var quiet

    private var above: Bool {
        guard let selection, yard.rules.indices.contains(selection) else { return false }
        let rows = yard.rules[selection].cells.map { $0 / 10 }
        return rows.reduce(0, +) * 2 > (yard.size + 1) * rows.count
    }

    var body: some View {
        YardPanel(top: above) {
            HStack {
                Text("Rules")
                    .font(.system(.title2, design: .serif, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                BoardIconButton(symbol: "xmark", label: "Close", action: close)
            }
            Text("Move one tile up, down, left or right. Tap or drag from the hen. Visit every open tile once. Enter the gate last.")
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            if let chick = yard.chick {
                Text("Pick up \(chick.name) and reach the gate together.")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .foregroundStyle(Color.brass)
            }
            if day != nil {
                Label("Pip started this trail. Undo stops at the feather.", systemImage: "lock")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .foregroundStyle(Color.lagoon)
            } else {
                Label("You can undo any move, even after getting stuck.", systemImage: "arrow.uturn.left")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .font(.subheadline)
            }
            ForEach(yard.rules.indices, id: \.self) { i in
                ruleRow(i)
            }
        }
        .animation(.easeInOut(duration: quiet ? 0.14 : 0.27), value: above)
    }

    private func ruleRow(_ i: Int) -> some View {
        let rule = yard.rules[i]
        let active = selection == i
        let signs = RuleMarks(rule: rule, path: path)
        return Button {
            withAnimation(.easeOut(duration: 0.16)) {
                selection = active ? nil : i
            }
            if !active, let first = rule.cells.first {
                let secondary = rule.cells.dropFirst().first.map { "cell.\($0)" }
                router.explain("cell.\(first)", text: TrailRules.tip(for: rule, path: path), secondary: secondary)
            } else {
                router.dismissTip()
            }
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: signs.symbol)
                    .font(.title3.bold())
                    .foregroundStyle(Color.brass)
                    .frame(width: 26, height: 28)
                VStack(alignment: .leading, spacing: 4) {
                    Text(rule.title)
                        .font(.headline)
                    Text(TrailRules.tip(for: rule, path: path))
                        .font(.subheadline)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: active ? "eye.fill" : "eye")
                    .font(.subheadline.bold())
                    .foregroundStyle(active ? Color.lagoon : Color.cream)
            }
            .fixedSize(horizontal: false, vertical: true)
            .multilineTextAlignment(.leading)
            .padding(10)
            .background((active ? Color.lagoon : Color.cream).opacity(0.09),
                        in: RoundedRectangle(cornerRadius: 12))
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(active ? Color.lagoon : Color.clear)
            }
        }
        .accessibilityHint("Highlight on the board")
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

struct YardResult: View {
    let yard: Yard
    let day: String?
    let failure: String?
    let path: [Int]
    let attempt: Int
    let undos: Int
    let first: Bool
    let undo: () -> Void
    let restart: () -> Void
    let playAgain: () -> Void
    let inspect: () -> Void
    let ask: () -> Void
    let replay: () -> Void
    @Environment(TrailStore.self) private var store
    @Environment(TrailRouter.self) private var router
    @Environment(\.accessibilityReduceMotion) private var quiet
    @AccessibilityFocusState private var resultFocus: Bool
    @State private var arrived = false

    private var failed: Bool { failure != nil }
    private var suggested: (cell: Int?, undos: Int) { TrailRules.hint(yard: yard, path: path) }

    private var nextAction: String {
        if day != nil { return "Back to Daily" }
        if !first { return "Return Home" }
        if store.completed == 90 { return "View Flock" }
        if yard.isSide { return "Map" }
        if yard.id == "C6-F2" { return "See the Sunrise" }
        if yard.node == "F2" { return "Next Chapter" }
        if store.needsRepair { return "Repair" }
        return "Next Yard"
    }

    private var winLine: String {
        if day != nil { return first ? "Trail stamped." : "Already stamped." }
        if !first { return yard.chick == nil ? "Latest route saved." : "Already home." }
        if store.completed == 90 { return "All 90 yards complete" }
        if yard.isSide { return "An engraved feather for your flock." }
        if let chick = yard.chick { return "\(chick.name) is home." }
        if yard.node == "I4" { return "Choose your first repair." }
        if yard.id == "C6-F2" { return "All twelve chicks are home." }
        if yard.node == "F2" { return "A new chapter and side trail are open." }
        if let next = store.nextYard { return "\(next.title) is open." }
        return "Trail saved."
    }

    private var panelAbove: Bool {
        let cell = failed ? (suggested.cell ?? path.last) : path.last
        return (cell ?? yard.gate) / 10 > yard.size / 2
    }

    var body: some View {
        YardPanel(top: panelAbove, prominent: true) {
            resultHeader
            if failed {
                failureControls
            } else {
                completionControls
            }
        }
        .onAppear {
            resultFocus = true
            withAnimation(.easeOut(duration: quiet ? 0.15 : 0.42)) { arrived = true }
        }
        .task {
            guard failed, store.guideTips, !store.hasSeen("board.firstUndo") else { return }
            do {
                try await Task.sleep(for: .milliseconds(445))
            } catch { return }
            guard !Task.isCancelled, router.tip == nil, router.top == .yard(yard.id, day) else { return }
            store.markSeen("board.firstUndo")
            router.explain("result.undo", text: "Back up one step and try another turn.")
        }
    }

    private var resultHeader: some View {
        VStack(spacing: 5) {
            HStack(alignment: .center, spacing: 10) {
                if day == nil, first, !failed, yard.chick != nil || yard.isSide {
                    Image(yard.chick != nil ? "hytChick" : "hytFeather")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 50, height: 50)
                        .scaleEffect(arrived || quiet ? 1 : 0.7)
                        .offset(x: arrived || quiet ? 0 : -14)
                        .opacity(arrived ? 1 : 0.02)
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(failure ?? "Trail complete")
                        .font(.system(.title2, design: .serif, weight: .bold))
                        .foregroundStyle(failed ? Color.coral : Color.cream)
                        .accessibilityAddTraits(.isHeader)
                    Text(failed ? TrailRules.stepText(yard: yard, path: path) : winLine)
                        .font(.callout)
                        .foregroundStyle(failed ? Color.cream : Color.brass)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                BoardIconButton(symbol: "xmark", label: "Back to Yard", action: inspect)
            }
            .accessibilityElement(children: .contain)
            .accessibilityFocused($resultFocus)
            Text("Visited \(path.count)/\(yard.total)  ·  Attempt \(attempt)  ·  Undo \(undos)")
                .font(.subheadline.weight(.medium))
                .monospacedDigit()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func panelButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .frame(maxWidth: .infinity, minHeight: 44)
        }
    }

    @ViewBuilder
    private var failureControls: some View {
        TrailButton("Undo", icon: "hytUndo", silent: true, action: undo)
            .pipTarget("result.undo")
        PanelFlow {
            panelButton("Ask Pip", action: ask)
            panelButton("Restart", action: restart)
                .buttonStyle(TrailPressStyle(silent: true))
            panelButton(day == nil ? "Map" : "Back to Daily") {
                if day == nil { openMap(yard.chapterID) }
                else { router.back() }
            }
        }
        Button(action: inspect) {
            Text("Back to Yard")
                .foregroundStyle(Color.brass)
                .frame(minHeight: 44)
        }
    }

    @ViewBuilder
    private var completionControls: some View {
        TrailButton(nextAction, icon: "hytPlay", action: continueFromResult)
        PanelFlow {
            panelButton("Route Replay", action: replay)
            panelButton("Play Again", action: playAgain)
                .buttonStyle(TrailPressStyle(silent: true))
        }
        PanelFlow {
            panelButton("Back to Yard", action: inspect)
            if nextAction != "Return Home" {
                panelButton("Return Home") { router.home() }
            }
        }
        .foregroundStyle(Color.brass)
    }

    private func continueFromResult() {
        guard !store.saving, store.saveError == nil else { return }
        if day != nil {
            router.back()
        } else if !first {
            router.home()
        } else if store.completed == 90 {
            router.home(to: .flock)
        } else if yard.isSide {
            openMap(yard.chapterID)
        } else if yard.id == "C6-F2" {
            router.home(to: .sunrise)
        } else if yard.node == "F2" {
            router.home(to: .map(store.currentChapter?.id))
        } else if store.needsRepair {
            router.home(to: .repair)
        } else if let next = store.nextYard {
            router.replace(.yard(next.id, nil))
        } else {
            router.home()
        }
    }

    private func openMap(_ chapter: String) {
        if router.pages.dropLast().last?.route == .map(chapter) {
            router.back()
        } else {
            router.home(to: .map(chapter))
        }
    }
}
