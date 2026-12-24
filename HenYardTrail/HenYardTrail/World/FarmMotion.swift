import SwiftUI

struct RiverGlints: View {
    let moving: Bool
    let rushing: Bool

    private struct Reflection {
        let start: CGPoint
        let travel: CGSize
        let width: CGFloat
        let angle: Double
        let tint: Color
    }

    private let river: [Reflection] = [
        Reflection(start: CGPoint(x: 354, y: 282), travel: CGSize(width: -55, height: 34),
                   width: 18, angle: -0.22, tint: .lagoon),
        Reflection(start: CGPoint(x: 333, y: 341), travel: CGSize(width: -30, height: 48),
                   width: 25, angle: -0.4, tint: .white),
        Reflection(start: CGPoint(x: 314, y: 389), travel: CGSize(width: -81, height: 49),
                   width: 22, angle: -0.1, tint: .lagoon),
        Reflection(start: CGPoint(x: 235, y: 425), travel: CGSize(width: -68, height: 56),
                   width: 40, angle: -0.38, tint: .white),
        Reflection(start: CGPoint(x: 221, y: 493), travel: CGSize(width: -58, height: 52),
                   width: 22, angle: -0.28, tint: .lagoon),
        Reflection(start: CGPoint(x: 149, y: 550), travel: CGSize(width: -85, height: 50),
                   width: 45, angle: -0.15, tint: .white),
        Reflection(start: CGPoint(x: 81, y: 596), travel: CGSize(width: -70, height: 60),
                   width: 28, angle: -0.3, tint: .lagoon)
    ]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 24, paused: !moving)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            Canvas { canvas, _ in
                for (i, ribbon) in river.enumerated() {
                    let rate = rushing ? 0.48 : 0.24
                    for j in 0..<4 {
                        let shift = Double(j) / 4 + Double(i) * 0.329
                        let phase = (rate * time + shift).truncatingRemainder(dividingBy: 1)
                        let spread = CGFloat(j % 3 - 1) * 8
                        let x = ribbon.start.x + CGFloat(phase) * ribbon.travel.width + spread
                        let y = ribbon.start.y + CGFloat(phase) * ribbon.travel.height - spread
                        var local = canvas
                        local.translateBy(x: x, y: y)
                        local.rotate(by: .radians(ribbon.angle))
                        local.opacity = sin(phase * .pi) * (rushing ? 0.75 : 0.46)
                        let length = ribbon.width * CGFloat(0.25 + phase * 0.9)
                        local.fill(
                            Path(ellipseIn: CGRect(x: -length / 2, y: -1, width: length, height: 2)),
                            with: .color(ribbon.tint)
                        )
                    }
                }
                if rushing {
                    for i in 0..<12 {
                        let u = (time * 1.5 + Double(i) / 12).truncatingRemainder(dividingBy: 1)
                        let x = 213 + Double(i % 4) * 9 + 35 * u
                        let y = 441 + 18 * u - 31 * sin(.pi * u)
                        let dot = CGRect(x: x, y: y, width: 3.2, height: 3.2)
                        canvas.fill(
                            Path(ellipseIn: dot),
                            with: .color(Color.white.opacity(sin(u * .pi)))
                        )
                    }
                }
            }
        }
        .frame(width: 415, height: 700)
        .blendMode(.screen)
    }
}

struct LanternPool: View {
    let isOpen: Bool
    let moving: Bool

    private let lamps = [
        CGPoint(x: 440, y: 966),
        CGPoint(x: 687, y: 960),
        CGPoint(x: 759, y: 766),
        CGPoint(x: 548, y: 598),
        CGPoint(x: 759, y: 578),
        CGPoint(x: 861, y: 563)
    ]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 20, paused: !moving)) { frame in
            let t = frame.date.timeIntervalSinceReferenceDate
            Canvas { context, _ in
                for (index, lamp) in lamps.enumerated() {
                    let flicker = 0.03 * sin(t * 3.3 + Double(index)) + 0.02 * sin(t * 7.3)
                    let level = isOpen && index < 2 ? 0.95 : 0.36 + flicker
                    let r: CGFloat = index < 2 ? 85 : 46
                    context.fill(
                        Path(ellipseIn: CGRect(
                            x: lamp.x - r, y: lamp.y - r,
                            width: 2 * r, height: 2 * r
                        )),
                        with: .radialGradient(
                            Gradient(colors: [
                                Color.cream.opacity(level),
                                Color.orange.opacity(level * 0.54),
                                .clear
                            ]),
                            center: lamp,
                            startRadius: 2,
                            endRadius: r
                        )
                    )
                }
            }
        }
        .frame(width: PaintingSpace.art.width, height: PaintingSpace.art.height)
        .blendMode(.screen)
    }
}

struct InstallationGlint: View {
    let part: FarmPart
    let amount: CGFloat

    var body: some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let reach = part.width * (0.14 + 0.68 * amount)
            let glow = Double(sin(amount * .pi))
            for i in 0..<11 {
                let angle = CGFloat(i) / 11 * 2 * .pi
                let length = reach * (i.isMultiple(of: 2) ? 1 : 0.75)
                let x = center.x + length * cos(angle)
                let y = center.y + length * sin(angle) + 10 * amount * amount
                let point = CGPoint(x: x, y: y)
                let light = CGRect(x: x - 8, y: y - 8, width: 16, height: 16)
                context.fill(
                    Path(ellipseIn: light),
                    with: .radialGradient(
                        Gradient(colors: [.cream.opacity(glow), .brass.opacity(glow * 0.58), .clear]),
                        center: point,
                        startRadius: 1.8,
                        endRadius: 8
                    )
                )
            }
        }
        .frame(width: part.width * 2, height: part.width * 2)
        .blendMode(.screen)
    }
}

struct FarmAnimals: View {
    let count: Int
    let moving: Bool
    let procession: CGFloat?
    let newArrival: Bool

    @Environment(\.accessibilityReduceMotion) private var quiet

    private let resting: [CGPoint] = [
        CGPoint(x: 654, y: 705),
        CGPoint(x: 700, y: 689),
        CGPoint(x: 602, y: 716)
    ]

    var body: some View {
        ZStack(alignment: .topLeading) {
            hen
                .position(x: 606, y: 642)
            if let progress = procession {
                parade(progress)
            } else {
                ForEach(0..<min(3, count), id: \.self) { i in
                    chick(index: i)
                }
            }
        }
        .frame(width: PaintingSpace.art.width, height: PaintingSpace.art.height, alignment: .topLeading)
    }

    private var hen: some View {
        ZStack(alignment: .bottom) {
            groundShadow(width: 72)
            Image("hytHen")
                .resizable()
                .scaledToFit()
                .frame(width: 109, height: 109)
                .shadow(color: .black.opacity(0.28), radius: 2, x: -1, y: 2)
                .modifier(HenBreath(moving: moving))
        }
    }

    private func groundShadow(width: CGFloat) -> some View {
        Ellipse()
            .fill(Color.black.opacity(0.51))
            .frame(width: width, height: width * 0.16)
            .blur(radius: 3)
    }

    private func chick(index: Int) -> some View {
        let point = resting[index]
        let arriving = index == 0 && newArrival && !quiet
        return ZStack(alignment: .bottom) {
            groundShadow(width: 34)
            Image("hytChick")
                .resizable()
                .scaledToFit()
                .frame(width: 52)
                .scaleEffect(x: index == 1 ? 1 : -1, y: 1)
        }
        .position(x: point.x, y: point.y - 20)
        .offset(x: arriving ? -18 : 0, y: arriving ? -36 : 0)
        .opacity(arriving ? 0 : 1)
        .animation(.spring(duration: 0.46, bounce: 0.17), value: arriving)
    }

    @ViewBuilder private func parade(_ progress: CGFloat) -> some View {
        ForEach(0..<min(12, count), id: \.self) { i in
            let finish = paradeDestination(index: i)
            let amount = max(0, min(1, (progress - CGFloat(i) * 0.045) / 0.49))
            let curve = amount * amount * (3 - 2 * amount)
            let x = 650 + (finish.x - 650) * curve
            let y = 672 + (finish.y - 672) * curve
            let hop = quiet ? 0 : abs(sin(5 * CGFloat.pi * curve)) * 9
            ZStack(alignment: .bottom) {
                groundShadow(width: 33)
                Image("hytChick")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 54)
                    .scaleEffect(x: x > 610 ? -1 : 1, y: 1)
                    .offset(y: -hop)
            }
            .position(x: quiet ? finish.x : x, y: quiet ? finish.y : y)
            .opacity(Double(min(1, amount * 7)))
        }
    }

    private func paradeDestination(index: Int) -> CGPoint {
        let row = index / 3
        let col = index % 3
        let x = 674 - row * 37 + (col - 1) * 53
        let y = 715 + row * 52 + (col == 1 ? 12 : 0)
        return CGPoint(x: x, y: y)
    }
}

private struct HenBreath: ViewModifier {
    let moving: Bool

    @ViewBuilder func body(content: Content) -> some View {
        if moving {
            content.phaseAnimator([false, true]) { image, inhale in
                image.scaleEffect(
                    x: inhale ? 1.01 : 1,
                    y: inhale ? 1.024 : 1,
                    anchor: .bottom
                )
            } animation: { _ in
                .easeInOut(duration: 1.85)
            }
        } else {
            content
        }
    }
}
