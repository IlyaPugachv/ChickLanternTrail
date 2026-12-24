import Foundation

/// All decisions use the path as it stands *before* a move. A pressure plate
/// reached on this move can only change a crossing on the next one.
nonisolated enum TrailRules: Sendable {
    static func rejection(yard: Yard, path: [Int], to cell: Int) -> String? {
        guard let current = path.last else { return "Start at the nest." }
        guard current != yard.gate else { return "This trail has ended." }
        if let missed = missedMark(yard: yard, path: path) {
            return missed
        }
        return localRejection(yard: yard, path: path, from: current, to: cell)
    }

    /// Check only a single edge. Looking ahead to another edge here would
    /// turn legitimate losing moves into rejections and break Undo.
    private static func localRejection(
        yard: Yard,
        path: [Int],
        from current: Int,
        to cell: Int
    ) -> String? {
        guard yard.contains(cell) else { return "Stay inside the yard." }
        guard !yard.blocked.contains(cell) else { return "A rock blocks this tile." }
        guard TrailDirection(offset: cell - current) != nil else {
            return "Move one tile at a time."
        }
        guard !path.contains(cell) else { return "Already visited." }

        if path.count >= 2 {
            let from = path[path.count - 2]
            for rule in yard.rules where rule.cells.first == current {
                if let reason = rule.exitRejection(
                    incoming: current - from,
                    outgoing: cell - current
                ) {
                    return reason
                }
            }
        }

        for rule in yard.rules {
            if let reason = rule.crossingRejection(from: current, to: cell, path: path) {
                return reason
            }
        }

        for rule in yard.rules where rule.cells.contains(cell) {
            if let reason = rule.entryRejection(from: current, to: cell, path: path) {
                return reason
            }
        }

        return nil
    }

    static func moves(yard: Yard, path: [Int]) -> [Int] {
        guard let current = path.last,
              current != yard.gate,
              missedMark(yard: yard, path: path) == nil else {
            return []
        }
        return exits(yard: yard, path: path, from: current)
    }

    private static func exits(yard: Yard, path: [Int], from cell: Int) -> [Int] {
        TrailDirection.allCases.compactMap { direction in
            let destination = cell + direction.offset
            let reason = localRejection(
                yard: yard,
                path: path,
                from: cell,
                to: destination
            )
            return reason == nil ? destination : nil
        }
    }

    /// Failure is checked after the accepted step. Reaching the gate wins or
    /// fails immediately, even when a marked tile was due on the same step.
    static func failure(yard: Yard, path: [Int]) -> String? {
        guard let current = path.last else { return nil }
        if current == yard.gate {
            return path.count == yard.total ? nil : "Gate reached too early."
        }
        if let missed = missedMark(yard: yard, path: path) {
            return missed
        }
        if exits(yard: yard, path: path, from: current).isEmpty {
            return "No moves left."
        }
        return nil
    }

    static func won(yard: Yard, path: [Int]) -> Bool {
        path.last == yard.gate && path.count == yard.total
    }

    private static func missedMark(yard: Yard, path: [Int]) -> String? {
        for rule in yard.rules {
            if let due = rule.pendingDeadline(path: path), path.count >= due {
                return "The marked tile was due at \(due)."
            }
        }
        return nil
    }

    /// Use the same legality and terminal checks when restoring an unfinished
    /// attempt. Testing whether the prefix occurs in routes would discard
    /// legal attempts that already require backtracking.
    static func validPath(_ path: [Int], in yard: Yard) -> Bool {
        guard path.first == yard.start, path.count <= yard.total else { return false }
        var prefix = [yard.start]
        for cell in path.dropFirst() {
            if rejection(yard: yard, path: prefix, to: cell) != nil {
                return false
            }
            prefix.append(cell)
        }
        return true
    }
}

nonisolated extension YardRule {
    fileprivate func exitRejection(incoming: Int, outgoing: Int) -> String? {
        switch kind {
        case "straight":
            if outgoing != incoming { return "Keep going straight here." }
        case "bend":
            if abs(outgoing) == abs(incoming) { return "Turn left or right here." }
        default:
            break
        }
        return nil
    }

    fileprivate func crossingRejection(from: Int, to: Int, path: [Int]) -> String? {
        func crosses(_ a: Int, _ b: Int) -> Bool {
            (from == a && to == b) || (from == b && to == a)
        }
        switch kind {
        case "arrow":
            if from == cells[1] && to == cells[0] {
                return "The bridge goes the other way."
            }

        case "switch":
            if crosses(cells[1], cells[2]), !path.contains(cells[0]) {
                return "Step on the drop to lift the gate."
            }

        case "latch":
            if crosses(cells[1], cells[2]), path.contains(cells[0]) {
                return "The timber bar has closed."
            }

        case "fork":
            let flipped = path.contains(cells[0])
            if flipped && crosses(cells[1], cells[2]) {
                return "Crossing I is closed. The tide has turned."
            }
            if !flipped && crosses(cells[3], cells[4]) {
                return "Step on the tide plate to open crossing II."
            }

        case "bell":
            if crosses(cells[2], cells[3]),
               !path.contains(cells[0]) || !path.contains(cells[1]) {
                return "Touch both bells to raise the bar."
            }

        default:
            break
        }
        return nil
    }

    fileprivate func entryRejection(from: Int, to: Int, path: [Int]) -> String? {
        let visit = path.count + 1
        switch kind {
        case "order":
            if let next = cells.firstIndex(where: { !path.contains($0) }),
               cells[next] != to {
                return "Pick up feather \(next + 1) first."
            }

        case "window":
            let first = values[0]
            let last = values[1]
            if !(first...last).contains(visit) {
                return "Bloom opens at \(first)–\(last). This would be tile \(visit)."
            }

        case "clock":
            let due = values[0]
            if visit != due {
                return "The clock needs tile \(due). This would be \(visit)."
            }

        case "gap":
            if let due = pendingDeadline(path: path), visit != due {
                return "Reach the second flag at \(due). This would be \(visit)."
            }

        case "sight":
            if to == cells[1] && from != cells[0] {
                return "Enter the beacon from the lit tile."
            }

        default:
            break
        }
        return nil
    }

    /// A mark is no longer pending once it has been collected. For Twin Peaks
    /// either flag may come first. The stored distance counts edges, not tiles.
    func pendingDeadline(path: [Int]) -> Int? {
        switch kind {
        case "window", "clock":
            return path.contains(cells[0]) ? nil : values.last
        case "gap":
            let visits = cells.compactMap { path.firstIndex(of: $0) }
            guard visits.count == 1, let first = visits.first else { return nil }
            return first + 1 + values[0]
        default:
            return nil
        }
    }
}
