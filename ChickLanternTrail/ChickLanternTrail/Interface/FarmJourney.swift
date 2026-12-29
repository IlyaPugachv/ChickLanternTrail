import SwiftUI

struct FarmJourney {
    let image: String
    let origin: String
    let destination: String
}

/// Both endpoints are measured in the same container as the painted scene.
/// This also keeps the flight attached to its target during an iPad resize.
struct TravellingEmblem: View {
    let image: String
    let start: CGRect
    let end: CGRect
    var duration: TimeInterval = 0.39

    @State private var departed = false

    nonisolated private var isStep: Bool { image == "cltTile" }
    nonisolated private var isFeather: Bool { image == "cltFeather" }

    var body: some View {
        Color.clear
            .keyframeAnimator(initialValue: CGFloat.zero, trigger: departed) { layer, phase in
                layer.overlay {
                    emblem(at: phase)
                }
            } keyframes: { _ in
                CubicKeyframe(CGFloat(0.44), duration: duration * 0.39)
                CubicKeyframe(CGFloat(1), duration: duration * 0.61)
            }
            .onAppear { departed = true }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    nonisolated private func emblem(at fraction: CGFloat) -> some View {
        let t = min(1, max(0, fraction))
        let arc = sin(CGFloat.pi * t)
        let x = start.midX + (end.midX - start.midX) * t
        let y = start.midY + (end.midY - start.midY) * t
        let size = start.width + (end.width - start.width) * t
        let tilt: CGFloat = isFeather ? 48 : (isStep ? 4 : -12)
        let bend: CGFloat = isFeather ? -46 : 0
        let lift: CGFloat = isStep ? 14 : 33
        let alpha = min(1, t * 7, (1 - t) * 4)
        return Image(image)
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .brightness(Double(arc) * 0.14)
            .shadow(color: .brass.opacity(0.54), radius: 9)
            .rotationEffect(.degrees(Double(tilt * arc)))
            .scaleEffect(1 + arc * (isStep ? 0.06 : 0.29))
            .opacity(Double(alpha))
            .position(x: x + bend * arc, y: y - lift * arc)
    }
}
