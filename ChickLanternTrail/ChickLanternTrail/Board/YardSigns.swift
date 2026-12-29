import SwiftUI

/// A mechanism can affect a whole tile, a seam between two tiles, or both.
/// Only these drawing instructions use the current visit count. Movement
/// legality stays in TrailRules.
struct YardSigns: View {
    let rules: [YardRule]
    let path: [Int]
    let grid: BoardGrid
    var emphasized: Int?
    @Environment(\.accessibilityReduceMotion) private var quiet

    var body: some View {
        ZStack {
            ForEach(rules.indices, id: \.self) { index in
                let rule = rules[index]
                let marks = RuleMarks(rule: rule, path: path)
                ZStack {
                    ForEach(marks.plates, id: \.self) { tile in
                        YardPlate(marks: marks, cell: tile, pitch: grid.pitch)
                            .position(grid.center(tile))
                    }
                    ForEach(marks.crossings) { crossing in
                        PassageMark(crossing: crossing, pitch: grid.pitch)
                            .position(grid.between(crossing.from, crossing.to))
                    }
                    if rule.kind == "sight", rule.cells.count >= 2 {
                        LitApproach(grid: grid, from: rule.cells[0], to: rule.cells[1])
                    }
                }
                .opacity(emphasized == nil || emphasized == index ? 1 : 0.54)
            }
        }
        .animation(.easeOut(duration: quiet ? 0.12 : 0.18), value: path)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct RuleMarks {
    let rule: YardRule
    let path: [Int]

    struct Crossing: Identifiable {
        let from: Int
        let to: Int
        let isOpen: Bool
        let symbol: String
        var caption: String? = nil
        var id: Int { from * 100 + to }

        var angle: Angle {
            switch to - from {
            case -10: .degrees(-90)
            case 10: .degrees(90)
            case -1: .degrees(180)
            default: .zero
            }
        }
    }

    var plates: [Int] {
        switch rule.kind {
        case "arrow": []
        case "sight": Array(rule.cells.suffix(1))
        case "switch", "latch", "fork": Array(rule.cells.prefix(1))
        case "bell": Array(rule.cells.prefix(2))
        default: rule.cells
        }
    }

    var crossings: [Crossing] {
        let c = rule.cells
        guard let first = c.first else { return [] }
        let pressed = path.contains(first)
        switch rule.kind {
        case "arrow" where c.count == 2:
            return [Crossing(from: c[0], to: c[1], isOpen: true, symbol: "arrow.right")]
        case "switch" where c.count == 3:
            return [Crossing(from: c[1], to: c[2], isOpen: pressed, symbol: "drop.fill")]
        case "latch" where c.count == 3:
            return [Crossing(from: c[1], to: c[2], isOpen: !pressed, symbol: "line.diagonal")]
        case "fork" where c.count == 5:
            return [
                Crossing(from: c[1], to: c[2], isOpen: !pressed, symbol: "water.waves", caption: "I"),
                Crossing(from: c[3], to: c[4], isOpen: pressed, symbol: "water.waves", caption: "II")
            ]
        case "bell" where c.count == 4:
            let collected = c.prefix(2).filter { path.contains($0) }.count
            return [
                Crossing(from: c[2], to: c[3], isOpen: collected == 2,
                         symbol: "bell.fill", caption: "\(collected)/2")
            ]
        default:
            return []
        }
    }

    var gapRemaining: Int {
        let total = rule.values.first ?? 0
        guard let start = path.firstIndex(where: { rule.cells.contains($0) }) else { return total }
        return max(0, total - (path.count - start - 1))
    }

    var counterText: String? {
        switch rule.kind {
        case "window" where rule.values.count > 1:
            "\(rule.values[0])–\(rule.values[1])"
        case "clock":
            rule.values.first.map(String.init)
        case "gap":
            "\(gapRemaining)"
        case "order":
            "\(plates.filter { path.contains($0) }.count)/\(plates.count)"
        case "bell":
            crossings.first?.caption
        case "fork":
            crossings.first?.isOpen == true ? "I" : "II"
        default:
            nil
        }
    }

    var symbol: String {
        switch rule.kind {
        case "straight": "arrow.up.and.down"
        case "order": "leaf.fill"
        case "switch": "drop.fill"
        case "arrow": "arrow.right"
        case "window": "camera.macro"
        case "bend": "arrow.turn.up.right"
        case "gap": "flag.fill"
        case "latch": "line.diagonal"
        case "fork": "arrow.triangle.branch"
        case "sight": "scope"
        case "clock": "clock.fill"
        case "bell": "bell.fill"
        default: "circle.fill"
        }
    }

    func entranceAngle(at cell: Int) -> Angle {
        guard let index = path.firstIndex(of: cell), index > 0 else { return .zero }
        switch cell - path[index - 1] {
        case -1: return .degrees(-90)
        case 1: return .degrees(90)
        case 10: return .degrees(180)
        default: return .zero
        }
    }

    func description(at cell: Int) -> String? {
        if let seam = crossings.first(where: { $0.from == cell || $0.to == cell }) {
            let neighbor = seam.from == cell ? seam.to : seam.from
            let side = Self.direction(to: neighbor - cell)
            if rule.kind == "arrow" {
                let allowed = Self.direction(to: seam.to - seam.from)
                return "One-way bridge on the \(side), travel \(allowed)"
            }
            return "\(rule.title) on the \(side), \(seam.isOpen ? "open" : "closed")"
        }
        guard rule.cells.contains(cell) else { return nil }
        switch rule.kind {
        case "order":
            let n = 1 + (rule.cells.firstIndex(of: cell) ?? 0)
            return "Feather \(n) of \(rule.cells.count)"
        case "sight" where rule.cells.count == 2:
            let side = Self.direction(to: rule.cells[1] - rule.cells[0])
            return rule.cells.first == cell ? "Lit tile, move \(side) to reach the beacon"
                                            : "Beacon, enter by moving \(side)"
        default:
            return TrailRules.tip(for: rule, path: path)
        }
    }

    static func direction(to offset: Int) -> String {
        switch offset {
        case -10: "up"
        case 10: "down"
        case -1: "left"
        default: "right"
        }
    }
}

private struct YardPlate: View {
    let marks: RuleMarks
    let cell: Int
    let pitch: CGFloat
    @Environment(\.accessibilityReduceMotion) private var quiet

    private var size: CGFloat { pitch * 0.55 }
    private var activated: Bool { marks.path.contains(cell) }
    private var hasHen: Bool { marks.path.last == cell }

    private var nextFeather: Bool {
        marks.rule.kind == "order" && marks.plates.first(where: { !marks.path.contains($0) }) == cell
    }

    var body: some View {
        ZStack {
            switch marks.rule.kind {
            case "straight":
                rails
            case "bend":
                vane
            case "order":
                feather
            case "clock":
                clock
            case "gap":
                flag
            default:
                pressurePlate
            }
        }
        .frame(width: size, height: size)
        .opacity(activated && !hasHen ? 0.58 : 1)
        .offset(y: quiet ? 0 : activated ? 2 : nextFeather ? -2 : 0)
        .shadow(color: Color.black.opacity(activated ? 0.15 : 0.42), radius: 1.4, y: activated ? 0 : 1.4)
    }

    private var rails: some View {
        HStack(spacing: size * 0.34) {
            ForEach(0..<2, id: \.self) { _ in
                Capsule()
                    .fill(Color.ink)
                    .frame(width: size * 0.12, height: size * 1.21)
                    .overlay {
                        Capsule().fill(Color.brass).padding(1)
                    }
            }
        }
        .rotationEffect(marks.entranceAngle(at: cell))
    }

    private var vane: some View {
        ZStack {
            ForEach([false, true], id: \.self) { reflected in
                Image(systemName: "arrow.turn.up.right")
                    .font(.system(size: size * 0.62, weight: .heavy))
                    .foregroundStyle(Color.ink)
                    .scaleEffect(x: reflected ? -1 : 1)
                    .offset(x: (reflected ? -1 : 1) * size * 0.23)
            }
        }
        .rotationEffect(marks.entranceAngle(at: cell))
    }

    private var face: some View {
        Circle()
            .fill(LinearGradient(colors: [.midnight, .ink], startPoint: .top, endPoint: .bottom))
            .overlay {
                Circle().strokeBorder(activated ? Color.lagoon : Color.brass, lineWidth: max(1, size * 0.065))
            }
    }

    private var feather: some View {
        ZStack {
            face
            Image("cltFeather")
                .resizable()
                .scaledToFit()
                .frame(width: size * 0.78)
            if nextFeather {
                Circle()
                    .stroke(Color.cream, lineWidth: 1.5)
                    .padding(-2)
            }
            if let index = marks.plates.firstIndex(of: cell) {
                Text("\(index + 1)")
                    .font(.system(size: size * 0.48, weight: .black, design: .rounded))
                    .foregroundStyle(Color.ink)
                    .frame(width: size * 0.62, height: size * 0.62)
                    .background(Color.cream, in: Circle())
                    .offset(x: size * 0.32, y: size * 0.28)
            }
        }
    }

    private var clock: some View {
        ZStack {
            face
            Circle()
                .stroke(Color.brass, style: StrokeStyle(lineWidth: size * 0.07, dash: [1, size * 0.17]))
                .padding(size * 0.10)
            Text(marks.counterText ?? "")
                .foregroundStyle(Color.cream)
                .font(.system(size: size * 0.43, weight: .heavy, design: .rounded))
                .monospacedDigit()
        }
    }

    private var flag: some View {
        ZStack {
            face
            Image(systemName: "flag.fill")
                .font(.system(size: size * 0.56, weight: .bold))
                .foregroundStyle(Color.brass)
            if !activated {
                Text("\(marks.gapRemaining)")
                    .font(.system(size: size * 0.39, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Color.ink)
                    .padding(.horizontal, 4)
                    .background(Color.cream, in: Capsule())
                    .offset(x: size * 0.4, y: size * 0.34)
            }
        }
    }

    private var pressurePlate: some View {
        ZStack {
            face
            Image(systemName: marks.symbol)
                .font(.system(size: size * 0.55, weight: .bold))
                .foregroundStyle(activated ? Color.lagoon : Color.brass)
            if activated, !quiet {
                Circle()
                    .stroke(Color.lagoon, lineWidth: 2)
                    .transition(.scale(scale: 0.5).combined(with: .opacity))
            }
        }
    }
}

private struct PassageMark: View {
    let crossing: RuleMarks.Crossing
    let pitch: CGFloat
    @Environment(\.accessibilityReduceMotion) private var quiet

    var body: some View {
        ZStack {
            if crossing.symbol == "arrow.right" {
                Image(systemName: "arrow.right")
                    .font(.system(size: pitch * 0.30, weight: .heavy))
                    .foregroundStyle(Color.cream)
                    .frame(width: pitch * 0.48, height: pitch * 0.35)
                    .background(Color.ink, in: Capsule())
                    .overlay { Capsule().strokeBorder(Color.brass, lineWidth: 1) }
                    .rotationEffect(crossing.angle)
            } else {
                crossbar.rotationEffect(crossing.angle)
                seal
                    .offset(
                        x: abs(crossing.from - crossing.to) == 10 ? -pitch * 0.32 : 0,
                        y: abs(crossing.from - crossing.to) == 1 ? -pitch * 0.32 : 0
                    )
            }
        }
        .shadow(color: .black.opacity(0.6), radius: 1, y: 1)
    }

    private var crossbar: some View {
        ZStack {
            ForEach([-1, 1], id: \.self) { end in
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.ink)
                    .frame(width: pitch * 0.19, height: pitch * 0.16)
                    .overlay {
                        Circle()
                            .fill(crossing.isOpen ? Color.lagoon : Color.brass)
                            .frame(width: pitch * 0.07)
                    }
                    .offset(y: CGFloat(end) * pitch * 0.34)
            }
            Capsule()
                .fill(LinearGradient(
                    colors: [Color.brown, .brass, .brown],
                    startPoint: .leading, endPoint: .trailing
                ))
                .overlay { Capsule().strokeBorder(Color.ink, lineWidth: 1.4) }
                .frame(width: pitch * 0.13, height: pitch * 0.72)
                .scaleEffect(y: crossing.isOpen && !quiet ? 0.1 : 1, anchor: .top)
                .opacity(crossing.isOpen ? 0 : 1)
                .animation(.easeInOut(duration: 0.15), value: crossing.isOpen)
        }
    }

    private var seal: some View {
        Group {
            if let caption = crossing.caption {
                Text(caption)
                    .font(.system(size: max(9, pitch * 0.17), weight: .black, design: .rounded))
                    .padding(.horizontal, 3)
            } else {
                Image(systemName: crossing.symbol)
                    .font(.system(size: pitch * 0.17, weight: .bold))
            }
        }
        .foregroundStyle(crossing.isOpen ? Color.lagoon : Color.cream)
        .frame(minWidth: pitch * 0.29, minHeight: pitch * 0.29)
        .background(Color.ink, in: Capsule())
        .overlay {
            Capsule()
                .strokeBorder(crossing.isOpen ? Color.lagoon : Color.brass, lineWidth: 1)
        }
    }
}

private struct LitApproach: View {
    let grid: BoardGrid
    let from: Int
    let to: Int

    var body: some View {
        let direction = RuleMarks.direction(to: to - from)
        ZStack {
            Circle()
                .fill(Color.brass.opacity(0.40))
                .overlay { Circle().strokeBorder(Color.ink.opacity(0.6), lineWidth: 1.3) }
                .frame(width: grid.pitch * 0.4, height: grid.pitch * 0.4)
                .position(grid.center(from))
            Image(systemName: "arrow.\(direction)")
                .font(.system(size: grid.pitch * 0.39, weight: .black))
                .foregroundStyle(Color.ink)
                .shadow(color: Color.cream, radius: 1.4)
                .position(grid.between(from, to, fraction: 0.55))
        }
    }
}
