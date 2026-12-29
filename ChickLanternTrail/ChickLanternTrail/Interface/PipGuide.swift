import SwiftUI

nonisolated struct GuideTargets: PreferenceKey {
    static var defaultValue: [String: Anchor<CGRect>] { [:] }

    static func reduce(
        value: inout [String: Anchor<CGRect>],
        nextValue: () -> [String: Anchor<CGRect>]
    ) {
        value.merge(nextValue(), uniquingKeysWith: { _, newer in newer })
    }
}

extension View {
    func pipTarget(_ name: String) -> some View {
        anchorPreference(key: GuideTargets.self, value: .bounds) { [name: $0] }
    }

    func guideSurface(_ router: TrailRouter, enabled: Bool = true) -> some View {
        overlayPreferenceValue(GuideTargets.self) { targets in
            if enabled, let tip = router.tip {
                GeometryReader { proxy in
                    let box = CGRect(origin: .zero, size: proxy.size)
                    let frames = [tip.target, tip.secondary]
                        .compactMap { $0 }
                        .compactMap { targets[$0] }
                        .map { proxy[$0].intersection(box) }
                        .filter { !$0.isEmpty && !$0.isNull }
                    if !frames.isEmpty {
                        GuideOverlay(
                            moment: tip,
                            frames: frames,
                            size: proxy.size,
                            insets: proxy.safeAreaInsets,
                            dismiss: router.closeGuide
                        )
                        .transition(.opacity)
                        .id(tip.id)
                    } else {
                        Color.clear
                            .allowsHitTesting(false)
                            .task(id: tip.id) {
                                try? await Task.sleep(for: .milliseconds(850))
                                if !Task.isCancelled && router.tip?.id == tip.id {
                                    router.closeGuide()
                                }
                            }
                    }
                }
            }
        }
    }
}

private struct GuideCutouts: Shape {
    let highlights: [CGRect]

    func path(in rect: CGRect) -> Path {
        var path = Path(rect)
        for highlight in highlights {
            path.addRoundedRect(
                in: highlight,
                cornerSize: CGSize(width: 14, height: 14)
            )
        }
        return path
    }
}

private struct GuideOverlay: View {
    let moment: GuideMoment
    let frames: [CGRect]
    let size: CGSize
    let insets: EdgeInsets
    let dismiss: () -> Void

    @Environment(\.accessibilityReduceMotion) private var quiet
    @Environment(\.dynamicTypeSize) private var type
    @State private var landed = false
    @State private var pulse = false
    @State private var cardHeight: CGFloat = 110
    @AccessibilityFocusState private var reading: Bool

    private var boxes: [CGRect] {
        let rects = frames.map { $0.insetBy(dx: -6, dy: -6) }
        if rects.count == 2, rects[0].intersects(rects[1]) {
            return [rects[0].union(rects[1])]
        }
        return rects
    }

    private var region: CGRect {
        boxes.reduce(CGRect.null) { $0.union($1) }
    }

    private var above: Bool {
        let topRoom = region.minY - insets.top
        let bottomRoom = size.height - insets.bottom - region.maxY
        return topRoom > bottomRoom
    }

    private var center: CGPoint {
        let w = min(360, max(0, size.width - 30))
        let x = min(max(region.midX, 15 + w / 2), size.width - 15 - w / 2)
        let proposed = above ? region.minY - 16 - cardHeight / 2
            : region.maxY + 16 + cardHeight / 2
        let lower = insets.top + 10 + cardHeight / 2
        let upper = size.height - insets.bottom - 10 - cardHeight / 2
        return CGPoint(x: x, y: min(upper, max(lower, proposed)))
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            GuideCutouts(highlights: boxes)
                .fill(
                    .black.opacity(0.44),
                    style: FillStyle(eoFill: true)
                )
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            ForEach(Array(boxes.enumerated()), id: \.offset) { _, box in
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Color.brass, lineWidth: pulse ? 3 : 1.8)
                    .shadow(color: .brass, radius: pulse ? 11 : 4)
                    .frame(width: box.width, height: box.height)
                    .position(x: box.midX, y: box.midY)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            guideCard
                .frame(width: min(360, max(1, size.width - 30)))
                .background {
                    GeometryReader { geo in
                        Color.clear.onChange(of: geo.size.height, initial: true) {
                            cardHeight = geo.size.height
                        }
                    }
                }
                .position(center)
                .opacity(landed ? 1 : 0)
                .offset(y: quiet || landed ? 0 : (above ? -15 : 15))
        }
        .task {
            withAnimation(quiet ? .linear(duration: 0.14) : .spring(duration: 0.33, bounce: 0.18)) {
                landed = true
            }
            reading = true
            if !quiet {
                withAnimation(.easeInOut(duration: 0.4).repeatCount(4, autoreverses: true)) {
                    pulse = true
                }
            }
        }
        .accessibilityAction(.escape, dismiss)
    }

    private var guideCard: some View {
        HStack(alignment: .center, spacing: 9) {
            if !type.isAccessibilitySize {
                Image("cltPip")
                    .resizable()
                    .scaledToFit()
                    .frame(width: size.width < 360 ? 40 : 57)
                    .scaleEffect(x: region.midX < center.x ? -1 : 1, y: 1)
                    .rotationEffect(.degrees(landed || quiet ? 0 : -14))
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Pip")
                    .font(.engraved(18))
                    .foregroundStyle(Color.brass)
                ViewThatFits(in: .vertical) {
                    message.fixedSize(horizontal: false, vertical: true)
                    ScrollView { message }
                }
                .frame(maxHeight: min(150, size.height * 0.23))
                .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: dismiss) {
                Image(systemName: "xmark")
                    .font(.headline)
                    .frame(width: 44, height: 44)
                    .foregroundStyle(Color.cream)
            }
            .accessibilityLabel("Got it")
        }
        .padding(.leading, 14)
        .padding(.vertical, 11)
        .padding(.trailing, 4)
        .nightPanel(19)
    }

    private var message: some View {
        Text(moment.text)
            .foregroundStyle(Color.cream)
            .font(.subheadline.weight(.medium))
            .accessibilityFocused($reading)
    }
}
