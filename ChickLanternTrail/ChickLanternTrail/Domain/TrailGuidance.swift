import Foundation

extension TrailRules {
    /// With a valid prefix, only suggest moves that still admit a completion.
    /// For an unsolvable prefix the target is the last viable cell, not a
    /// direction to play. A Daily seed is itself a prefix of one solution.
    static func hint(yard: Yard, path: [Int]) -> (cell: Int?, undos: Int) {
        guard let current = path.last,
              let prefix = TrailDirection.route(path: path),
              !won(yard: yard, path: path) else {
            return (nil, 0)
        }

        var longest = 0
        for route in yard.routes {
            if prefix.isEmpty || route.hasPrefix(prefix),
               let letter = route.dropFirst(prefix.count).first,
               let direction = TrailDirection(rawValue: letter) {
                return (current + direction.offset, 0)
            }
            longest = max(longest, route.commonPrefix(with: prefix).count)
        }
        let count = prefix.count - longest
        return count == 0 ? (nil, 0) : (path[longest], count)
    }

    /// The first tier points out a relevant constraint without playing a
    /// move or identifying the next cell of a successful solution.
    static func hintText(yard: Yard, path: [Int]) -> String {
        guidance(yard: yard, path: path).text
    }

    static func guidance(yard: Yard, path: [Int]) -> (text: String, cells: [Int]) {
        if won(yard: yard, path: path) { return ("Trail complete.", [yard.gate]) }
        let advice = hint(yard: yard, path: path)
        if advice.undos > 0 {
            let unit = advice.undos == 1 ? "move" : "moves"
            let message = "Undo \(advice.undos) \(unit) to reopen the route."
            return (message, advice.cell.map { [$0] } ?? [])
        }

        if path.count == yard.total - 1 {
            return ("Every other tile is covered. Head for the gate.", [yard.gate])
        }
        if let rule = yard.rules.first(where: { rule in
            (rule.kind == "straight" || rule.kind == "bend") && rule.cells.first == path.last
        }) {
            return (tip(for: rule, path: path), rule.cells)
        }
        if let nearest = yard.rules.compactMap({ rule -> (YardRule, Int)? in
            guard let due = rule.pendingDeadline(path: path) else { return nil }
            return (rule, due)
        }).min(by: { $0.1 < $1.1 }) {
            return (tip(for: nearest.0, path: path), nearest.0.cells)
        }
        for rule in yard.rules {
            let relevant = rule.helpTargets(path: path)
            if !relevant.isEmpty {
                return (tip(for: rule, path: path), relevant)
            }
        }
        if let current = path.last,
           TrailDirection(offset: current - yard.gate) != nil {
            return ("Save the gate for last. Cover the remaining tiles first.", [yard.gate])
        }
        if let corner = narrowPassage(yard: yard, path: path) {
            return ("This tile has only two free sides. Keep a way in and out.", [corner])
        }
        return ("Leave a way back to the gate.", [yard.gate])
    }

    /// Point to a future bottleneck rather than revealing the immediate
    /// next step on a board without a pending special rule.
    private static func narrowPassage(yard: Yard, path: [Int]) -> Int? {
        guard let current = path.last else { return nil }
        let used = Set(path)
        for row in 1...yard.size {
            for column in 1...yard.size {
                let cell = row * 10 + column
                guard cell != yard.gate, yard.isOpenCell(cell),
                      !used.contains(cell),
                      TrailDirection(offset: cell - current) == nil else { continue }
                let freeSides = TrailDirection.allCases.filter { direction in
                    let neighbor = cell + direction.offset
                    return yard.isOpenCell(neighbor) && !used.contains(neighbor)
                }
                if freeSides.count == 2 { return cell }
            }
        }
        return nil
    }

    static func stepText(yard: Yard, path: [Int]) -> String {
        let suggested = hint(yard: yard, path: path)
        guard suggested.undos == 0, suggested.cell != nil,
              let prefix = TrailDirection.route(path: path) else {
            return hintText(yard: yard, path: path)
        }
        let next = Set(yard.routes.compactMap { route -> Character? in
            guard prefix.isEmpty || route.hasPrefix(prefix) else { return nil }
            return route.dropFirst(prefix.count).first
        })
        return next.count > 1 ? "One way forward." : "Try this tile."
    }

    static func tip(for rule: YardRule, path: [Int]) -> String {
        let cells = rule.cells
        switch rule.kind {
        case "straight":
            return "Keep going straight here."
        case "order":
            if let index = cells.firstIndex(where: { !path.contains($0) }) {
                return "Pick up the feathers in order. Number \(index + 1) is next."
            }
            return "All feathers collected in order."
        case "switch":
            if path.contains(cells[0]) { return "The sluice is open." }
            return "Step on the drop to lift the gate."
        case "arrow":
            return "Cross the bridge with the arrow."
        case "window":
            return "Visit the flower between tiles \(rule.values[0]) and \(rule.values[1])."
        case "bend":
            return "Turn left or right here."
        case "gap":
            if cells.allSatisfy({ path.contains($0) }) {
                return "Both flags reached \(rule.values[0]) steps apart."
            }
            if let due = rule.pendingDeadline(path: path) {
                let left = due - path.count
                if left <= 0 { return "The second flag was due at \(due)." }
                let unit = left == 1 ? "move" : "moves"
                return "Reach the other flag in exactly \(left) \(unit)."
            }
            return "Reach the flags \(rule.values[0]) moves apart, in either order."
        case "latch":
            if path.contains(cells[0]) { return "The timber bar is down." }
            return "This plate shuts the timber bar."
        case "fork":
            if path.contains(cells[0]) { return "Crossing II is open. Crossing I is closed." }
            return "The tide closes I and opens II."
        case "sight":
            return "Enter the beacon from the lit tile."
        case "clock":
            return "Reach the clock on tile \(rule.values[0])."
        case "bell":
            if path.contains(cells[0]) && path.contains(cells[1]) {
                return "Both bells are ringing. The bar is open."
            }
            return "Touch both bells to raise the bar."
        default:
            return "Visit every open tile once. Reach the gate last."
        }
    }
}

extension YardRule {
    fileprivate func helpTargets(path: [Int]) -> [Int] {
        // A bypassed crossing can't be used once one of its endpoints is
        // behind the hen. Avoid suggesting a detour toward a spent switch.
        func reachable(_ cell: Int) -> Bool {
            cell == path.last || !path.contains(cell)
        }
        switch kind {
        case "order":
            guard let next = cells.first(where: { !path.contains($0) }) else { return [] }
            return [next]
        case "arrow", "sight":
            return reachable(cells[0]) && !path.contains(cells[1]) ? cells : []
        case "switch", "latch", "bell":
            if kind == "latch" && path.contains(cells[0]) { return [] }
            return cells.suffix(2).allSatisfy(reachable) ? cells : []
        case "fork":
            if path.contains(cells[0]) {
                let second = cells.suffix(2)
                return second.allSatisfy(reachable) ? Array(second) : []
            }
            return cells
        default:
            return cells.filter { !path.contains($0) }
        }
    }

    var title: String {
        switch kind {
        case "straight": "Rails"
        case "order": "Feathers"
        case "switch": "Sluice"
        case "arrow": "One Way"
        case "window": "Bloom"
        case "bend": "Wind Vane"
        case "gap": "Twin Peaks"
        case "latch": "Timber Bar"
        case "fork": "Tide Shift"
        case "sight": "Beacon"
        case "clock": "Chime"
        case "bell": "Twin Bells"
        default: "Trail"
        }
    }
}
