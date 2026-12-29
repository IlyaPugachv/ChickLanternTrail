import SwiftUI
import Observation
import UIKit

enum TrailRoute: Hashable {
    case farm
    case map(String?)
    case flock
    case settings
    case daily
    case progress
    case yard(String, String?)
    case replay(String, String?)
    case repair
    case lesson
    case panorama
    case sunrise

    var isBoard: Bool {
        if case .yard = self { return true }
        return false
    }

    var usesFarm: Bool {
        switch self {
        case .repair, .sunrise, .panorama, .farm: true
        default: false
        }
    }

    var entrance: AnyTransition {
        switch self {
        case .farm:
            .opacity
        case .map:
            .scale(scale: 0.79, anchor: .bottomLeading).combined(with: .opacity)
        case .flock:
            .scale(scale: 0.79, anchor: .bottomTrailing).combined(with: .opacity)
        case .repair, .panorama, .sunrise:
            .opacity
        case .yard:
            .scale(scale: 0.91, anchor: UnitPoint(x: 0.5, y: 0.72)).combined(with: .opacity)
        case .settings, .replay:
            .move(edge: .bottom).combined(with: .opacity)
        default:
            .move(edge: .trailing).combined(with: .opacity)
        }
    }
}

@Observable
final class TrailPage: Identifiable {
    let id = UUID()
    let route: TrailRoute
    var yardSheet: YardScreen.Sheet?
    var flockPortrait: Yard?

    init(route: TrailRoute) {
        self.route = route
    }
}

struct GuideMoment: Identifiable {
    let id = UUID()
    let target: String
    let secondary: String?
    let text: String
}

@MainActor
@Observable
final class TrailRouter {
    private(set) var pages = [TrailPage(route: .farm)]
    private(set) var tip: GuideMoment?
    private(set) var departing = false
    var helpRequest: String?
    var focusYardID: String?
    var repairBranch: String?
    var reduced = false
    var returnToGuide = false

    @ObservationIgnored private var gateTask: Task<Void, Never>?
    @ObservationIgnored private var announcementTask: Task<Void, Never>?

    var top: TrailRoute {
        pages.last?.route ?? .farm
    }

    private func update(_ next: [TrailPage]) {
        dismissTip()
        gateTask?.cancel()
        if next.last?.route != .repair { repairBranch = nil }
        let duration = reduced ? 0.16 : (next.last?.route.isBoard == true ? 0.37 : 0.32)
        withAnimation(.easeInOut(duration: duration)) {
            departing = false
            pages = next
        }
    }

    func push(_ route: TrailRoute) {
        guard top != route else { return }
        returnToGuide = false
        helpRequest = nil
        if top == .farm && route.isBoard && !reduced {
            openGate(to: route)
            return
        }
        update(pages + [TrailPage(route: route)])
    }

    private func openGate(to route: TrailRoute) {
        guard !departing else { return }
        dismissTip()
        withAnimation(.easeInOut(duration: 0.34)) {
            departing = true
        }
        gateTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(260))
            guard !Task.isCancelled, let self, self.top == .farm else { return }
            self.update(self.pages + [TrailPage(route: route)])
        }
    }

    func replace(_ route: TrailRoute) {
        returnToGuide = false
        helpRequest = nil
        var next = pages
        if next.count > 1 { next.removeLast() }
        next.append(TrailPage(route: route))
        update(next)
    }

    func back() {
        if returnToGuide {
            closeGuide()
            return
        }
        guard pages.count > 1 else { return }
        var next = pages
        next.removeLast()
        update(next)
    }

    func home(to route: TrailRoute? = nil) {
        var next = Array(pages.prefix(1))
        if let route, route != .farm {
            next.append(TrailPage(route: route))
        }
        update(next)
    }

    func reset() {
        returnToGuide = false
        helpRequest = nil
        focusYardID = nil
        update([TrailPage(route: .farm)])
    }

    func explain(_ target: String, text: String, secondary: String? = nil) {
        announcementTask?.cancel()
        let next = GuideMoment(target: target, secondary: secondary, text: text)
        withAnimation(.easeOut(duration: 0.18)) {
            tip = next
        }
        announcementTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(1100))
            guard !Task.isCancelled, self?.tip?.id == next.id else { return }
            UIAccessibility.post(notification: .announcement, argument: text)
        }
    }

    func dismissTip() {
        announcementTask?.cancel()
        withAnimation(.easeOut(duration: 0.16)) {
            tip = nil
        }
    }

    func closeGuide() {
        dismissTip()
        if returnToGuide {
            returnToGuide = false
            helpRequest = nil
            home(to: .settings)
        }
    }
}
