import SwiftUI

struct TrailSettings: View {
    @Environment(TrailRouter.self) private var router
    @Environment(TrailStore.self) private var store
    @Environment(TrailLaunch.self) private var launch
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var type
    @State private var choosingTopic = false
    @State private var askFeedback = 0
    @State private var confirmingReset = false

    private var versionInfo: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        return [version.map { "Version \($0)" }, build.map { "Build \($0)" }]
            .compactMap { $0 }
            .joined(separator: " • ")
    }

    var body: some View {
        ScrollViewReader { reader in
            VStack(spacing: 0) {
                JournalHeading(title: "Settings", icon: "cltSettings", help: showFeedback)
                ScrollView {
                    VStack(spacing: 17) {
                        settingsGroup("Feedback", symbol: "waveform") {
                            FeedbackSwitches(context: "settings")
                        }
                        .id("feedback")
                        settingsGroup("Guide", symbol: "book.closed.fill") {
                            guidance
                        }
                        settingsGroup("Game Data", symbol: "archivebox.fill") {
                            gameData
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 26)
                }
                .scrollIndicators(.hidden)
            }
            .onAppear {
                if store.guideTips && !store.hasSeen("settings") {
                    askFeedback += 1
                }
            }
            .task(id: askFeedback) {
                guard askFeedback > 0 else { return }
                withAnimation(.easeOut(duration: reduced ? 0 : 0.21)) {
                    reader.scrollTo("feedback", anchor: .top)
                }
                try? await Task.sleep(for: .milliseconds(310))
                guard !Task.isCancelled, router.top == .settings,
                      !confirmingReset, !choosingTopic else { return }
                router.explain("settings.sound", text: "Sounds and haptics work separately.",
                               secondary: "settings.haptics")
                store.markSeen("settings")
            }
            .onChange(of: choosingTopic) {
                if choosingTopic {
                    withAnimation(.easeOut(duration: reduced ? 0 : 0.24)) {
                        reader.scrollTo("topics", anchor: .center)
                    }
                }
            }
        }
        .frame(maxWidth: 620, maxHeight: .infinity)
        .foregroundStyle(Color.cream)
        .frame(maxWidth: .infinity)
        .background { JournalBinding() }
        .alert("Reset all data?", isPresented: $confirmingReset) {
            Button("Cancel", role: .cancel) { TrailFeedback.play(.tap) }
            Button("Reset", role: .destructive) {
                guard store.canReset, !store.saving, store.saveError == nil else { return }
                store.reset()
            }
        } message: {
            Text("This removes your repairs, chicks, routes, daily stamps and settings. This can’t be undone.")
        }
    }

    private func settingsGroup<Content: View>(
        _ title: String, symbol: String, @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Label(title, systemImage: symbol)
                .font(.system(.title3, design: .serif, weight: .semibold))
                .foregroundStyle(Color.brass)
                .accessibilityAddTraits(.isHeader)
            Divider().overlay(Color.brass.opacity(0.42))
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(17)
        .nightPanel(20)
    }

    @ViewBuilder private var guidance: some View {
        Toggle(isOn: Binding(
            get: { store.guideTips },
            set: { enabled in
                guard enabled != store.guideTips else { return }
                askFeedback = 0
                router.dismissTip()
                store.guideTips = enabled
                TrailFeedback.play(.toggle)
            }
        )) {
            Label("Guide Tips", systemImage: store.guideTips ? "lightbulb.fill" : "lightbulb")
        }
        .tint(Color.brass)
        .font(.body.weight(.medium))
        .frame(minHeight: 44)
        .accessibilityHint("Show or hide automatic tips. You can always ask Pip.")
        Text("You can still ask Pip and open Rules when tips are off.")
            .font(.footnote)
            .foregroundStyle(Color.cream.opacity(0.86))
            .fixedSize(horizontal: false, vertical: true)

        Divider().overlay(Color.brass.opacity(0.28))

        Button {
            askFeedback = 0
            router.push(.lesson)
        } label: {
            settingsRow("How to Play", icon: "cltPlay")
        }

        Button {
            router.dismissTip()
            askFeedback = 0
            withAnimation(.easeInOut(duration: reduced ? 0.15 : 0.23)) {
                choosingTopic.toggle()
            }
        } label: {
            settingsRow("Ask Pip", icon: "cltPip", expanded: choosingTopic)
        }
        .accessibilityValue(choosingTopic ? "Expanded" : "Collapsed")
        if choosingTopic {
            topicPicker
                .transition(reduced ? .opacity : .move(edge: .top).combined(with: .opacity))
                .id("topics")
        }

        Divider().overlay(Color.brass.opacity(0.28))

        Button {
            askFeedback = 0
            router.dismissTip()
            launch.openSettingsGuide()
        } label: {
            settingsRow("Trail Guide", icon: "cltMap")
        }

        if let privacyURL = TrailResources.privacyURL {
            Button {
                askFeedback = 0
                router.dismissTip()
                openURL(privacyURL)
            } label: {
                settingsRow("Privacy Policy", icon: "cltGate")
            }
            .accessibilityHint("Opens in your browser")
        }
    }

    private func settingsRow(_ title: String, icon: String, expanded: Bool? = nil) -> some View {
        HStack(spacing: 10) {
            Image(icon)
                .resizable()
                .scaledToFit()
                .frame(width: 31, height: 31)
                .accessibilityHidden(true)
            Text(title)
                .font(.body.weight(.medium))
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 3)
            Image(systemName: expanded == nil ? "chevron.forward" : "chevron.down")
                .font(.subheadline.bold())
                .foregroundStyle(Color.brass)
                .rotationEffect(.degrees(expanded == true ? 180 : 0))
                .accessibilityHidden(true)
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }

    private var topicPicker: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: type >= .xxLarge ? 1 : 2)
        return VStack(alignment: .leading, spacing: 9) {
            Text("Where would you like a hand?")
                .font(.callout.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(GuideTopic.allCases, id: \.self) { topic in
                    Button { present(topic) } label: {
                        Label(topic.rawValue, systemImage: topic.symbol)
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(Color.cream)
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .background(Color.ink, in: RoundedRectangle(cornerRadius: 13))
                            .overlay {
                                RoundedRectangle(cornerRadius: 13)
                                    .stroke(Color.brass.opacity(0.62))
                            }
                    }
                }
            }
        }
        .padding(.bottom, 8)
    }

    @ViewBuilder private var gameData: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Saved on this device only.")
                .font(.body.weight(.medium))
            if !versionInfo.isEmpty {
                Text(versionInfo)
                    .monospacedDigit()
            }
            Text("90 offline puzzles in six chapters.")
        }
        .fixedSize(horizontal: false, vertical: true)
        .font(.subheadline)
        Divider().overlay(Color.brass.opacity(0.28))
        Button {
            guard !confirmingReset, !store.saving, store.canReset else { return }
            askFeedback = 0
            router.dismissTip()
            TrailFeedback.play(.caution)
            confirmingReset = true
        } label: {
            Label("Reset All Data", systemImage: "trash")
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.coral)
                .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(TrailPressStyle(silent: true))
        .disabled(!store.canReset || store.saving || store.saveError != nil)
        .accessibilityHint("Review what will be removed before resetting.")
    }

    private func showFeedback() {
        withAnimation(.easeOut(duration: 0.16)) { choosingTopic = false }
        askFeedback += 1
    }

    private func present(_ topic: GuideTopic) {
        if topic == .settings {
            showFeedback()
            return
        }
        router.returnToGuide = true
        router.helpRequest = topic.rawValue.lowercased()
        switch topic {
        case .farm: router.home()
        case .map: router.home(to: .map(nil))
        case .flock: router.home(to: .flock)
        case .settings: break
        }
    }
}

private enum GuideTopic: String, CaseIterable {
    case farm = "Farm"
    case map = "Map"
    case flock = "Flock"
    case settings = "Settings"

    var symbol: String {
        switch self {
        case .farm: "house.fill"
        case .map: "map.fill"
        case .flock: "book.fill"
        case .settings: "gearshape.fill"
        }
    }
}

struct FeedbackSwitches: View {
    @Environment(TrailStore.self) private var store
    @Environment(TrailRouter.self) private var router
    let context: String

    var body: some View {
        VStack(spacing: 4) {
            Toggle(isOn: Binding(get: { store.sound }, set: setSound)) {
                Label("Sound", systemImage: store.sound ? "speaker.wave.2.fill" : "speaker.slash")
            }
            .frame(minHeight: 44)
            .pipTarget(context + ".sound")
            Toggle(isOn: Binding(get: { store.haptics }, set: setHaptics)) {
                Label("Haptics", systemImage: "hand.tap")
            }
            .frame(minHeight: 44)
            .pipTarget(context + ".haptics")
        }
        .tint(Color.brass)
        .font(.body.weight(.medium))
    }

    private func setSound(_ enabled: Bool) {
        guard enabled != store.sound else { return }
        router.dismissTip()
        store.sound = enabled
        TrailFeedback.configure(sound: store.sound, haptics: store.haptics)
        if enabled { TrailFeedback.play(.tap) }
    }

    private func setHaptics(_ enabled: Bool) {
        guard enabled != store.haptics else { return }
        router.dismissTip()
        store.haptics = enabled
        TrailFeedback.configure(sound: store.sound, haptics: store.haptics)
        if enabled { TrailFeedback.play(.toggle) }
    }
}
