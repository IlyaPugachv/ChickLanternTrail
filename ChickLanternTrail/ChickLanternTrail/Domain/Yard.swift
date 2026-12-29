import Foundation

nonisolated struct Chapter: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let name: String
    let buildingA: String
    let buildingB: String
}

nonisolated struct YardChick: Codable, Hashable, Sendable {
    let name: String
    let cell: Int
}

nonisolated struct YardRule: Codable, Hashable, Sendable {
    let kind: String
    let cells: [Int]
    let values: [Int]
}

nonisolated struct Yard: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let title: String
    let size: Int
    let start: Int
    let gate: Int
    let blocked: [Int]
    let rules: [YardRule]
    let chick: YardChick?
    let routes: [String]

    var chapterID: String {
        String(id.prefix { $0 != "-" })
    }

    var node: String {
        guard let dash = id.firstIndex(of: "-") else { return "" }
        return String(id[id.index(after: dash)...])
    }

    var isSide: Bool {
        node.hasPrefix("X")
    }

    var total: Int {
        size * size - blocked.count
    }

    func contains(_ cell: Int) -> Bool {
        (1...size).contains(cell / 10) && (1...size).contains(cell % 10)
    }

    func isOpenCell(_ cell: Int) -> Bool {
        contains(cell) && !blocked.contains(cell)
    }
}

/// The same encoding is used by the bundled solution list and by Pip.
/// A saved route uses cell coordinates, so it remains independent of the order
/// of the solutions in the catalogue.
nonisolated enum TrailDirection: Character, CaseIterable, Sendable {
    case up = "U"
    case down = "D"
    case left = "L"
    case right = "R"

    var offset: Int {
        switch self {
        case .up: -10
        case .down: 10
        case .left: -1
        case .right: 1
        }
    }

    init?(offset: Int) {
        switch offset {
        case -10: self = .up
        case 10: self = .down
        case -1: self = .left
        case 1: self = .right
        default: return nil
        }
    }

    static func cells(start: Int, route: String) -> [Int]? {
        var current = start
        var path = [start]
        for letter in route {
            guard let direction = TrailDirection(rawValue: letter) else { return nil }
            current += direction.offset
            path.append(current)
        }
        return path
    }

    static func route(path: [Int]) -> String? {
        var result = ""
        for (start, end) in zip(path, path.dropFirst()) {
            guard let direction = TrailDirection(offset: end - start) else { return nil }
            result.append(direction.rawValue)
        }
        return result
    }
}
