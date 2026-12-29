import SwiftUI

struct LanternOpening: View {
    let onFinish: () -> Void

    @Environment(TrailStore.self) private var store
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var elapsed: TimeInterval = 0
    @State private var finished = false
    @State private var amount = 0.0
    @State private var landingTurns: Double?

    private let target: TimeInterval = 3.8

    private var status: String {
        switch elapsed {
        case ..<1.8: "Gathering Pip’s Notes…"
        case ..<2.8: "Preparing the trail guide…"
        default: "Opening the farm…"
        }
    }

    private var wheelAngle: Double {
        guard let start = landingTurns else { return elapsed / 1.10 * 360 }
        let fraction = max(0, min(1, (amount - 0.78) / 0.22))
        let end = (start + 0.14).rounded(.up)
        let remaining = 1 - fraction
        return (end - (end - start) * remaining * remaining) * 360
    }

    var body: some View {
        GeometryReader { frame in
            let metrics = PaintingSpace(size: frame.size)
            ZStack {
                FarmBackdrop()
                shade
                lanterns(metrics)
                if !reduced {
                    reflection(metrics)
                }
                OpeningTracks(space: metrics, amount: amount, reduced: reduced)
                title(in: frame)
                activity(frame)
            }
            .frame(width: frame.size.width, height: frame.size.height)
            .clipped()
        }
        .ignoresSafeArea()
        .task(id: phase) {
            guard phase == .active, !finished else { return }
            await advance()
        }
    }

    private func advance() async {
        var before = ProcessInfo.processInfo.systemUptime
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(20))
            guard phase == .active, !Task.isCancelled else { break }
            let now = ProcessInfo.processInfo.systemUptime
            let delta = max(0, now - before)
            elapsed += delta
            before = now
            // Hold the final sweep until the archive arrives. If reading
            // takes longer, finish from the current angle without rewinding.
            let limit = store.ready ? 1.0 : 0.78
            amount = min(limit, elapsed / target, amount + delta * 0.88)
            if store.ready && amount >= 0.78 && landingTurns == nil {
                landingTurns = elapsed / 1.10
            }
            if store.ready && amount >= 1 {
                finished = true
                onFinish()
                return
            }
            if elapsed >= 5.96 || (store.loadError != nil && elapsed >= 2.51) {
                store.cancelLoading()
                finished = true
                onFinish()
                return
            }
        }
    }

    private var shade: some View {
        LinearGradient(
            stops: [
                .init(color: Color.ink.opacity(0.86), location: 0),
                .init(color: Color.ink.opacity(0.23), location: 0.41),
                .init(color: Color.ink.opacity(0.2), location: 0.52),
                .init(color: Color.ink.opacity(0.9), location: 0.98)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .opacity(phaseAmount(0, 0.16))
    }

    private func phaseAmount(_ start: Double, _ end: Double) -> Double {
        let factor = max(0, min(1, (amount - start) / (end - start)))
        return factor * factor * (3 - 2 * factor)
    }

    private func reflection(_ metrics: PaintingSpace) -> some View {
        let fraction = phaseAmount(0.38, 0.75)
        let x = 340 - CGFloat(fraction) * 94
        let y = 325 + CGFloat(fraction) * 111
        return Ellipse()
            .fill(
                LinearGradient(
                    colors: [.clear, .lagoon, .cream, .lagoon, .clear],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
            .frame(width: 65 * metrics.scale, height: 6 * metrics.scale)
            .rotationEffect(.degrees(-18))
            .blur(radius: 1.5)
            .opacity(0.84 * sin(fraction * .pi))
            .blendMode(.screen)
            .position(metrics.point(x, y))
            .accessibilityHidden(true)
    }

    private func lanterns(_ metrics: PaintingSpace) -> some View {
        let lamps = [metrics.point(547, 599), metrics.point(758, 765), metrics.point(685, 962)]
        return ForEach(lamps.indices, id: \.self) { i in
            let start = 0.09 + Double(i) * 0.09
            Circle()
                .fill(
                    RadialGradient(
                        colors: [Color.cream.opacity(0.91), Color.orange.opacity(0.57), .clear],
                        center: .center,
                        startRadius: 2,
                        endRadius: 75 * metrics.scale
                    )
                )
                .frame(width: 150 * metrics.scale, height: 150 * metrics.scale)
                .opacity(phaseAmount(start, start + 0.14))
                .position(lamps[i])
                .blendMode(.screen)
                .accessibilityHidden(true)
        }
    }

    private func title(in frame: GeometryProxy) -> some View {
        let reveal = phaseAmount(0.08, 0.36)
        let font = min(56, min(frame.size.width * 0.097, frame.size.height * 0.067))
        let wordmark = Text(ChickLanternTrailApp.displayName)
            .font(.engraved(font, weight: .bold))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        return VStack(spacing: 8) {
            wordmark
                .foregroundStyle(
                    LinearGradient(
                        colors: [Color.white, .cream, Color.brass],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .shadow(color: .ink, radius: 5, y: 3)
                .overlay {
                    if !reduced {
                        LinearGradient(
                            colors: [.clear, .white.opacity(0.94), .clear],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .frame(width: 50)
                        .offset(x: CGFloat(phaseAmount(0.19, 0.62) - 0.5) * min(frame.size.width + 140, 740))
                        .frame(maxWidth: .infinity)
                        .blendMode(.plusLighter)
                        .mask { wordmark }
                    }
                }
            EngravedDivider().frame(width: min(230, frame.size.width * 0.54))
        }
        .frame(width: frame.size.width * 0.9)
        .opacity(reveal)
        .offset(y: reduced ? 0 : (1 - reveal) * 11)
        .position(x: frame.size.width / 2, y: frame.size.height * 0.19)
    }

    private func activity(_ frame: GeometryProxy) -> some View {
        let size = min(92, max(54, frame.size.height * 0.092))
        let wheel = phaseAmount(0.02, 0.13)
        let arrive = phaseAmount(0.39, 0.66)
        return VStack(spacing: 13) {
            ZStack {
                Circle()
                    .fill(Color.ink.opacity(0.89))
                    .shadow(color: .ink, radius: 12)
                Image("cltWaterwheel")
                    .resizable()
                    .scaledToFit()
                    .overlay(alignment: .top) {
                        Capsule().fill(Color.brass)
                            .frame(width: size * 0.062, height: size * 0.21)
                            .offset(y: size * 0.06)
                            .shadow(color: .orange, radius: 4)
                    }
                    .rotationEffect(.degrees(reduced ? 0 : wheelAngle))
                ProgressView()
                    .tint(Color.cream)
                    .controlSize(.small)
                    .padding(6)
                    .background(Color.ink, in: Circle())
                Image("cltPip")
                    .resizable()
                    .scaledToFit()
                    .frame(width: size * 0.78)
                    .scaleEffect(x: -1, y: 1)
                    .opacity(arrive)
                    .offset(
                        x: size * 0.5 + (reduced ? 0 : (1 - arrive) * 42),
                        y: -size * 0.61 - (reduced ? 0 : sin(arrive * .pi) * 16)
                    )
            }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
            Text(status)
                .foregroundStyle(Color.cream)
                .font(.system(.subheadline, design: .serif, weight: .medium))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(Color.ink.opacity(0.88), in: RoundedRectangle(cornerRadius: 16))
                .overlay {
                    RoundedRectangle(cornerRadius: 16)
                        .strokeBorder(Color.brass.opacity(0.55), lineWidth: 1)
                }
                .contentTransition(reduced ? .identity : .opacity)
                .animation(reduced ? nil : .easeInOut(duration: 0.18), value: status)
        }
        .frame(width: min(460, max(1, frame.size.width - 36)))
        .position(x: frame.size.width / 2, y: frame.size.height * 0.72)
        .opacity(wheel)
    }
}

private struct OpeningTracks: View {
    let space: PaintingSpace
    let amount: Double
    let reduced: Bool

    private let centers = [
        CGPoint(x: 665, y: 723),
        CGPoint(x: 690, y: 774),
        CGPoint(x: 635, y: 821)
    ]

    var body: some View {
        Canvas { context, _ in
            for (index, center) in centers.enumerated() {
                let fraction = (amount - 0.38 - Double(index) * 0.085) / 0.12
                guard fraction > 0 else { continue }
                let opacity = min(1, fraction) * max(0, min(1, 5 * (0.86 - amount)))
                let point = space.point(center.x, center.y)
                var track = context
                track.translateBy(x: point.x, y: point.y)
                track.rotate(by: .degrees(index == 0 ? 148 : 215))
                let scale = space.scale * (reduced ? 1 : min(fraction, 1))
                track.scaleBy(x: scale, y: scale)
                track.opacity = opacity
                for step in [-1, 1] {
                    var foot = track
                    foot.translateBy(x: CGFloat(step * 9), y: CGFloat(-step * 5))
                    var printPath = Path()
                    for tip in [-6, 0, 6] {
                        printPath.move(to: CGPoint(x: 0, y: 4))
                        printPath.addLine(to: CGPoint(x: tip, y: -7))
                    }
                    foot.stroke(
                        printPath,
                        with: .color(Color.ink),
                        style: StrokeStyle(lineWidth: 3, lineCap: .round)
                    )
                }
            }
        }
        .accessibilityHidden(true)
    }
}

struct EngravedDivider: View {
    var body: some View {
        HStack(spacing: 6) {
            Rectangle().fill(
                LinearGradient(colors: [.clear, .brass], startPoint: .leading, endPoint: .trailing)
            )
            .frame(height: 1)
            Rectangle()
                .fill(Color.cream)
                .frame(width: 5, height: 5)
                .rotationEffect(.degrees(45))
            Rectangle().fill(
                LinearGradient(colors: [.brass, .clear], startPoint: .leading, endPoint: .trailing)
            )
            .frame(height: 1)
        }
        .accessibilityHidden(true)
    }
}
