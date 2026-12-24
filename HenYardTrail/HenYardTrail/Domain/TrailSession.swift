import Foundation

/// A move in either player-controlled mode runs through one command path.
/// Practice and Replay operate on their own path in memory. They do not have
/// a record here and cannot hand out rescues, stamps or victory effects.
extension TrailStore {
    @discardableResult
    func step(_ cell: Int, in yard: Yard, day: String? = nil) -> String? {
        guard acceptsChanges else {
            return saveError ?? "Please wait for the farm to open."
        }
        guard !settlingResult else { return "Saving your result." }
        guard let session = playableRecord(yard, day: day) else {
            return day == nil ? "This yard is locked." : "Open this trail from Daily Trail."
        }

        var record = session.record
        let now = Date()
        let revision = nextRevision
        var attempt = record.attempt ?? TrailAttempt(
            seed: session.seed,
            now: now,
            revision: revision
        )
        if let failure = attempt.failure { return failure }
        if let reason = TrailRules.rejection(yard: yard, path: attempt.path, to: cell) {
            return reason
        }

        if !attempt.hasStarted {
            record.attempts += 1
        }
        attempt.takeStep(cell, in: yard, now: now, revision: revision)

        let won = TrailRules.won(yard: yard, path: attempt.path)
        if won {
            record.win = TrailWin(
                path: attempt.path,
                undoCount: attempt.undoCount,
                firstAt: record.win?.firstAt ?? now,
                lastAt: now
            )
            record.attempt = nil
        } else {
            record.attempt = attempt
        }

        commit(result: won || attempt.failure != nil) { state in
            state.save(record, for: yard, day: day)
        }
        return nil
    }

    func undo(_ yard: Yard, day: String? = nil) {
        guard acceptsChanges, !settlingResult,
              let session = playableRecord(yard, day: day),
              var attempt = session.record.attempt,
              attempt.path.count > session.seed.count else {
            return
        }

        attempt.undo(now: Date(), revision: nextRevision)
        var record = session.record
        record.attempt = attempt
        commit { state in
            state.save(record, for: yard, day: day)
        }
    }

    func restart(_ yard: Yard, day: String? = nil) {
        guard acceptsChanges, !settlingResult,
              let session = playableRecord(yard, day: day),
              session.record.attempt != nil else {
            return
        }

        var record = session.record
        record.attempt = nil
        commit { state in
            state.save(record, for: yard, day: day)
        }
    }

    private func playableRecord(
        _ board: Yard,
        day: String?
    ) -> (record: TrailRecord, seed: [Int])? {
        // Match the catalogue value as well as its ID. A lesson can use the
        // same grid as a campaign yard with a temporary chick or gate.
        guard onboardingComplete, yard(board.id) == board,
              isOpen(board),
              let record = progress.record(for: board, day: day) else {
            return nil
        }
        guard let day else { return (record, [board.start]) }
        if let activeDay, activeDay != day { return nil }

        let seed = dailyPrefix(day)
        guard seed.first == board.start else { return nil }
        return (record, seed)
    }
}
