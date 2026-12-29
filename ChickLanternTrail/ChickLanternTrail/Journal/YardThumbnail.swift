import SwiftUI

/// A catalogue thumbnail only ever receives the player's own trail or a Daily seed.
struct YardThumbnail: View {
    let yard: Yard
    var path: [Int] = []
    var focus: YardRule? = nil
    var dailyBoundary: Int? = nil
    var dailyGuide = false
    var showsPip = false

    private var current: Int { path.last ?? yard.start }
    private var description: String {
        let start = "Start at row \(yard.start / 10), column \(yard.start % 10)."
        let gate = "Gate at row \(yard.gate / 10), column \(yard.gate % 10)."
        let visited = max(1, path.count)
        return "\(yard.size) by \(yard.size). \(start) \(gate) \(visited) of \(yard.total) tiles visited."
    }

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            let grid = BoardGrid(count: yard.size, side: side)
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: grid.pitch * 0.2)
                    .fill(Color.ink)
                ForEach(grid.cells, id: \.self) { cell in
                    tile(cell, grid: grid)
                }
                trail(grid)
                YardSigns(
                    rules: yard.rules, path: path.isEmpty ? [yard.start] : path, grid: grid,
                    emphasized: focus.flatMap { yard.rules.firstIndex(of: $0) }
                )
                .frame(width: side, height: side)
                if let chick = yard.chick, !path.contains(chick.cell) {
                    sprite("cltChick", at: chick.cell, grid: grid)
                }
                sprite("cltGate", at: yard.gate, grid: grid)
                sprite(showsPip ? "cltPip" : "cltHen", at: current, grid: grid)
                if let dailyBoundary {
                    if let boundary = path.firstIndex(of: dailyBoundary) {
                        ForEach(path.prefix(boundary), id: \.self) { cell in
                            Image("cltFeather")
                                .resizable()
                                .scaledToFit()
                                .frame(width: grid.pitch * 0.39, height: grid.pitch * 0.39)
                                .position(grid.center(cell))
                        }
                    }
                    RoundedRectangle(cornerRadius: grid.pitch * 0.14)
                        .trim(from: 0.1, to: 0.91)
                        .stroke(Color.brass, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .frame(width: grid.pitch * 0.92, height: grid.pitch * 0.92)
                        .journalTipTarget("daily", when: dailyGuide)
                        .position(grid.center(dailyBoundary))
                }
            }
            .frame(width: side, height: side)
            .position(x: proxy.size.width * 0.5, y: proxy.size.height * 0.5)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(description)
    }

    private func tile(_ cell: Int, grid: BoardGrid) -> some View {
        let blocked = yard.blocked.contains(cell)
        let active = focus?.cells.contains(cell) == true
        let traversed = path.contains(cell)
        return Image(blocked ? "cltRock" : "cltTile")
            .resizable()
            .scaledToFit()
            .brightness(traversed ? -0.23 : 0)
            .opacity(focus == nil || active ? 1 : 0.44)
            .frame(width: grid.pitch * 0.95, height: grid.pitch * 0.95)
            .overlay {
                if active {
                    RoundedRectangle(cornerRadius: grid.pitch * 0.15)
                        .strokeBorder(Color.lagoon, lineWidth: 2)
                }
            }
            .position(grid.center(cell))
    }

    private func trail(_ grid: BoardGrid) -> some View {
        Path { line in
            guard let start = path.first else { return }
            line.move(to: grid.center(start))
            for cell in path.dropFirst() {
                line.addLine(to: grid.center(cell))
            }
        }
        .stroke(Color.cream, style: StrokeStyle(
            lineWidth: grid.pitch * (dailyBoundary == nil ? 0.13 : 0.09),
            lineCap: .round, lineJoin: .round
        ))
        .shadow(color: .black, radius: 1)
    }

    private func sprite(_ image: String, at cell: Int, grid: BoardGrid) -> some View {
        Image(image)
            .resizable()
            .scaledToFit()
            .frame(width: grid.pitch * 0.88, height: grid.pitch * 0.88)
            .shadow(color: .black.opacity(0.5), radius: 1.5, y: 1)
            .position(grid.center(cell))
    }
}

struct YardPreview: View {
    @Environment(TrailRouter.self) private var router
    @Environment(TrailStore.self) private var store
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.accessibilityReduceMotion) private var reduced
    let level: Yard
    var close: () -> Void
    @State private var rule: YardRule?

    var body: some View {
        VStack(spacing: 11) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(store.journalLabel(level))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(JournalPaper.sienna)
                    Text(level.title)
                        .font(.system(.title2, design: .serif, weight: .bold))
                        .accessibilityAddTraits(.isHeader)
                }
                Spacer(minLength: 4)
                Button(action: close) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title2)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Close preview")
            }
            let layout = type >= .xxLarge
                ? AnyLayout(VStackLayout(spacing: 12))
                : AnyLayout(HStackLayout(spacing: 14))
            layout {
                YardThumbnail(yard: level, path: store.attempt(level)?.path ?? [], focus: rule)
                    .frame(width: type >= .xxLarge ? 148 : 112)
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 5) {
                        if store.win(level) != nil {
                            Image(systemName: "checkmark.seal.fill")
                                .accessibilityLabel("Completed")
                        }
                        Text(store.journalStatus(level))
                    }
                    .font(.headline)
                    .foregroundStyle(JournalPaper.spruce)
                    Text("\(level.size) × \(level.size) • \(level.total) tiles")
                        .font(.subheadline)
                    if let chick = level.chick {
                        HStack(spacing: 4) {
                            Image("cltChick")
                                .resizable()
                                .scaledToFit()
                                .frame(width: 25, height: 25)
                                .accessibilityHidden(true)
                            Text(chick.name)
                                .font(.subheadline.weight(.medium))
                        }
                    }
                    if level.rules.isEmpty {
                        Label("Gate last", systemImage: "flag.checkered")
                            .font(.subheadline)
                    } else {
                        ForEach(level.rules.indices, id: \.self) { index in
                            ruleChip(level.rules[index])
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let rule {
                Text(TrailRules.tip(for: rule, path: store.attempt(level)?.path ?? [level.start]))
                    .font(.callout.weight(.medium))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .transition(.opacity)
            }
            if let reason = store.journalRequirement(for: level) {
                Label(reason, systemImage: "lock.fill")
                    .font(.callout.weight(.medium))
                    .frame(maxWidth: .infinity, alignment: .leading)
                if store.needsRepair, level.chapterID == store.currentChapter?.id {
                    TrailButton("Repair") {
                        router.repairBranch = String(level.isSide ? level.node.suffix(1) : level.node.prefix(1))
                        router.push(.repair)
                    }
                    .disabled(store.saving)
                }
            } else {
                if let reason = store.attempt(level)?.failure {
                    Text(reason + " Undo is available.")
                        .font(.callout.weight(.medium))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                TrailButton(store.journalAction(level), icon: "cltPlay") {
                    router.push(.yard(level.id, nil))
                }
                .disabled(store.saving)
                if store.win(level) != nil {
                    JournalReplayButton(yard: level)
                }
            }
        }
        .padding(18)
        .modifier(JournalLeaf())
        .id(level.id)
    }

    private func ruleChip(_ item: YardRule) -> some View {
        let selected = item == rule
        return Button {
            withAnimation(.easeOut(duration: reduced ? 0.14 : 0.19)) {
                rule = selected ? nil : item
            }
        } label: {
            Label(item.title, systemImage: RuleMarks(rule: item, path: [level.start]).symbol)
                .font(.subheadline.bold())
                .multilineTextAlignment(.leading)
                .padding(.horizontal, 9)
                .frame(minHeight: 44)
                .foregroundStyle(selected ? Color.cream : JournalPaper.umber)
                .background(selected ? JournalPaper.spruce : JournalPaper.edge, in: RoundedRectangle(cornerRadius: 10))
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityHint("Show the rule on the miniature.")
    }
}
