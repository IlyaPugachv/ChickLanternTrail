import Foundation
import Observation

@MainActor
@Observable
final class TrailStore {
    static let firstFlightStepKey = "ChickLanternTrail.firstFlight.step"

    private(set) var progress = TrailProgress()
    private var catalog: TrailCatalog?
    private var indexedYards: [String: Yard] = [:]

    private(set) var ready = false
    private(set) var loadError: String?
    private(set) var canReset = false
    private(set) var saveError: String?
    private(set) var saving = false
    private(set) var settlingResult = false

    @ObservationIgnored private let archive = TrailArchive()
    @ObservationIgnored private var openingRequest: UUID?
    @ObservationIgnored private var lastSaved = TrailProgress()
    @ObservationIgnored private var latestRevision = 0
    @ObservationIgnored private var pendingWrites: [TrailProgress] = []
    @ObservationIgnored private var resultRevision: Int?
    @ObservationIgnored private var resetCandidate: TrailProgress?

    var yards: [Yard] { catalog?.yards ?? [] }
    var chapters: [Chapter] { catalog?.chapters ?? [] }

    func yard(_ id: String) -> Yard? {
        indexedYards[id]
    }

    var onboardingComplete: Bool {
        progress.onboardingComplete
    }

    var sound: Bool {
        get { progress.preferences.sound }
        set {
            guard newValue != sound else { return }
            commit { $0.preferences.sound = newValue }
        }
    }

    var haptics: Bool {
        get { progress.preferences.haptics }
        set {
            guard newValue != haptics else { return }
            commit { $0.preferences.haptics = newValue }
        }
    }

    var guideTips: Bool {
        get { progress.preferences.guideTips }
        set {
            guard newValue != guideTips else { return }
            commit { $0.preferences.guideTips = newValue }
        }
    }

    func completeLesson() {
        guard !onboardingComplete else { return }
        commit { $0.onboardingComplete = true }
    }

    func hasSeen(_ key: String) -> Bool {
        progress.seenTips.contains(key)
    }

    func markSeen(_ key: String) {
        guard !key.isEmpty, !hasSeen(key) else { return }
        commit { state in
            state.seenTips.insert(key)
        }
    }

    // MARK: - Opening the local farm

    func load() async {
        guard !ready, !saving, saveError == nil else { return }
        let request = UUID()
        openingRequest = request
        loadError = nil
        canReset = false
        let result = await archive.open()
        guard openingRequest == request, !Task.isCancelled else { return }
        openingRequest = nil

        switch result {
        case .available(let catalog, let saved):
            install(catalog)
            useSavedState(saved)
        case .damaged(let catalog):
            // Only confirmed corruption allows a reset at startup. The
            // original file is untouched until a destructive confirmation.
            install(catalog)
            loadError = "Your saved progress could not be loaded."
            canReset = true
        case .unavailableCatalog:
            loadError = "The yard map is unavailable."
        case .unsupportedVersion:
            loadError = "This save needs a different version of the game."
        case .inaccessibleSave:
            loadError = "Your saved progress could not be loaded."
        }
    }

    func cancelLoading() {
        guard !ready, openingRequest != nil else { return }
        openingRequest = nil
        loadError = "The farm is taking longer to open."
    }

    private func install(_ catalog: TrailCatalog) {
        self.catalog = catalog
        indexedYards = catalog.byID
    }

    private func useSavedState(_ state: TrailProgress) {
        latestRevision = max(latestRevision, state.revision)
        lastSaved = state
        progress = state
        resultRevision = nil
        settlingResult = false
        resetCandidate = nil
        loadError = nil
        saveError = nil
        canReset = true
        ready = true
    }

    // MARK: - Serial mutation and persistence

    var acceptsChanges: Bool {
        ready && saveError == nil && resetCandidate == nil
    }

    var nextRevision: Int {
        latestRevision + 1
    }

    /// The gesture recognizer observes each accepted cell immediately. The
    /// queue preserves that order even when several cells arrive in one
    /// frame. A result stays behind its own write barrier, independent of
    /// later preference or tutorial writes.
    func commit(result: Bool = false, change: (inout TrailProgress) -> Void) {
        guard acceptsChanges else { return }
        var state = progress
        state.revision = nextRevision
        latestRevision = state.revision
        change(&state)

        if result {
            settlingResult = true
            resultRevision = state.revision
        }
        progress = state
        enqueue(state)
    }

    private func enqueue(_ state: TrailProgress) {
        pendingWrites.append(state)
        guard !saving else { return }
        saving = true
        Task { await self.flushPendingWrites() }
    }

    private func flushPendingWrites() async {
        defer { saving = false }
        while !pendingWrites.isEmpty {
            let state = pendingWrites.removeFirst()
            let resetting = resetCandidate != nil
            do {
                try await archive.write(state, replacingDamagedFile: resetting && !ready)
                // Keep the lesson bookmark until completion or reset is durable.
                if resetting || (state.onboardingComplete && !lastSaved.onboardingComplete) {
                    UserDefaults.standard.removeObject(forKey: Self.firstFlightStepKey)
                }
                if resetting {
                    useSavedState(state)
                } else {
                    lastSaved = state
                    if let resultRevision, resultRevision <= state.revision {
                        self.resultRevision = nil
                        settlingResult = false
                    }
                }
            } catch {
                // All queued changes are represented in the most recent
                // complete snapshot. Freeze the input before trying again.
                pendingWrites.removeAll()
                saveError = resetting
                    ? "Data could not be reset. Please try again."
                    : "Progress couldn’t be saved."
                return
            }
        }
    }

    func retrySave() {
        guard saveError != nil, !saving else { return }
        saveError = nil
        enqueue(resetCandidate ?? progress)
    }

    /// Called only after the user confirms losing the changes since the
    /// last successful write. A discarded revision is never reused.
    func discardChanges() {
        guard saveError != nil, !saving else { return }
        resetCandidate = nil
        resultRevision = nil
        settlingResult = false
        progress = lastSaved
        saveError = nil
    }

    /// Entered after the Reset All Data confirmation. Until the replacement
    /// is durable the previous UI, settings and progress remain intact.
    func reset() {
        guard canReset, !saving, saveError == nil, catalog != nil else { return }
        openingRequest = nil
        latestRevision += 1
        var fresh = TrailProgress()
        fresh.revision = latestRevision
        resetCandidate = fresh
        enqueue(fresh)
    }
}
