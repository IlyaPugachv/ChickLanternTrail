import SwiftUI

/// Everything in the painting uses the original artist's coordinate system.
/// The image in the catalog is exported at 2080×2600. One transform applies
/// to the river, moving objects, animal feet and navigation targets.
struct PaintingSpace {
    static let art = CGSize(width: 1122, height: 1402)

    let size: CGSize
    let scale: CGFloat
    let origin: CGPoint

    init(size: CGSize, center: CGPoint? = nil, magnification: CGFloat = 1, fit: Bool = false) {
        self.size = size
        let ratioX = size.width / Self.art.width
        let ratioY = size.height / Self.art.height
        let scale = (fit ? min(ratioX, ratioY) : ratioY) * magnification
        self.scale = scale
        let sx = Self.art.width * scale
        let sy = Self.art.height * scale
        let focus = center ?? CGPoint(x: Self.art.width / 2, y: Self.art.height / 2)
        let desiredX = size.width / 2 - focus.x * scale
        let desiredY = size.height / 2 - focus.y * scale
        origin = CGPoint(
            x: sx < size.width ? (size.width - sx) / 2 : min(0, max(size.width - sx, desiredX)),
            y: sy < size.height ? (size.height - sy) / 2 : min(0, max(size.height - sy, desiredY))
        )
    }

    var extent: CGSize {
        CGSize(width: Self.art.width * scale, height: Self.art.height * scale)
    }

    func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        CGPoint(x: origin.x + x * scale, y: origin.y + y * scale)
    }
}

struct FarmBackdrop: View {
    var body: some View {
        GeometryReader { geo in
            let metrics = PaintingSpace(size: geo.size)
            ZStack(alignment: .topLeading) {
                Color.ink
                Image("hytFarm")
                    .resizable()
                    .frame(width: metrics.extent.width, height: metrics.extent.height)
                    .offset(x: metrics.origin.x, y: metrics.origin.y)
                    .accessibilityHidden(true)
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            .clipped()
        }
        .allowsHitTesting(false)
    }
}

enum FarmPart: String, CaseIterable, Identifiable {
    case ladder
    case nest
    case wheel
    case bridge
    case hive
    case sails
    case lookout
    case sawmill
    case boathouse
    case beacon
    case clock
    case bell

    var id: String { rawValue }

    var chapter: String {
        switch self {
        case .ladder, .nest: "C1"
        case .wheel, .bridge: "C2"
        case .hive, .sails: "C3"
        case .lookout, .sawmill: "C4"
        case .boathouse, .beacon: "C5"
        case .clock, .bell: "C6"
        }
    }

    var branch: String {
        switch self {
        case .ladder, .wheel, .hive, .lookout, .boathouse, .clock: "A"
        case .nest, .bridge, .sails, .sawmill, .beacon, .bell: "B"
        }
    }

    var title: String {
        switch self {
        case .ladder: "Ladder"
        case .nest: "Nest"
        case .wheel: "Waterwheel"
        case .bridge: "Footbridge"
        case .hive: "Apiary"
        case .sails: "Windmill"
        case .lookout: "Lookout"
        case .sawmill: "Sawmill"
        case .boathouse: "Boathouse"
        case .beacon: "Beacon"
        case .clock: "Clock"
        case .bell: "Bell"
        }
    }

    var asset: String {
        "hyt" + title
    }

    var position: CGPoint {
        switch self {
        case .ladder: CGPoint(x: 318, y: 895)
        case .nest: CGPoint(x: 768, y: 750)
        case .wheel: CGPoint(x: 216, y: 353)
        case .bridge: CGPoint(x: 337, y: 288)
        case .hive: CGPoint(x: 967, y: 606)
        case .sails: CGPoint(x: 467, y: 94)
        case .lookout: CGPoint(x: 604, y: 178)
        case .sawmill: CGPoint(x: 116, y: 491)
        case .boathouse: CGPoint(x: 218, y: 546)
        case .beacon: CGPoint(x: 650, y: 481)
        case .clock: CGPoint(x: 791, y: 182)
        case .bell: CGPoint(x: 885, y: 232)
        }
    }

    var width: CGFloat {
        switch self {
        case .ladder: 105
        case .nest: 105
        case .wheel: 195
        case .bridge: 183
        case .hive: 111
        case .sails: 138
        case .lookout: 95
        case .sawmill: 132
        case .boathouse: 130
        case .beacon: 55
        case .clock: 77
        case .bell: 55
        }
    }

    var rule: String {
        switch self {
        case .ladder: "Cross the rails in a straight line."
        case .nest: "Follow the numbered feathers."
        case .wheel: "Lift a gate with a pressure plate."
        case .bridge: "Plan a one-way crossing."
        case .hive: "Arrive while the flower is open."
        case .sails: "Change direction on the vane."
        case .lookout: "Count the steps between two flags."
        case .sawmill: "Cross before the bar falls."
        case .boathouse: "Trade one crossing for another."
        case .beacon: "Enter the beam from one side."
        case .clock: "Arrive on the exact count."
        case .bell: "Find both bells to lift the bar."
        }
    }

    var ruleName: String {
        switch self {
        case .ladder: "Rails"
        case .nest: "Feathers"
        case .wheel: "Sluice"
        case .bridge: "One Way"
        case .hive: "Bloom"
        case .sails: "Wind Vane"
        case .lookout: "Twin Peaks"
        case .sawmill: "Timber Bar"
        case .boathouse: "Tide Shift"
        case .beacon: "Beacon"
        case .clock: "Chime"
        case .bell: "Twin Bells"
        }
    }

    var introduction: String {
        switch self {
        case .ladder: "A way up to the apple branches."
        case .nest: "A warm bed for the first arrivals."
        case .wheel: "The mill is turning once again."
        case .bridge: "Both banks are within reach."
        case .hive: "The bees return to the meadow."
        case .sails: "A breeze catches the canvas."
        case .lookout: "A light above the pine trees."
        case .sawmill: "Fresh planks for the farm."
        case .boathouse: "A safe place to land."
        case .beacon: "A lamp to guide the flock."
        case .clock: "The hands begin to move."
        case .bell: "Time to call everyone home."
        }
    }
}

struct FarmPainting: View {
    let active: Bool
    var focus: CGPoint? = nil
    var magnification: CGFloat = 1
    var fit = false
    var openGate = false
    var arriving: FarmPart? = nil
    var arrival: CGFloat = 1
    var dawn: CGFloat = 0
    var procession: CGFloat? = nil
    var newChick = false
    var touches: [FarmPart: Int] = [:]

    @Environment(TrailStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var quiet
    @Environment(\.scenePhase) private var scene

    private var built: [FarmPart] {
        FarmPart.allCases.filter { store.repairs($0.chapter).contains($0.branch) }
    }

    private var flockCount: Int {
        store.yards.filter { $0.chick != nil && store.win($0) != nil }.count
    }

    var body: some View {
        GeometryReader { geo in
            let transform = PaintingSpace(
                size: geo.size,
                center: focus,
                magnification: magnification,
                fit: fit
            )
            let finishedParts = built
            let birds = flockCount
            let moving = active && !quiet && scene == .active
            ZStack(alignment: .topLeading) {
                Color.ink
                world(parts: finishedParts, birds: birds, moving: moving)
                    .frame(width: PaintingSpace.art.width, height: PaintingSpace.art.height)
                    .clipped()
                    .scaleEffect(transform.scale, anchor: .topLeading)
                    .offset(x: transform.origin.x, y: transform.origin.y)
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            .clipped()
            .accessibilityHidden(true)
            .allowsHitTesting(false)
        }
    }

    private func world(parts: [FarmPart], birds: Int, moving: Bool) -> some View {
        ZStack(alignment: .topLeading) {
            Image("hytFarm")
                .resizable()
                .frame(width: PaintingSpace.art.width, height: PaintingSpace.art.height)
            RiverGlints(moving: moving, rushing: parts.contains(.wheel))
            ForEach(parts) { item in
                RestoredObject(
                    part: item,
                    moving: moving,
                    amount: item == arriving ? arrival : 1,
                    taps: touches[item] ?? 0
                )
                .position(item.position)
            }
            if dawn > 0 {
                SunriseLight(intensity: dawn)
            }
            FarmAnimals(
                count: birds,
                moving: moving,
                procession: procession,
                newArrival: newChick
            )
            FarmDoor(open: openGate, reduced: quiet)
                .position(x: 563, y: 1071)
            LanternPool(isOpen: openGate, moving: moving)
            if let arriving, arrival < 1, !quiet {
                InstallationGlint(part: arriving, amount: arrival)
                    .position(arriving.position)
            }
        }
        .frame(width: PaintingSpace.art.width, height: PaintingSpace.art.height)
    }
}

private struct SunriseLight: View {
    let intensity: CGFloat

    var body: some View {
        ZStack {
            LinearGradient(
                stops: [
                    .init(color: Color(red: 0.96, green: 0.36, blue: 0.19), location: 0),
                    .init(color: Color.brass.opacity(0.54), location: 0.13),
                    .init(color: .clear, location: 0.5)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            RadialGradient(
                colors: [.cream, .brass.opacity(0.6), .clear],
                center: UnitPoint(x: 0.58, y: 0.06),
                startRadius: 2,
                endRadius: 440
            )
        }
        .opacity(Double(intensity) * 0.88)
        .blendMode(.screen)
    }
}

private struct FarmDoor: View {
    let open: Bool
    let reduced: Bool

    var body: some View {
        Image("hytGate")
            .resizable()
            .frame(width: 211, height: 167)
            .shadow(color: .black.opacity(0.6), radius: 5, y: 5)
            .rotation3DEffect(
                .degrees(open && !reduced ? 74 : 0),
                axis: (x: 0, y: 1, z: 0),
                anchor: UnitPoint(x: 0.12, y: 0.5),
                perspective: 0.46
            )
            .opacity(reduced && open ? 0.25 : 1)
    }
}

private struct RestoredObject: View {
    let part: FarmPart
    let moving: Bool
    let amount: CGFloat
    let taps: Int

    @Environment(\.accessibilityReduceMotion) private var quiet

    private var pivot: UnitPoint {
        switch part {
        case .bell: .top
        case .ladder: .bottom
        default: .center
        }
    }

    private var inclination: Double {
        guard !quiet else { return 0 }
        switch part {
        case .bell: return sin(Double(amount) * 4 * .pi) * 19 * Double(1 - amount)
        case .ladder: return -11 * Double(1 - amount)
        default: return 0
        }
    }

    private var rise: CGFloat {
        if quiet { return 0 }
        switch part {
        case .lookout, .nest, .hive: return 36 * (1 - amount)
        case .boathouse, .bell: return -26 * (1 - amount)
        default: return 0
        }
    }

    var body: some View {
        let quiet = self.quiet
        let pivot = self.pivot
        let responseAngle = self.responseAngle
        ZStack {
            if part == .beacon || part == .lookout {
                Circle()
                    .fill(.orange.opacity(0.44))
                    .blur(radius: 17)
                    .frame(width: part.width, height: part.width)
                    .blendMode(.screen)
            }
            assembledPart
                .rotationEffect(.degrees(inclination), anchor: pivot)
                .offset(x: !quiet && part == .sawmill ? 28 * (amount - 1) : 0, y: rise)
                .shadow(color: .black.opacity(0.49), radius: 3, y: 3)
                .mask(alignment: .leading) {
                    if part == .bridge && !quiet {
                        Rectangle().scaleEffect(x: amount, y: 1, anchor: .leading)
                    } else {
                        Rectangle()
                    }
                }
        }
        .opacity(Double(min(1, amount * 2.8)))
        .frame(width: part.width)
        .keyframeAnimator(initialValue: 0.0, trigger: taps) { object, pulse in
            object
                .brightness(max(0, pulse) * 0.22)
                .scaleEffect(quiet ? 1 : 1 + CGFloat(pulse) * 0.045, anchor: pivot)
                .rotationEffect(.degrees(quiet ? 0 : pulse * responseAngle), anchor: pivot)
        } keyframes: { _ in
            CubicKeyframe(1.0, duration: 0.14)
            CubicKeyframe(-0.3, duration: 0.21)
            CubicKeyframe(0.0, duration: 0.18)
        }
    }

    private var responseAngle: Double {
        switch part {
        case .bell: 18
        case .wheel, .sails: 9
        case .ladder, .nest, .hive: -3
        default: 0
        }
    }

    @ViewBuilder private var assembledPart: some View {
        switch part {
        case .wheel, .sails:
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !moving)) { context in
                let t = context.date.timeIntervalSinceReferenceDate
                picture
                    .rotationEffect(.degrees(quiet ? 0 : angle(at: t)))
            }
            .frame(width: part.width, height: part.width)
        case .clock:
            ZStack {
                picture
                Capsule()
                    .fill(Color.brass)
                    .frame(width: 3.2, height: 19)
                    .offset(y: -9.5)
                    .rotationEffect(.degrees(120 * Double(amount)))
                Capsule()
                    .fill(Color.cream)
                    .frame(width: 2, height: 27)
                    .offset(y: -13.5)
                    .rotationEffect(.degrees(302 * Double(amount)))
                Circle()
                    .fill(Color.brass)
                    .frame(width: 6, height: 6)
            }
            .frame(width: part.width, height: part.width)
        default:
            picture
        }
    }

    private func angle(at time: TimeInterval) -> Double {
        if part == .wheel {
            return time.truncatingRemainder(dividingBy: 12.5) * 360 / 12.5
        }
        // A gust accelerates the sails and lets them coast to rest.
        // Both the angle and angular speed agree across the loop boundary.
        let cycle = time.truncatingRemainder(dividingBy: 30)
        let wind = min(1, cycle / 24)
        return 360 * wind - 180 / .pi * sin(2 * .pi * wind)
    }

    private var picture: some View {
        Image(part.asset)
            .resizable()
            .scaledToFit()
            .frame(width: part.width)
    }
}
