import Foundation

/// Derive every unlock from a winning record or an explicit repair. Map,
/// restoration and the Play button all use these same dependency checks.
nonisolated extension TrailProgress {
    func isOpen(_ yard: Yard, chapters: [Chapter]) -> Bool {
        let chapterID = yard.chapterID
        guard let index = chapters.firstIndex(where: { $0.id == chapterID }) else {
            return false
        }
        if index > 0, !completed(chapters[index - 1].id + "-F2") {
            return false
        }

        func finished(_ node: String) -> Bool {
            completed(chapterID + "-" + node)
        }

        switch yard.node {
        case "I1":
            return true
        case "I2":
            return finished("I1")
        case "I3":
            return finished("I2")
        case "I4":
            return finished("I3")

        case "A1", "B1":
            let branch = String(yard.node.prefix(1))
            return finished("I4") && repairs(chapterID).contains(branch)
        case "A2":
            return finished("A1")
        case "A3":
            return finished("A2")
        case "B2":
            return finished("B1")
        case "B3":
            return finished("B2")

        case "F1":
            return finished("A3") && finished("B3")
        case "F2":
            return finished("F1")

        case "XA":
            return finished("A3")
        case "XB":
            return finished("B3")
        case "XF":
            return finished("F2")
        default:
            return false
        }
    }

    /// The two repairs are separate commitments. Beating the first branch
    /// makes the second repair available, but doesn't install the part.
    func mayRepair(_ chapterID: String) -> Bool {
        guard completed(chapterID + "-I4") else { return false }
        let installed = repairs(chapterID)
        switch installed.count {
        case 0:
            return true
        case 1:
            return completed(chapterID + "-" + installed[0] + "3")
        default:
            return false
        }
    }

    func displayNumber(for yard: Yard) -> Int {
        switch yard.node {
        case "I1": return 1
        case "I2": return 2
        case "I3": return 3
        case "I4": return 4
        case "F1": return 11
        case "F2": return 12
        case "A1", "A2", "A3", "B1", "B2", "B3":
            guard let choice = repairs(yard.chapterID).first,
                  let offset = Int(yard.node.dropFirst()) else {
                return 0
            }
            return (yard.node.hasPrefix(choice) ? 4 : 7) + offset
        default:
            return 0
        }
    }

    func firstUnfinishedNode(in chapterID: String) -> String? {
        let prefix = chapterID + "-"
        for node in ["I1", "I2", "I3", "I4"] where !completed(prefix + node) {
            return prefix + node
        }
        let branches = repairs(chapterID)
        for branch in branches {
            for index in 1...3 {
                let id = prefix + branch + String(index)
                if !completed(id) { return id }
            }
        }
        guard branches.count == 2 else { return nil }
        if !completed(prefix + "F1") { return prefix + "F1" }
        if !completed(prefix + "F2") { return prefix + "F2" }
        return nil
    }
}

extension TrailStore {
    func isOpen(_ yard: Yard) -> Bool {
        progress.isOpen(yard, chapters: chapters)
    }

    func number(_ yard: Yard) -> Int {
        progress.displayNumber(for: yard)
    }

    func win(_ yard: Yard) -> TrailWin? {
        progress.campaignByID[yard.id]?.win
    }

    func attempt(_ yard: Yard) -> TrailAttempt? {
        progress.campaignByID[yard.id]?.attempt
    }

    func attempts(_ yard: Yard) -> Int {
        progress.campaignByID[yard.id]?.attempts ?? 0
    }

    func repairs(_ chapterID: String) -> [String] {
        progress.repairs(chapterID)
    }

    var currentChapter: Chapter? {
        chapters.first { !progress.completed($0.id + "-F2") } ?? chapters.last
    }

    var nextYard: Yard? {
        guard let chapter = currentChapter,
              let id = progress.firstUnfinishedNode(in: chapter.id) else {
            return nil
        }
        return yard(id)
    }

    var needsRepair: Bool {
        guard let chapter = currentChapter else { return false }
        return progress.mayRepair(chapter.id)
    }

    func repair(_ chapterID: String, branch: String) {
        guard chapterID == currentChapter?.id,
              branch == "A" || branch == "B",
              progress.mayRepair(chapterID),
              !repairs(chapterID).contains(branch) else {
            return
        }
        commit { state in
            state.repairsByChapter[chapterID, default: []].append(branch)
        }
    }

    var completed: Int {
        progress.campaignByID.values.lazy.filter { $0.win != nil }.count
    }

    var storyCount: Int {
        yards.lazy.filter { !$0.isSide && self.progress.completed($0.id) }.count
    }

    var pendingSunrise: Bool {
        progress.pendingSunrise
    }

    func acknowledgeSunrise() {
        guard pendingSunrise else { return }
        commit { $0.pendingSunrise = false }
    }
}
