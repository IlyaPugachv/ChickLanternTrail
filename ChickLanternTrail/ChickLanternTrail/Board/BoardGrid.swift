import SwiftUI

/// The painted tile, centre hit-box, accessible frame and route all share the
/// same pitch. Cell numbers use the catalogue's one-based row / column code.
nonisolated struct BoardGrid {
    let count: Int
    let side: CGFloat

    var pitch: CGFloat { side / CGFloat(count) }

    var cells: [Int] {
        (1...count).flatMap { row in
            (1...count).map { row * 10 + $0 }
        }
    }

    func center(_ cell: Int) -> CGPoint {
        CGPoint(
            x: (CGFloat(cell % 10) - 0.5) * pitch,
            y: (CGFloat(cell / 10) - 0.5) * pitch
        )
    }

    func between(_ start: Int, _ end: Int, fraction: CGFloat = 0.5) -> CGPoint {
        let a = center(start)
        let b = center(end)
        return CGPoint(
            x: a.x + (b.x - a.x) * fraction,
            y: a.y + (b.y - a.y) * fraction
        )
    }

    func rect(_ cell: Int, scale: CGFloat = 1) -> CGRect {
        let point = center(cell)
        let length = pitch * scale
        return CGRect(
            x: point.x - length / 2, y: point.y - length / 2,
            width: length, height: length
        )
    }

    func cell(at point: CGPoint) -> Int? {
        guard point.x >= 0, point.x < side, point.y >= 0, point.y < side else { return nil }
        return (Int(point.y / pitch) + 1) * 10 + Int(point.x / pitch) + 1
    }

    /// Intersect the actual stroke with the central 70% of each tile. A finger
    /// jumping across three rows in one update must still visit each square.
    /// A diagonal grazing a corner is never rounded into a free extra turn.
    func crossed(from a: CGPoint, to b: CGPoint) -> [Int] {
        guard a != b else { return [] }
        var entries = [(cell: Int, time: CGFloat)]()
        for cell in cells {
            let box = rect(cell, scale: 0.70)
            var lo: CGFloat = 0
            var hi: CGFloat = 1
            guard clip(a.x, b.x - a.x, box.minX, box.maxX, &lo, &hi),
                  clip(a.y, b.y - a.y, box.minY, box.maxY, &lo, &hi),
                  hi - lo > 0.0001 else { continue }
            entries.append((cell, lo))
        }
        return entries.sorted { $0.time < $1.time }.map(\.cell)
    }

    private func clip(
        _ start: CGFloat, _ delta: CGFloat, _ low: CGFloat, _ high: CGFloat,
        _ near: inout CGFloat, _ far: inout CGFloat
    ) -> Bool {
        guard abs(delta) > 0.0001 else { return start >= low && start <= high }
        let left = (low - start) / delta
        let right = (high - start) / delta
        near = max(near, min(left, right))
        far = min(far, max(left, right))
        return near <= far
    }
}

struct YardInputLayer: View {
    let grid: BoardGrid
    let current: Int
    let onStep: (Int, Bool) -> Bool
    @GestureState private var touching = false
    @State private var drag: Stroke?

    private struct Stroke {
        var previous: CGPoint
        var position: Int
        var beganOnHen: Bool
        var tracing = false
        var stopped = false
    }

    var body: some View {
        Color.clear
            .contentShape(Rectangle())
            .overlay {
                if let drag, !drag.stopped, !drag.tracing, let cell = grid.cell(at: drag.previous) {
                    RoundedRectangle(cornerRadius: grid.pitch * 0.12)
                        .strokeBorder(.white.opacity(0.9), lineWidth: 2)
                        .frame(width: grid.pitch * 0.91, height: grid.pitch * 0.91)
                        .position(grid.center(cell))
                        .allowsHitTesting(false)
                }
            }
            .highPriorityGesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .updating($touching) { _, flag, _ in flag = true }
                    .onChanged { update($0, ending: false) }
                    .onEnded { update($0, ending: true) }
            )
            .onChange(of: touching) { _, pressed in
                if !pressed { drag = nil }
            }
            .onChange(of: grid.side) { _, _ in
                drag?.stopped = true
            }
            .onChange(of: current) { _, newCell in
                // Undo can also be activated by a second finger or VoiceOver.
                // Its new position isn't part of the current sampled stroke.
                if let position = drag?.position, newCell != position {
                    drag?.stopped = true
                }
            }
            .accessibilityHidden(true)
    }

    private func update(_ input: DragGesture.Value, ending: Bool) {
        guard let origin = grid.cell(at: input.startLocation) else { return }
        var stroke = drag ?? Stroke(
            previous: input.startLocation, position: current,
            beganOnHen: origin == current
        )
        defer { drag = ending ? nil : stroke }
        guard !stroke.stopped else { return }
        let travel = hypot(input.translation.width, input.translation.height)
        if travel > 6 {
            stroke.tracing = true
        }
        if stroke.tracing {
            guard stroke.beganOnHen else {
                stroke.stopped = true
                return
            }
            for next in grid.crossed(from: stroke.previous, to: input.location) {
                guard next != stroke.position else { continue }
                guard onStep(next, true) else {
                    stroke.stopped = true
                    break
                }
                stroke.position = next
            }
        } else if ending, grid.cell(at: input.location) == origin {
            _ = onStep(origin, false)
        }
        if grid.cell(at: input.location) == nil {
            stroke.stopped = true
        }
        // Keep the entire stroke before the threshold for the first central
        // hit-box crossing. This matters when starting near a tile edge.
        if stroke.tracing { stroke.previous = input.location }
    }
}
