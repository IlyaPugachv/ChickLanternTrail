import Foundation
import Network
import Observation

@MainActor
@Observable
final class TrailLaunch {
    enum Stage { case opening, repair, startPage, game, settingsGuide }
    enum GuideState { case loading, available, unavailable }

    private static let offerRequestEnabled: Bool = {
        #warning("Restore the seven-day offer delay after testing, before submitting for App Review.")
        return true

        /*
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        guard let start = calendar.date(from: DateComponents(year: 2026, month: 12, day: 30)),
              let date = calendar.date(byAdding: .day, value: 7, to: start) else { return false }
        return Date.now >= date
        */
    }()

    private static let exitKey = "trail.courtyard.showExit"
    private(set) var stage = Stage.opening
    private(set) var cards: [TrailCard] = []
    private(set) var document = TrailDocument.waiting
    private(set) var guide = GuideState.loading
    private(set) var offerCommitted = false
    private(set) var interrupted = false
    private(set) var showExit = UserDefaults.standard.object(forKey: TrailLaunch.exitKey) as? Bool ?? true
    private var pageHasExit = false
    private(set) var active = false
    private(set) var online = true
    private(set) var recovery = 0

    var showingPage: Bool { stage == .startPage || stage == .settingsGuide }
    var needsCloseButton: Bool {
        !showingOffer || showExit || !offerCommitted || !pageHasExit || interrupted || !online || !active
    }
    var showingOffer: Bool {
        if case .offer = document { return true }
        return false
    }

    @ObservationIgnored private let monitor = NWPathMonitor()
    @ObservationIgnored private var started = false
    @ObservationIgnored private var localReady = false
    @ObservationIgnored private var consentReady = false
    @ObservationIgnored private var decisionReady = false
    @ObservationIgnored private var pendingURL: URL?
    @ObservationIgnored private var deadline: ContinuousClock.Instant?
    @ObservationIgnored private var feedTask: Task<TrailFeed?, Never>?
    @ObservationIgnored private var launchFeed: Task<TrailFeed?, Never>?
    @ObservationIgnored private var selection: Task<Void, Never>?
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var guideTask: Task<Void, Never>?
    @ObservationIgnored private var guideTimer: Task<Void, Never>?
    @ObservationIgnored private var needsRecovery = false
    @ObservationIgnored private var guideOnly = false

    func begin(store: TrailStore) {
        guard !started else { return }
        started = true
        Task { await store.load() }
        launchFeed = refreshFeed()
        monitor.pathUpdateHandler = { [weak self] path in
            guard path.status != .requiresConnection else { return }
            let connected = path.status != .unsatisfied
            Task { @MainActor [weak self] in self?.networkChanged(connected) }
        }
        monitor.start(queue: .main)
        Task { await TrailBrowser.prepareStorage() }
        Task {
            await TrailServices.requestConsent()
            consentReady = true
            deadline = ContinuousClock.now.advanced(by: .seconds(8))
            if active { TrailServices.prepare() }
            advance()
        }
    }

    func setActive(_ value: Bool) {
        active = value
        guard value else { return }
        if consentReady { TrailServices.prepare() }
        advance()
    }

    func openingFinished(ready: Bool) {
        guard stage == .opening else { return }
        if !ready {
            stage = .repair
            stopSelection()
            guideOnly = true
            return
        }
        localReady = true
        advance()
    }

    func repaired() {
        guard stage == .repair else { return }
        localReady = true
        advance()
    }

    private func advance() {
        guard active else { return }
        if needsRecovery {
            needsRecovery = false
            if online {
                if stage == .opening || (stage == .startPage && !showingOffer && !guideOnly) {
                    launchFeed = refreshFeed()
                } else if !showingOffer {
                    refreshFeed()
                }
                if showingPage && !showingOffer && guide == .unavailable { loadGuide() }
                if stage == .opening && consentReady {
                    deadline = ContinuousClock.now.advanced(by: .seconds(8))
                } else if stage == .startPage && !showingOffer && !guideOnly {
                    choosePage(afterRecovery: true)
                }
            }
        }
        if stage == .repair {
            if localReady && consentReady { showStartPage(nil) }
            return
        }
        if stage == .opening {
            guard consentReady else { return }
            if !decisionReady && selection == nil {
                choosePage()
                return
            }
            guard localReady, decisionReady else { return }
            showStartPage(pendingURL)
        } else if showingPage {
            if stage == .startPage, let pendingURL {
                showStartPage(pendingURL)
            } else if !showingOffer && guide == .loading && guideTask == nil {
                loadGuide()
            }
        }
    }

    // A feed request belongs to the home content as well as the current page.
    // Keep an in-flight read when the player leaves, never its navigation decision.
    @discardableResult private func refreshFeed() -> Task<TrailFeed?, Never> {
        if let feedTask { return feedTask }
        let task = Task<TrailFeed?, Never> {
            let feed = try? await TrailResources.feed()
            guard !Task.isCancelled else { return nil }
            feedTask = nil
            if let feed {
                if let notes = feed.cards { cards = notes }
                if let flag = feed.showExit {
                    showExit = flag
                    UserDefaults.standard.set(flag, forKey: Self.exitKey)
                }
            }
            return feed
        }
        feedTask = task
        return task
    }

    private func choosePage(afterRecovery: Bool = false) {
        guard online, Self.offerRequestEnabled, TrailServices.authorized, !guideOnly else {
            completeSelection(nil)
            return
        }
        if !afterRecovery {
            guard let deadline, ContinuousClock.now < deadline else {
                completeSelection(nil)
                return
            }
            startTimer(until: deadline)
        }
        // ATT may take longer than the GET. Reuse its completed result for this connection.
        let feed = launchFeed ?? refreshFeed()
        selection = Task {
            guard let endpoint = await feed.value?.endpoint, !Task.isCancelled else {
                if !Task.isCancelled { completeSelection(nil) }
                return
            }
            if afterRecovery {
                let retryDeadline = ContinuousClock.now.advanced(by: .seconds(8))
                deadline = retryDeadline
                startTimer(until: retryDeadline)
            }
            guard let deadline, await waitForActiveScene(until: deadline) else { return }
            let url = await resolveOffer(at: endpoint, until: deadline)
            guard !Task.isCancelled else { return }
            completeSelection(ContinuousClock.now < deadline ? url : nil)
        }
    }

    private func resolveOffer(at endpoint: URL, until deadline: ContinuousClock.Instant) async -> URL? {
        let retryUntil = min(deadline, ContinuousClock.now.advanced(by: .seconds(5)))
        // Reserve time for the POST even when configuration or SDK callbacks are slow.
        let lookupDeadline = deadline.advanced(by: .seconds(-1))
        guard let body = await TrailServices.offerBody(until: lookupDeadline) else { return nil }
        var failures = 0
        while await waitForActiveScene(until: deadline) {
            guard online, TrailServices.authorized, failures == 0 || ContinuousClock.now < retryUntil else { return nil }
            do {
                return try await TrailResources.offer(at: endpoint, body: body)
            } catch let error as URLError {
                // Retry only when a connection could not be established. Never repeat a delivered POST.
                switch error.code {
                case .cannotFindHost, .dnsLookupFailed, .cannotConnectToHost, .notConnectedToInternet: break
                default: return nil
                }
                failures += 1
                let delay = Duration.milliseconds(min(2_000, failures * 400))
                guard ContinuousClock.now.advanced(by: delay) < retryUntil else { return nil }
                do { try await Task.sleep(for: delay) } catch { return nil }
            } catch {
                return nil
            }
        }
        return nil
    }

    private func waitForActiveScene(until deadline: ContinuousClock.Instant) async -> Bool {
        while !active, ContinuousClock.now < deadline {
            do { try await Task.sleep(for: .milliseconds(150)) } catch { return false }
        }
        return active && !Task.isCancelled && ContinuousClock.now < deadline
    }

    private func startTimer(until deadline: ContinuousClock.Instant) {
        guard timer == nil else { return }
        timer = Task {
            do { try await ContinuousClock().sleep(until: deadline) } catch { return }
            completeSelection(nil)
        }
    }

    private func completeSelection(_ url: URL?) {
        stopSelection()
        decisionReady = true
        pendingURL = url
        advance()
    }

    private func stopSelection() {
        selection?.cancel()
        selection = nil
        timer?.cancel()
        timer = nil
        pendingURL = nil
    }

    private func showStartPage(_ url: URL?) {
        stopSelection()
        launchFeed = nil
        stage = .startPage
        if let url, online, TrailServices.authorized,
           let deadline, ContinuousClock.now < deadline {
            stopGuide()
            document = .offer(url)
            offerCommitted = false
            interrupted = false
        } else if document == .waiting && guideTask == nil {
            loadGuide()
        }
    }

    func openSettingsGuide() {
        guard stage == .game else { return }
        stage = .settingsGuide
        if online { refreshFeed() }
        loadGuide()
    }

    private func stopGuide() {
        guideTask?.cancel()
        guideTimer?.cancel()
        guideTask = nil
        guideTimer = nil
    }

    private func loadGuide() {
        stopGuide()
        pageHasExit = false
        document = .waiting
        guide = .loading
        guard active else { return }
        guard online else {
            guide = .unavailable
            return
        }
        guideTimer = Task {
            do { try await Task.sleep(for: .seconds(10)) } catch { return }
            failGuide()
        }
        guideTask = Task {
            let markup = try? await TrailResources.guide()
            guard !Task.isCancelled else { return }
            guard let markup else { return failGuide() }
            document = .guide(markup)
        }
    }

    private func failGuide() {
        stopGuide()
        document = .waiting
        guide = .unavailable
    }

    func receive(_ event: TrailBrowserEvent) {
        guard showingPage else { return }
        switch event {
        case .guideReady:
            guard case .guide = document, guide == .loading else { return }
            stopGuide()
            guide = .available
        case .guideFailed:
            guard case .guide = document else { return }
            failGuide()
        case .offerFailed where showingOffer && !offerCommitted:
            loadGuide()
        case .offerCommitted where showingOffer:
            offerCommitted = true
        case .pageExit(let available) where showingOffer:
            pageHasExit = available
        case .forceExit where showingOffer:
            interrupted = true
        case .recovered where showingOffer:
            interrupted = false
        case .close:
            close()
        default:
            break
        }
    }

    func close() {
        guard showingPage else { return }
        stopSelection()
        stopGuide()
        stage = .game
        launchFeed = nil
        document = .waiting
        needsRecovery = false
        offerCommitted = false
        pageHasExit = false
        interrupted = false
        deadline = nil
    }

    private func networkChanged(_ connected: Bool) {
        guard online != connected else { return }
        online = connected
        if !connected {
            feedTask?.cancel()
            feedTask = nil
            launchFeed = nil
            stopSelection()
            needsRecovery = false
            if stage == .opening { decisionReady = true }
            if showingPage && !showingOffer && guide == .loading { failGuide() }
        } else {
            recovery += 1
            needsRecovery = true
            if stage == .opening { decisionReady = false }
        }
        advance()
    }
}
