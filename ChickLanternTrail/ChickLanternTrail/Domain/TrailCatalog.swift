import Foundation

/// Data shipped in the app target. No level is generated at launch. Validate
/// the board contracts once, before a drawing or rule routine indexes a mark.
nonisolated struct TrailCatalog: Codable, Hashable, Sendable {
    static let version = 1
    static let nodes: Set<String> = [
        "I1", "I2", "I3", "I4",
        "A1", "A2", "A3", "B1", "B2", "B3",
        "F1", "F2", "XA", "XB", "XF"
    ]

    let schema: Int
    let chapters: [Chapter]
    let yards: [Yard]

    var byID: [String: Yard] {
        Dictionary(uniqueKeysWithValues: yards.map { ($0.id, $0) })
    }

    func isValid() -> Bool {
        guard schema == Self.version,
              chapters.count == 6,
              yards.count == Self.nodes.count * chapters.count else {
            return false
        }

        var expected: Set<String> = []
        for (index, chapter) in chapters.enumerated() {
            guard chapter.id == "C\(index + 1)",
                  !chapter.name.isEmpty,
                  !chapter.buildingA.isEmpty,
                  !chapter.buildingB.isEmpty,
                  chapter.buildingA != chapter.buildingB else { return false }
            for node in Self.nodes {
                expected.insert("\(chapter.id)-\(node)")
            }
        }

        var names: Set<String> = []
        for yard in yards {
            guard expected.remove(yard.id) != nil,
                  yard.hasValidLayout,
                  yard.hasValidSolutions else {
                return false
            }
            if let chick = yard.chick, !names.insert(chick.name).inserted {
                return false
            }
        }
        return expected.isEmpty
    }
}

nonisolated private extension Yard {
    var hasValidLayout: Bool {
        guard !title.isEmpty,
              (3...6).contains(size),
              start != gate,
              blocked.count == Set(blocked).count,
              blocked.allSatisfy({ contains($0) }),
              isOpenCell(start),
              isOpenCell(gate),
              total >= 4 else {
            return false
        }
        let rescue = node == "A3" || node == "B3"
        guard rescue == (chick != nil) else { return false }

        var occupied: Set<Int> = [start, gate]
        if let chick {
            guard !chick.name.isEmpty,
                  isOpenCell(chick.cell),
                  occupied.insert(chick.cell).inserted else { return false }
        }
        for rule in rules {
            for cell in rule.cells {
                guard isOpenCell(cell), occupied.insert(cell).inserted else {
                    return false
                }
            }
            guard rule.isValid(total: total) else { return false }
        }
        return true
    }

    /// The app validates the supplied answers only. It never searches the
    /// space of possible routes or depends on a particular answer to win.
    var hasValidSolutions: Bool {
        guard !routes.isEmpty, Set(routes).count == routes.count else { return false }
        for route in routes {
            guard route.count == total - 1,
                  let path = TrailDirection.cells(start: start, route: route),
                  TrailRules.validPath(path, in: self),
                  TrailRules.won(yard: self, path: path) else {
                return false
            }
        }
        return true
    }
}

nonisolated private extension YardRule {
    func isValid(total: Int) -> Bool {
        func adjacent(_ i: Int, _ j: Int) -> Bool {
            TrailDirection(offset: cells[i] - cells[j]) != nil
        }
        func validMark(_ position: Int) -> Bool {
            position > 1 && position < total
        }

        switch kind {
        case "straight", "bend":
            return cells.count == 1 && values.isEmpty

        case "order":
            return (2...3).contains(cells.count) && values.isEmpty

        case "arrow", "sight":
            return cells.count == 2 && values.isEmpty && adjacent(0, 1)

        case "switch", "latch":
            return cells.count == 3 && values.isEmpty && adjacent(1, 2)

        case "fork":
            return cells.count == 5 && values.isEmpty && adjacent(1, 2) && adjacent(3, 4)

        case "bell":
            return cells.count == 4 && values.isEmpty && adjacent(2, 3)

        case "window":
            return cells.count == 1 && values.count == 2
                && validMark(values[0]) && validMark(values[1])
                && values[0] <= values[1]

        case "clock":
            return cells.count == 1 && values.count == 1 && validMark(values[0])

        case "gap":
            return cells.count == 2 && values.count == 1
                && values[0] > 0 && values[0] < total

        default:
            return false
        }
    }
}
