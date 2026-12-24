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
    private static var players: [String: AVAudioPlayer] = [:]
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
        if sound {
            prepareSounds()
        } else {
            for player in players.values {
                player.stop()
            }
        }
    }

    static func setForeground(_ active: Bool) {
        foreground = active
        if !active {
            tapTask?.cancel()
            for player in players.values {
                player.stop()
            }
        }
    }

    private static func prepareSounds() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.ambient, mode: .default)
        var keys = Event.allCases.filter { $0 != .step }.map(\.rawValue)
        keys.append(contentsOf: ["step1", "step2"])
        for key in keys where players[key] == nil {
            let resource = Bundle.main.url(forResource: key, withExtension: "wav")
                ?? Bundle.main.url(forResource: key, withExtension: "wav", subdirectory: "Audio")
            if let resource, let player = try? AVAudioPlayer(contentsOf: resource) {
                player.prepareToPlay()
                players[key] = player
            }
        }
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
            if let player = players[key] {
                player.volume = event.volume
                player.currentTime = 0
                player.play()
            }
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
