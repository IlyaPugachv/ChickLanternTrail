import SwiftUI

/// The store owns every accepted move. This short-lived interpolation is
/// strictly visual. A new stroke can interrupt a hop without moving the bird
/// through a wall or changing the state used for the next command.
nonisolated struct BoardMotion {
    var cells: [Int] = []
    var departure: CGFloat = 0
    var arrival: CGFloat = 0
    var start = Date.distantPast
    var duration: TimeInterval = 0
    var celebrate = false
    var impulse: Int?

    static func stationary(_ path: [Int]) -> BoardMotion {
        let last = CGFloat(max(0, path.count - 1))
        return BoardMotion(cells: path, departure: last, arrival: last)
    }

    func progress(at time: Date) -> CGFloat {
        guard duration > 0 else { return 1 }
        return max(0, min(1, CGFloat(time.timeIntervalSince(start) / duration)))
    }

    func step(at time: Date) -> CGFloat {
        departure + (arrival - departure) * progress(at: time)
    }

    func changing(
        to path: [Int],
        in yard: Yard,
        dragging: Bool,
        time: Date,
        immediate: Bool
    ) -> BoardMotion {
        guard !immediate, !cells.isEmpty, !path.isEmpty else { return .stationary(path) }
        let target = CGFloat(path.count - 1)
        let shown = step(at: time)
        let sameTrack = path.starts(with: cells) || cells.starts(with: path)
        let common = zip(path, cells).prefix { pair in pair.0 == pair.1 }.count
        let origin = sameTrack ? shown : min(shown, CGFloat(max(0, common - 1)))
        let forward = target > origin
        let begin = forward ? max(origin, target - 2) : origin
        let distance = Double(abs(begin - target))
        let length: TimeInterval
        if !forward {
            length = distance > 1 ? 0.26 : 0.135
        } else if dragging || distance > 1.01 {
            length = min(0.16, max(0.06, 0.083 * distance))
        } else {
            length = 0.155
        }
        let plate = yard.rules.firstIndex { rule in
            guard let cell = path.last else { return false }
            switch rule.kind {
            case "switch", "latch", "fork": return rule.cells.first == cell
            case "bell": return rule.cells.prefix(2).contains(cell)
            default: return false
            }
        }
        return BoardMotion(
            cells: forward ? path : cells,
            departure: begin,
            arrival: target,
            start: time,
            duration: length,
            celebrate: forward && path.count == yard.total && path.last == yard.gate,
            impulse: forward ? plate : nil
        )
    }

    var lifetime: TimeInterval {
        if celebrate { return duration + 0.59 }
        return duration + (impulse == nil ? 0.055 : 0.19)
    }
}

nonisolated struct BoardFrame {
    let motion: BoardMotion
    let time: Date
    let grid: BoardGrid
    var showFinishEffect = false

    var progress: CGFloat { motion.progress(at: time) }
    var cursor: CGFloat { motion.step(at: time) }
    var elapsed: CGFloat { max(0, CGFloat(time.timeIntervalSince(motion.start))) }
    var wave: CGFloat {
        guard showFinishEffect && motion.celebrate else { return 0 }
        return min(1, max(0, (elapsed - CGFloat(motion.duration)) / 0.48))
    }
    var forward: Bool { motion.arrival > motion.departure }

    func location(at index: CGFloat) -> CGPoint {
        guard let last = motion.cells.last else { return .zero }
        let n = max(0, Int(index))
        guard n + 1 < motion.cells.count else { return grid.center(last) }
        return grid.between(
            motion.cells[n],
            motion.cells[n + 1],
            fraction: index - CGFloat(n)
        )
    }

    func facing(at index: CGFloat) -> CGFloat {
        let lastIndex = min(motion.cells.count - 1, Int(index.rounded(.up)))
        guard lastIndex > 0 else { return 1 }
        for i in stride(from: lastIndex, through: 1, by: -1) {
            let delta = motion.cells[i] - motion.cells[i - 1]
            if abs(delta) == 1 { return delta < 0 ? -1 : 1 }
        }
        return 1
    }

    var lift: CGFloat {
        guard progress < 1, abs(motion.departure - motion.arrival) <= 2 else { return 0 }
        let fraction = cursor - floor(cursor)
        let phase = min(1, (forward ? fraction : 1 - fraction) / 0.84)
        return sin(phase * .pi)
    }

    var landing: CGFloat {
        guard motion.duration > 0 else { return 0 }
        let touchdown = CGFloat(motion.duration) * 0.84
        let t = min(1, max(0, (elapsed - touchdown) / 0.075))
        return sin(t * .pi)
    }
}

struct YardActors: View {
    let frame: BoardFrame
    let chick: Int?
    var pipWalking: Bool

    private var pitch: CGFloat { frame.grid.pitch }
    private var hen: CGPoint { frame.location(at: frame.cursor) }

    var body: some View {
        ZStack {
            if let chick {
                chickSprite(chick)
            }
            Ellipse()
                .fill(.black.opacity(0.32))
                .frame(width: pitch * (0.62 - 0.13 * frame.lift), height: pitch * 0.17)
                .blur(radius: 1.1)
                .position(x: hen.x, y: hen.y + pitch * 0.31)
            Image(pipWalking ? "cltPip" : "cltHen")
                .resizable()
                .scaledToFit()
                .frame(width: pitch * 0.78, height: pitch * 0.78)
                .scaleEffect(x: frame.facing(at: frame.cursor), y: 1)
                .scaleEffect(
                    x: 1 + frame.landing * 0.05,
                    y: 1 - frame.landing * 0.07,
                    anchor: .bottom
                )
                .shadow(color: .black.opacity(0.4), radius: 1.2, y: 1)
                .position(x: hen.x, y: hen.y - pitch * (0.09 * frame.lift + 0.035))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func chickSprite(_ start: Int) -> some View {
        let collection = frame.motion.cells.firstIndex(of: start)
        // On pickup, swap along the latest edge. Interpolating toward a
        // moving target on the preceding edge cuts across corners.
        let followerIndex = max(0, CGFloat(collection ?? 0) - 1, frame.cursor - 1)
        let home = frame.grid.center(start)
        let following = frame.location(at: followerIndex)
        let weight = collection.map { min(1, max(0, frame.cursor - CGFloat($0) + 1)) } ?? 0
        let point = CGPoint(
            x: home.x + (following.x - home.x) * weight,
            y: home.y + (following.y - home.y) * weight
        )
        let size = pitch * (0.58 - weight * 0.15)
        ZStack {
            if weight < 1 {
                Circle()
                    .fill(Color.ink.opacity(0.54))
                    .overlay { Circle().strokeBorder(Color.brass, lineWidth: 1.5) }
                    .frame(width: pitch * 0.62, height: pitch * 0.62)
                    .opacity(Double(1 - weight))
            }
            Image("cltChick")
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
                .scaleEffect(x: weight > 0 ? frame.facing(at: followerIndex) : 1, y: 1)
                .shadow(color: .black.opacity(0.46), radius: 1.5, y: 1.2)
                .offset(y: -pitch * frame.lift * weight * 0.05)
        }
        .position(point)
    }
}

struct YardTracks: View {
    let frame: BoardFrame
    let fixedCount: Int

    private var pitch: CGFloat { frame.grid.pitch }
    private var grid: BoardGrid { frame.grid }

    var body: some View {
        Canvas { context, _ in
            let stop = min(frame.cursor, CGFloat(max(0, fixedCount - 1)))
            if stop > 0 {
                drawLine(in: &context, from: 0, to: stop, fixed: true)
            }
            if frame.cursor > stop {
                drawLine(in: &context, from: stop, to: frame.cursor, fixed: false)
            }
            if fixedCount > 1, frame.cursor >= CGFloat(fixedCount - 1) {
                drawBrace(in: &context, at: frame.location(at: CGFloat(fixedCount - 1)))
            }
            if frame.wave > 0, frame.wave < 1 {
                drawGlint(in: &context)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func route(from start: CGFloat, to end: CGFloat) -> Path {
        var line = Path()
        line.move(to: frame.location(at: start))
        if end > start {
            let first = Int(start) + 1
            let last = Int(end.rounded(.up))
            if first < last {
                for i in first..<last {
                    let k = CGFloat(i)
                    let r = min(0.23, k - start, end - k)
                    line.addLine(to: frame.location(at: k - r))
                    line.addQuadCurve(to: frame.location(at: k + r), control: frame.location(at: k))
                }
            }
            line.addLine(to: frame.location(at: end))
        }
        return line
    }

    private func drawLine(in context: inout GraphicsContext, from start: CGFloat, to end: CGFloat, fixed: Bool) {
        let width = pitch * (fixed ? 0.095 : 0.15)
        let line = route(from: start, to: end)
        let bed = StrokeStyle(lineWidth: width + 2.4, lineCap: .round, lineJoin: .round)
        context.stroke(line, with: .color(Color.black.opacity(0.47)), style: bed)
        let fill = StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)
        context.stroke(line, with: .color(fixed ? Color.lagoon : Color.brass), style: fill)
        let key = StrokeStyle(lineWidth: max(1, width * 0.18), lineCap: .round, lineJoin: .round)
        context.stroke(line, with: .color(Color.cream.opacity(0.45)), style: key)
        for i in Int(start)..<Int(end) {
            let a = frame.motion.cells[i]
            let b = frame.motion.cells[i + 1]
            var stamp = context
            let center = grid.between(a, b)
            stamp.translateBy(x: center.x, y: center.y)
            let angle = atan2(CGFloat(b / 10 - a / 10), CGFloat(b % 10 - a % 10))
            stamp.rotate(by: .radians(Double(angle)))
            if fixed {
                drawFeather(in: &stamp)
            } else {
                drawPrints(in: &stamp)
            }
        }
    }

    private func drawPrints(in context: inout GraphicsContext) {
        for sign: CGFloat in [-1, 1] {
            let x = sign * pitch * 0.12
            let y = sign * pitch * 0.028
            var mark = Path()
            for dy: CGFloat in [-1, 0, 1] {
                mark.move(to: CGPoint(x: x - pitch * 0.034, y: y))
                mark.addLine(to: CGPoint(x: x + pitch * 0.043, y: y + dy * pitch * 0.043))
            }
            context.stroke(mark, with: .color(Color.ink.opacity(0.78)), style:
                StrokeStyle(lineWidth: max(1, pitch * 0.021), lineCap: .round))
        }
    }

    private func drawFeather(in context: inout GraphicsContext) {
        let image = Image("cltFeather")
        let width = pitch * 0.24
        context.draw(image, in: CGRect(x: -width / 2, y: -width / 2, width: width, height: width))
    }

    private func drawBrace(in context: inout GraphicsContext, at location: CGPoint) {
        let d = pitch * 0.41
        var bracket = Path()
        bracket.move(to: CGPoint(x: location.x - d, y: location.y + d * 0.38))
        bracket.addLine(to: CGPoint(x: location.x - d, y: location.y + d))
        bracket.addLine(to: CGPoint(x: location.x + d * 0.42, y: location.y + d))
        let stroke = StrokeStyle(lineWidth: pitch * 0.13, lineCap: .round, lineJoin: .round)
        context.stroke(bracket, with: .color(Color.ink), style: stroke)
        context.stroke(bracket, with: .color(Color.brass), lineWidth: pitch * 0.066)
    }

    private func drawGlint(in context: inout GraphicsContext) {
        let tip = frame.wave * (frame.cursor + 3)
        let leading = min(frame.cursor, tip)
        let trailing = max(0, tip - 3)
        let light = route(from: trailing, to: leading)
        var glow = context
        glow.addFilter(.blur(radius: 3))
        glow.stroke(light, with: .color(Color.brass), lineWidth: pitch * 0.24)
        context.stroke(light, with: .color(Color.cream), style:
            StrokeStyle(lineWidth: pitch * 0.095, lineCap: .round, lineJoin: .round))
    }
}

struct YardSparks: View {
    let frame: BoardFrame
    let yard: Yard

    var body: some View {
        Canvas { context, size in
            if let index = frame.motion.impulse, yard.rules.indices.contains(index),
               let plate = frame.motion.cells.last {
                let rule = yard.rules[index]
                let marks = RuleMarks(rule: rule, path: frame.motion.cells)
                let age = min(1, frame.elapsed / 0.11)
                for edge in marks.crossings {
                    let from = frame.grid.center(plate)
                    let to = frame.grid.between(edge.from, edge.to)
                    let center = CGPoint(x: from.x + (to.x - from.x) * age,
                                         y: from.y + (to.y - from.y) * age)
                    var spark = context
                    spark.opacity = Double(1 - age * age)
                    spark.addFilter(.shadow(color: .brass, radius: 4))
                    spark.fill(
                        Path(ellipseIn: CGRect(x: center.x - 3, y: center.y - 3, width: 6, height: 6)),
                        with: .color(Color.cream)
                    )
                }
            }
            if frame.wave > 0 && frame.wave < 1 {
                let feather = Image("cltFeather")
                for i in 0..<10 {
                    var spark = context
                    let eased = frame.wave * (2 - frame.wave)
                    let distance = size.width * (0.43 + eased * 0.09)
                    let x = size.width / 2 + (i.isMultiple(of: 2) ? distance : -distance)
                    let y = size.height * (0.09 + 0.2 * CGFloat(i / 2) - 0.07 * eased)
                    spark.opacity = Double(sin(frame.wave * .pi))
                    spark.translateBy(x: x, y: y)
                    spark.rotate(by: .degrees(Double(frame.wave) * 85 + Double(i) * 20))
                    let side = size.width * 0.064
                    spark.draw(feather, in: CGRect(x: -side / 2, y: -side / 2, width: side, height: side))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
