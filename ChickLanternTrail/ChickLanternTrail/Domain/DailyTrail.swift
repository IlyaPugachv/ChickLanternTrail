import Foundation

/// A Daily key is a civil day in the player's time zone when the card opens.
/// Rebuild that day in UTC for arithmetic. DST and a change of time zone
/// cannot shorten an already assigned challenge or change its seed.
nonisolated struct TrailDay: Hashable, Codable, Sendable {
    let key: String
    let ordinal: Int

    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }

    private static func key(for date: Date, in calendar: Calendar) -> String {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        return String(
            format: "%04d-%02d-%02d",
            components.year ?? 0,
            components.month ?? 0,
            components.day ?? 0
        )
    }

    static func localKey(now: Date = Date()) -> String {
        var local = Calendar(identifier: .gregorian)
        local.timeZone = .current
        return key(for: now, in: local)
    }

    init?(key: String) {
        let parts = key.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3,
              let year = Int(parts[0]), (1...9999).contains(year),
              let month = Int(parts[1]), (1...12).contains(month),
              let day = Int(parts[2]), (1...31).contains(day) else { return nil }

        let calendar = Self.calendar
        let dateParts = DateComponents(year: year, month: month, day: day)
        guard let date = calendar.date(from: dateParts),
              Self.key(for: date, in: calendar) == key,
              let ordinal = calendar.dateComponents(
                [.day],
                from: Date(timeIntervalSinceReferenceDate: 0),
                to: date
              ).day else { return nil }

        self.key = key
        self.ordinal = ordinal
    }

    var yesterday: String? {
        let calendar = Self.calendar
        guard let date = calendar.date(
            byAdding: .day,
            value: ordinal - 1,
            to: Date(timeIntervalSinceReferenceDate: 0)
        ) else { return nil }
        return Self.key(for: date, in: calendar)
    }

    private func modulo(_ value: Int, _ divisor: Int) -> Int {
        let remainder = value % divisor
        return remainder >= 0 ? remainder : remainder + divisor
    }

    func choose(in yards: [Yard], progress: TrailProgress) -> DailyChallenge? {
        // Keep catalogue order even on a B-first farm. Never sort saved
        // dictionary keys, which would give a different puzzle of the day.
        var pool = yards.filter { progress.completed($0.id) }
        guard !pool.isEmpty else { return nil }
        if pool.count > 1, let yesterday,
           let previous = progress.dailyByDate[yesterday] {
            pool.removeAll { $0.id == previous.yardID }
        }
        let yard = pool[modulo(ordinal, pool.count)]
        guard let prefix = seed(in: yard) else { return nil }
        return DailyChallenge(yardID: yard.id, prefix: prefix)
    }

    func seed(in yard: Yard) -> [Int]? {
        guard !yard.routes.isEmpty else { return nil }
        // Swift integer division truncates toward zero. Removing the positive
        // remainder first also gives floor(D/3) for dates before 2001.
        let remainder = modulo(ordinal, 3)
        let routeIndex = modulo((ordinal - remainder) / 3, yard.routes.count)
        let route = yard.routes[routeIndex]
        let moves = min(route.count - 3, route.count / 4 + remainder)
        guard moves >= 0 else { return nil }
        return TrailDirection.cells(start: yard.start, route: String(route.prefix(moves)))
    }
}

extension TrailStore {
    var today: String {
        TrailDay.localKey()
    }

    var activeDay: String? {
        progress.activeDaily?.dayKey
    }

    var stamps: Set<String> {
        Set(progress.dailyByDate.compactMap { key, challenge in
            challenge.stamped ? key : nil
        })
    }

    /// Opening a card pins a selection without affecting an active Daily
    /// on another date. Replacement requires its own confirmed command.
    func prepareToday() {
        let key = today
        guard progress.dailyByDate[key] == nil,
              let day = TrailDay(key: key),
              let challenge = day.choose(in: yards, progress: progress) else {
            return
        }
        commit { state in
            state.dailyByDate[key] = challenge
        }
    }

    func dailyYard(_ day: String) -> Yard? {
        guard let id = progress.dailyByDate[day]?.yardID else { return nil }
        return yard(id)
    }

    func dailyPrefix(_ day: String) -> [Int] {
        progress.dailyByDate[day]?.prefix ?? []
    }

    func dailyAttempt(_ day: String) -> TrailAttempt? {
        guard let active = progress.activeDaily, active.dayKey == day else {
            return nil
        }
        return active.attempt
    }

    func dailyWin(_ day: String) -> TrailWin? {
        progress.dailyByDate[day]?.win
    }

    func dailyAttempts(_ day: String) -> Int {
        progress.dailyByDate[day]?.attempts ?? 0
    }

    func abandonDaily() {
        guard activeDay != nil else { return }
        commit { $0.activeDaily = nil }
    }
}
