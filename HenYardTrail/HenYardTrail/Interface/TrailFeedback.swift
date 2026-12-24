import AVFoundation
import UIKit

@MainActor
enum TrailFeedback {
    enum Event: String, CaseIterable {
        case tap
        case toggle
        case step
        case undo
        case mechanism
        case chick
        case blocked
        case caution
        case fail
        case finish
        case repair
        case feather

        var priority: Int {
            switch self {
            case .tap: 0
            case .toggle, .step: 1
            case .undo, .mechanism, .blocked: 2
            case .chick, .repair, .feather: 3
            case .fail, .finish, .caution: 4
            }
        }

        var volume: Float {
            switch self {
            case .step: 0.35
            case .tap, .toggle, .blocked: 0.46
            case .fail, .caution: 0.52
            default: 0.68
            }
        }
    }

    private static let soft = UIImpactFeedbackGenerator(style: .soft)
    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let medium = UIImpactFeedbackGenerator(style: .medium)
    private static let selection = UISelectionFeedbackGenerator()
    private static let notification = UINotificationFeedbackGenerator()
    private static var hapticEnabled = true
    private static var soundEnabled = false
    private static var foreground = true
    private static let audio = TrailAudio.commands()
    private static var lastStepAudio: TimeInterval = 0
    private static var lastStepTouch: TimeInterval = 0
    private static var lastEvent: Event?
    private static var lastInstant: TimeInterval = 0
    private static var alternate = false
    private static var tapTask: Task<Void, Never>?

    static func configure(sound: Bool, haptics: Bool) {
        hapticEnabled = haptics
        guard sound != soundEnabled else { return }
        soundEnabled = sound
        updateAudio()
    }

    static func setForeground(_ active: Bool) {
        foreground = active
        if !active { tapTask?.cancel() }
        if soundEnabled { updateAudio() }
    }

    private static func updateAudio() {
        guard soundEnabled && foreground else {
            audio.yield(.stop)
            return
        }
        var keys = Event.allCases.filter { $0 != .step }.map(\.rawValue)
        keys.append(contentsOf: ["step1", "step2"])
        audio.yield(.prepare(keys))
    }

    static func play(_ event: Event) {
        guard foreground, soundEnabled || hapticEnabled else { return }
        tapTask?.cancel()
        if event == .tap {
            tapTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(24))
                if !Task.isCancelled {
                    deliver(.tap)
                }
            }
        } else {
            deliver(event)
        }
    }

    private static func deliver(_ event: Event) {
        let now = ProcessInfo.processInfo.systemUptime
        if let prior = lastEvent,
           prior.priority > event.priority,
           now - lastInstant < 0.065 {
            return
        }
        lastEvent = event
        lastInstant = now

        if soundEnabled && (event != .step || now - lastStepAudio >= 0.085) {
            var key = event.rawValue
            if event == .step {
                alternate.toggle()
                key = alternate ? "step1" : "step2"
                lastStepAudio = now
            }
            audio.yield(.play(key, event.volume))
        }

        guard hapticEnabled else { return }
        switch event {
        case .step:
            if now - lastStepTouch >= 0.13 {
                soft.impactOccurred(intensity: 0.62)
                lastStepTouch = now
            }
        case .tap:
            light.impactOccurred(intensity: 0.62)
        case .chick:
            soft.impactOccurred()
        case .mechanism, .repair:
            medium.impactOccurred()
        case .toggle, .undo, .feather:
            selection.selectionChanged()
        case .blocked:
            light.impactOccurred()
        case .caution:
            notification.notificationOccurred(.warning)
        case .fail:
            notification.notificationOccurred(.error)
        case .finish:
            notification.notificationOccurred(.success)
        }
    }
}

// One consumer owns the players for the app's lifetime. Session activation,
// playback and stops stay ordered without blocking touch or haptic feedback.
nonisolated private enum TrailAudio: Sendable {
    case prepare([String])
    case play(String, Float)
    case stop

    static func commands() -> AsyncStream<TrailAudio>.Continuation {
        let (stream, continuation) = AsyncStream<TrailAudio>.makeStream()
        Task.detached(priority: .userInitiated) {
            var players: [String: AVAudioPlayer] = [:]
            for await command in stream {
                switch command {
                case .prepare(let keys):
                    try? AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default)
                    for key in keys where players[key] == nil {
                        let url = Bundle.main.url(forResource: key, withExtension: "wav")
                            ?? Bundle.main.url(forResource: key, withExtension: "wav", subdirectory: "Audio")
                        if let url, let player = try? AVAudioPlayer(contentsOf: url) {
                            player.prepareToPlay()
                            players[key] = player
                        }
                    }
                case .play(let key, let volume):
                    guard let player = players[key] else { continue }
                    player.volume = volume
                    player.currentTime = 0
                    player.play()
                case .stop:
                    for player in players.values { player.stop() }
                }
            }
        }
        return continuation
    }
}
