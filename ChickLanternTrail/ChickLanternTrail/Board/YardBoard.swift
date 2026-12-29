import SwiftUI

/// A board has no progression side effects. An optional step handler makes
/// the same surface interactive in a lesson or a live yard. A replay leaves
/// that handler out and only moves its prefix.
struct YardBoard: View {
    let yard: Yard
    let path: [Int]
    let available: Set<Int>
    var chick: Int? = nil
    var highlighted: Set<Int> = []
    var fixedCount: Int = 1
    var warning: Int? = nil
    var warningID: Int = 0
    var emphasizedRule: Int? = nil
    var dragging = false
    var isolateHighlights = false
    var paused = false
    var pipWalking = false
    var showFinishEffect = false
    var scrubbing = false
    var onUndo: (() -> Void)? = nil
    var onStep: ((Int, Bool) -> Bool)? = nil

    @State private var motion = BoardMotion()
    @State private var animating = false
    @State private var inspected: Int?
    @AccessibilityFocusState private var focusedCell: Int?
    @Environment(\.accessibilityReduceMotion) private var quiet
    @Environment(\.scenePhase) private var scene

    private var current: Int { path.last ?? yard.start }
    private var chickStart: Int? { chick ?? yard.chick?.cell }
    private var complete: Bool { path.last == yard.gate && path.count == yard.total }
    private var still: Bool { paused || scrubbing || quiet || scene != .active }

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            let grid = BoardGrid(count: yard.size, side: side)
            ZStack {
                ground(grid)
                movingLayers(grid)
                if isolateHighlights, !highlighted.isEmpty {
                    BoardFocusMask(grid: grid, cells: highlighted)
                        .transition(.opacity)
                }
                surface(grid)
                if let onStep, !paused {
                    YardInputLayer(grid: grid, current: current, onStep: onStep)
                }
            }
            .frame(width: side, height: side)
            .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
        }
        .aspectRatio(1, contentMode: .fit)
        .onChange(of: path, initial: true) { old, new in
            let changingYard = new.first != old.first
            motion = motion.changing(
                to: new, in: yard, dragging: dragging, time: Date(),
                immediate: still || changingYard || old == new
            )
            animating = motion.duration > 0
            if onStep != nil, old != new {
                focusedCell = current
            }
        }
        .onChange(of: still) { _, stop in
            if stop {
                motion = .stationary(path)
                animating = false
            }
        }
        .task(id: motion.start) {
            guard animating else { return }
            do {
                try await Task.sleep(for: .seconds(motion.lifetime))
                guard !Task.isCancelled else { return }
                animating = false
                motion = .stationary(path)
            } catch {}
        }
        .onChange(of: focusedCell) { _, cell in
            inspected = cell.flatMap { target in
                yard.rules.firstIndex { $0.cells.contains(target) }
            }
        }
    }

    private func ground(_ grid: BoardGrid) -> some View {
        let inset = max(3, grid.pitch * 0.045)
        return ZStack {
            RoundedRectangle(cornerRadius: grid.pitch * 0.14)
                .fill(
                    LinearGradient(
                        colors: [Color(red: 0.32, green: 0.19, blue: 0.11), .ink, .midnight],
                        startPoint: .top, endPoint: .bottomTrailing
                    )
                )
                .overlay {
                    RoundedRectangle(cornerRadius: grid.pitch * 0.14)
                        .strokeBorder(Color.brass.opacity(0.78), lineWidth: 1.5)
                }
                .padding(-inset)
                .shadow(color: .black.opacity(0.45), radius: 8, y: 6)
            ForEach(grid.cells, id: \.self) { cell in
                GroundTile(
                    pitch: grid.pitch,
                    blocked: yard.blocked.contains(cell),
                    visited: path.contains(cell)
                )
                .position(grid.center(cell))
            }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private func movingLayers(_ grid: BoardGrid) -> some View {
        let running = animating && !still
        let liveMotion = running ? motion : BoardMotion.stationary(path)
        let bird = chickStart
        let focus = emphasizedRule ?? inspected
        return ZStack {
            TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !running)) { tick in
                let frame = BoardFrame(
                    motion: liveMotion, time: tick.date, grid: grid,
                    showFinishEffect: showFinishEffect
                )
                YardTracks(frame: frame, fixedCount: fixedCount)
                if running {
                    YardSparks(frame: frame, yard: yard)
                }
            }
            YardSigns(rules: yard.rules, path: path, grid: grid, emphasized: focus)
            nestAndGate(grid)
            TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !running)) { tick in
                let frame = BoardFrame(motion: liveMotion, time: tick.date, grid: grid)
                YardActors(frame: frame, chick: bird, pipWalking: pipWalking)
            }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private func nestAndGate(_ grid: BoardGrid) -> some View {
        ZStack {
            Image("cltNest")
                .resizable()
                .scaledToFit()
                .frame(width: grid.pitch * 0.77, height: grid.pitch * 0.69)
                .shadow(color: .black.opacity(0.42), radius: 1.4, y: 1)
                .position(grid.center(yard.start))
            ZStack {
                RoundedRectangle(cornerRadius: 9)
                    .fill(Color.ink.opacity(0.55))
                    .overlay {
                        if complete {
                            RadialGradient(
                                colors: [Color.cream, Color.brass, .clear],
                                center: .center, startRadius: 0, endRadius: grid.pitch * 0.42
                            )
                        }
                    }
                Image("cltGate")
                    .resizable()
                    .scaledToFit()
                    .shadow(color: .black.opacity(0.52), radius: 2, y: 1.5)
                    .rotation3DEffect(
                        .degrees(complete && !quiet ? 74 : 0),
                        axis: (x: 0, y: 1, z: 0), anchor: .leading,
                        perspective: 0.38
                    )
                    .opacity(complete && quiet ? 0.25 : 1)
            }
            .frame(width: grid.pitch * 0.81, height: grid.pitch * 0.81)
            .clipped()
            .animation(.easeInOut(duration: quiet ? 0.14 : 0.33), value: complete)
            .position(grid.center(yard.gate))
        }
    }

    private func surface(_ grid: BoardGrid) -> some View {
        ZStack {
            ForEach(grid.cells, id: \.self) { cell in
                let focus = inspected.map { index in
                    yard.rules.indices.contains(index) && yard.rules[index].cells.contains(cell)
                } ?? false
                let tile = TileFocus(
                    pitch: grid.pitch,
                    available: available.contains(cell),
                    emphasized: highlighted.contains(cell) || focus,
                    warning: warning == cell,
                    warningID: warningID
                )
                .frame(width: grid.pitch, height: grid.pitch)
                .pipTarget("cell.\(cell)")
                .contentShape(Rectangle())
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(accessibleName(cell))
                Group {
                    if let onStep, !paused, available.contains(cell) {
                        tile
                            .accessibilityAddTraits(.isButton)
                            .accessibilityAction { _ = onStep(cell, false) }
                            .accessibilityAction(named: "Move here") { _ = onStep(cell, false) }
                    } else {
                        tile.accessibilityAddTraits(.isStaticText)
                    }
                }
                .accessibilitySortPriority(cell == current ? 3 : available.contains(cell) ? 2 : 1)
                .accessibilityFocused($focusedCell, equals: cell)
                .accessibilityActions {
                    if let onStep, !paused, cell == current {
                        ForEach(available.sorted(), id: \.self) { destination in
                            let direction = RuleMarks.direction(to: destination - cell).capitalized
                            Button("Move \(direction)") { _ = onStep(destination, false) }
                        }
                        if let onUndo { Button("Undo", action: onUndo) }
                    }
                }
                .position(grid.center(cell))
            }
        }
    }

    private func accessibleName(_ cell: Int) -> String {
        var labels = ["Row \(cell / 10), column \(cell % 10)"]
        if yard.blocked.contains(cell) {
            labels.append("rock")
        } else if cell == current {
            labels.append(pipWalking ? "Pip" : "hen")
        } else if let index = path.firstIndex(of: cell) {
            labels.append("visited, tile \(index + 1)")
        } else {
            labels.append("open")
        }
        if cell == yard.gate {
            labels.append("gate")
            let remaining = yard.total - path.count
            if remaining > 1 { labels.append("\(remaining) tiles remain") }
        }
        if cell == yard.start { labels.append("nest") }
        if cell == chickStart && !path.contains(cell) {
            labels.append(yard.chick?.name ?? "chick")
        }
        labels += yard.rules.compactMap { RuleMarks(rule: $0, path: path).description(at: cell) }
        if available.contains(cell) {
            labels.append("move \(RuleMarks.direction(to: cell - current))")
        }
        if highlighted.contains(cell) { labels.append("highlighted") }
        return labels.joined(separator: ", ")
    }
}

/// One hole per marked tile, each inset from the next. With disjoint
/// cutouts adjacent targets never cancel one another under even-odd fill.
private struct BoardFocusMask: View {
    let grid: BoardGrid
    let cells: Set<Int>
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.accessibilityReduceMotion) private var quiet
    @State private var pulse = false

    var body: some View {
        let radius = grid.pitch * 0.11
        let corner = CGSize(width: radius, height: radius)
        let canvas = CGRect(x: 0, y: 0, width: grid.side, height: grid.side)
        ZStack {
            if !opaque {
                Path { mask in
                    mask.addRoundedRect(in: canvas, cornerSize: corner)
                    for cell in cells {
                        mask.addRoundedRect(in: grid.rect(cell, scale: 0.98), cornerSize: corner)
                    }
                }
                .fill(Color.ink.opacity(0.39), style: FillStyle(eoFill: true))
            }
            ForEach(cells.sorted(), id: \.self) { cell in
                RoundedRectangle(cornerRadius: radius)
                    .strokeBorder(Color.brass, lineWidth: pulse ? 4 : 2)
                    .frame(width: grid.pitch, height: grid.pitch)
                    .shadow(color: .brass, radius: pulse ? 8 : 3)
                    .position(grid.center(cell))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear {
            if !quiet {
                withAnimation(.easeInOut(duration: 0.40).repeatCount(4, autoreverses: true)) {
                    pulse = true
                }
            }
        }
    }
}

private struct GroundTile: View {
    let pitch: CGFloat
    let blocked: Bool
    let visited: Bool

    var body: some View {
        ZStack {
            Image("cltTile")
                .resizable()
                .scaledToFit()
                .frame(width: pitch, height: pitch)
                // The painted stone has a transparent rim of about 5% per side.
                .scaleEffect(1.075)
                .brightness(blocked ? -0.29 : visited ? -0.19 : 0)
                .saturation(visited || blocked ? 0.65 : 1)
                .animation(.easeOut(duration: 0.14), value: visited)
            if blocked {
                Image("cltRock")
                    .resizable()
                    .scaledToFit()
                    .frame(width: pitch * 0.86, height: pitch * 0.83)
                    .shadow(color: .black.opacity(0.43), radius: 1.6, y: 2)
            }
        }
    }
}

private struct TileFocus: View {
    let pitch: CGFloat
    let available: Bool
    let emphasized: Bool
    let warning: Bool
    let warningID: Int
    @Environment(\.accessibilityReduceMotion) private var quiet

    var body: some View {
        let rim = RoundedRectangle(cornerRadius: pitch * 0.12)
        let canShake = !quiet && warning
        ZStack {
            if available {
                rim.trim(from: 0.035, to: 0.99)
                    .stroke(Color.ink.opacity(0.78), lineWidth: 2.8)
                    .padding(pitch * 0.075)
                CornerBrackets()
                    .stroke(Color.lagoon, style: StrokeStyle(
                        lineWidth: max(2.4, pitch * 0.053), lineCap: .round, lineJoin: .round
                    ))
                    .padding(pitch * 0.076)
                    .shadow(color: .ink, radius: 1)
            }
            if emphasized {
                rim.strokeBorder(Color.cream, lineWidth: 2.4)
                    .padding(2)
                    .shadow(color: Color.brass, radius: 4)
            }
            if warning {
                rim.strokeBorder(Color.coral, lineWidth: max(3, pitch * 0.069))
                    .padding(1)
                    .shadow(color: .ink, radius: 1.6)
            }
        }
        .animation(.easeInOut(duration: 0.13), value: available)
        .animation(.easeOut(duration: 0.16), value: emphasized)
        .animation(.easeInOut(duration: 0.13), value: warning)
        .keyframeAnimator(initialValue: CGFloat.zero, trigger: warning ? warningID : 0) { view, x in
            view.offset(x: canShake ? x : 0)
        } keyframes: { _ in
            LinearKeyframe(CGFloat(-3), duration: 0.045)
            LinearKeyframe(CGFloat(3), duration: 0.045)
            LinearKeyframe(CGFloat(-2), duration: 0.045)
            LinearKeyframe(CGFloat.zero, duration: 0.045)
        }
    }
}

private struct CornerBrackets: Shape {
    func path(in rect: CGRect) -> Path {
        let offset = rect.width * 0.21
        let arc = offset * 0.4
        var shape = Path()
        for sx: CGFloat in [-1, 1] {
            for sy: CGFloat in [-1, 1] {
                let x = sx < 0 ? rect.minX : rect.maxX
                let y = sy < 0 ? rect.minY : rect.maxY
                shape.move(to: CGPoint(x: x - sx * offset, y: y))
                shape.addLine(to: CGPoint(x: x - sx * arc, y: y))
                shape.addQuadCurve(to: CGPoint(x: x, y: y - sy * arc), control: CGPoint(x: x, y: y))
                shape.addLine(to: CGPoint(x: x, y: y - sy * offset))
            }
        }
        return shape
    }
}
