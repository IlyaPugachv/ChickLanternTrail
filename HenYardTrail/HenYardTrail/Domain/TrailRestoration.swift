import Foundation

/// Checks a decoded save before any view can consume it. Corrupt records
/// fail the whole read. Recovery is an explicit user decision, never a
/// partial repair that can erase old attempts or unlock new chapters.
nonisolated struct TrailRestoration: Sendable {
    private let state: TrailProgress
    private let chapters: [Chapter]
    private let yards: [String: Yard]

    init(state: TrailProgress, catalog: TrailCatalog) {
        self.state = state
        chapters = catalog.chapters
        yards = catalog.byID
    }

    var isValid: Bool {
        guard state.schemaVersion == TrailProgress.version,
              state.catalogVersion == TrailCatalog.version,
              state.revision >= 0,
              state.revision < Int.max / 2 else {
            return false
        }
        if state.pendingSunrise && !state.completed("C6-F2") { return false }
        if !state.onboardingComplete {
            guard state.campaignByID.isEmpty,
                  state.repairsByChapter.isEmpty,
                  state.dailyByDate.isEmpty,
                  state.activeDaily == nil else {
                return false
            }
        }
        return validRepairs() && validCampaign() && validDaily()
    }

    private func validRepairs() -> Bool {
        for (chapterID, branches) in state.repairsByChapter {
            guard chapters.contains(where: { $0.id == chapterID }),
                  branches.count <= 2,
                  branches.allSatisfy({ $0 == "A" || $0 == "B" }),
                  Set(branches).count == branches.count else {
                return false
            }
            guard let first = branches.first else { continue }
            guard state.completed(chapterID + "-I4") else { return false }
            if branches.count == 2, !state.completed(chapterID + "-" + first + "3") {
                return false
            }
        }
        return true
    }

    private func validCampaign() -> Bool {
        for (id, record) in state.campaignByID {
            guard let yard = yards[id],
                  state.isOpen(yard, chapters: chapters),
                  record.attempts > 0,
                  validCount(record.attempts, win: record.win, attempt: record.attempt) else {
                return false
            }

            let seed = [yard.start]
            if let win = record.win, !validWin(win, in: yard, seed: seed) {
                return false
            }
            if let attempt = record.attempt, !validAttempt(attempt, in: yard, seed: seed) {
                return false
            }
        }
        return true
    }

    private func validDaily() -> Bool {
        for (key, challenge) in state.dailyByDate {
            // Validate the pinned ID and seed, never rebuild the historical
            // pool using today's completed yards. It may have grown since.
            guard let day = TrailDay(key: key),
                  let yard = yards[challenge.yardID],
                  state.completed(yard.id),
                  day.seed(in: yard) == challenge.prefix else {
                return false
            }

            let active = state.activeDaily
            let attempt = active?.dayKey == key ? active?.attempt : nil
            guard validCount(challenge.attempts, win: challenge.win, attempt: attempt) else {
                return false
            }
            if let win = challenge.win,
               !validWin(win, in: yard, seed: challenge.prefix) {
                return false
            }
        }

        guard let active = state.activeDaily else { return true }
        guard let challenge = state.dailyByDate[active.dayKey],
              active.seedCount == challenge.prefix.count,
              let yard = yards[challenge.yardID] else {
            return false
        }
        return validAttempt(active.attempt, in: yard, seed: challenge.prefix)
    }

    private func validCount(
        _ count: Int,
        win: TrailWin?,
        attempt: TrailAttempt?
    ) -> Bool {
        // A dropped attempt can leave a positive counter and no records.
        // An unfinished replay and a victory require at least two attempts.
        let minimum = (win == nil ? 0 : 1) + (attempt == nil ? 0 : 1)
        return count >= minimum && count <= state.revision
    }

    private func validAttempt(_ attempt: TrailAttempt, in yard: Yard, seed: [Int]) -> Bool {
        guard attempt.hasStarted,
              attempt.revision > 0,
              attempt.revision <= state.revision,
              attempt.undoCount >= 0,
              attempt.undoCount <= attempt.revision,
              attempt.path.starts(with: seed),
              attempt.path.count > seed.count || attempt.undoCount > 0,
              TrailRules.validPath(attempt.path, in: yard),
              !TrailRules.won(yard: yard, path: attempt.path) else {
            return false
        }

        let failure = TrailRules.failure(yard: yard, path: attempt.path)
        let expected: TrailAttempt.Status = failure == nil ? .active : .failed
        return attempt.status == expected && attempt.failure == failure
    }

    private func validWin(_ win: TrailWin, in yard: Yard, seed: [Int]) -> Bool {
        // Dates are wall clock values. A player may set the clock back or
        // travel, so chronological order must not invalidate a legal path.
        win.undoCount >= 0
            && win.undoCount <= state.revision
            && win.path.starts(with: seed)
            && TrailRules.validPath(win.path, in: yard)
            && TrailRules.won(yard: yard, path: win.path)
    }
}
