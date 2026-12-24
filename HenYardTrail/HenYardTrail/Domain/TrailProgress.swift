import Foundation

nonisolated struct TrailPreferences: Codable, Hashable, Sendable {
    var sound = false
    var haptics = true
    var guideTips = true
}

nonisolated struct TrailAttempt: Codable, Hashable, Sendable {
    nonisolated enum Status: String, Codable, Hashable, Sendable {
        case active
        case failed
    }

    var path: [Int]
    var undoCount = 0
    var failure: String?
    var status = Status.active
    var hasStarted = false
    var updatedAt: Date
    var revision: Int

    init(seed: [Int], now: Date, revision: Int) {
        path = seed
        updatedAt = now
        self.revision = revision
    }

    mutating func takeStep(_ cell: Int, in yard: Yard, now: Date, revision: Int) {
        path.append(cell)
        hasStarted = true
        failure = TrailRules.failure(yard: yard, path: path)
        status = failure == nil ? .active : .failed
        updatedAt = now
        self.revision = revision
    }

    mutating func undo(now: Date, revision: Int) {
        // Scores count actions, not the current path length. Reaching the
        // seed by undoing every step does not create another attempt.
        path.removeLast()
        status = .active
        failure = nil
        undoCount += 1
        updatedAt = now
        self.revision = revision
    }
}

nonisolated struct TrailWin: Codable, Hashable, Sendable {
    let path: [Int]
    let undoCount: Int
    let firstAt: Date
    let lastAt: Date
}

/// One entry per campaign yard. A previously completed yard can also have
/// its own unfinished replay. Restart never removes that earlier success.
nonisolated struct TrailRecord: Codable, Hashable, Sendable {
    var attempts = 0
    var win: TrailWin?
    var attempt: TrailAttempt?
}

nonisolated struct DailyChallenge: Codable, Hashable, Sendable {
    let yardID: String
    let prefix: [Int]
    var attempts = 0
    var win: TrailWin?

    var stamped: Bool { win != nil }
}

nonisolated struct DailyAttempt: Codable, Hashable, Sendable {
    let dayKey: String
    let seedCount: Int
    let attempt: TrailAttempt
}

nonisolated struct TrailProgress: Codable, Hashable, Sendable {
    static let version = 1

    var schemaVersion = TrailProgress.version
    var catalogVersion = TrailCatalog.version
    var revision = 0
    var onboardingComplete = false
    var preferences = TrailPreferences()
    var seenTips: Set<String> = []

    var repairsByChapter: [String: [String]] = [:]
    var campaignByID: [String: TrailRecord] = [:]
    var dailyByDate: [String: DailyChallenge] = [:]
    var activeDaily: DailyAttempt?
    var pendingSunrise = false

    func completed(_ id: String) -> Bool {
        campaignByID[id]?.win != nil
    }

    func repairs(_ chapterID: String) -> [String] {
        repairsByChapter[chapterID] ?? []
    }

    func record(for yard: Yard, day: String?) -> TrailRecord? {
        guard let day else { return campaignByID[yard.id] ?? TrailRecord() }
        guard let challenge = dailyByDate[day], challenge.yardID == yard.id else {
            return nil
        }
        let current = activeDaily?.dayKey == day ? activeDaily?.attempt : nil
        return TrailRecord(
            attempts: challenge.attempts,
            win: challenge.win,
            attempt: current
        )
    }

    /// Campaign and Daily share the exact same move handling. Only this
    /// projection distinguishes their ownership of stats and saved routes.
    mutating func save(_ record: TrailRecord, for yard: Yard, day: String?) {
        guard let day else {
            let firstVictory = !completed(yard.id) && record.win != nil
            campaignByID[yard.id] = record
            if yard.id == "C6-F2" && firstVictory {
                pendingSunrise = true
            }
            return
        }

        guard var challenge = dailyByDate[day], challenge.yardID == yard.id else {
            return
        }
        challenge.attempts = record.attempts
        challenge.win = record.win
        dailyByDate[day] = challenge
        if let attempt = record.attempt {
            activeDaily = DailyAttempt(
                dayKey: day,
                seedCount: challenge.prefix.count,
                attempt: attempt
            )
        } else if activeDaily?.dayKey == day {
            activeDaily = nil
        }
    }
}
