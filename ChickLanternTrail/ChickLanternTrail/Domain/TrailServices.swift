import AdSupport
import AdjustSdk
import AppTrackingTransparency
import FirebaseCore
import FirebaseMessaging
import Foundation
import UIKit
import UserNotifications

@MainActor
final class TrailAppDelegate: NSObject, UIApplicationDelegate, MessagingDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        if let file = Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist"),
           let options = FirebaseOptions(contentsOfFile: file),
           options.bundleID == Bundle.main.bundleIdentifier {
            if FirebaseApp.app() == nil { FirebaseApp.configure(options: options) }
            Messaging.messaging().delegate = self
            TrailServices.messagingAvailable = true
        }
        TrailServices.prepareNotifications()
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken token: Data) {
        TrailServices.registerAPNs(token.isEmpty ? nil : token)
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        TrailServices.registerAPNs(nil)
    }

    nonisolated func messaging(_ messaging: Messaging, didReceiveRegistrationToken token: String?) {
        guard let registration = messaging.apnsToken else { return }
        Task { @MainActor in
            TrailServices.refreshFCM(for: registration, received: token)
        }
    }

    func application(
        _ application: UIApplication,
        didReceiveRemoteNotification userInfo: [AnyHashable: Any],
        fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
    ) {
        completionHandler(.noData)
    }
}

@MainActor
enum TrailServices {
    private static var consentTask: Task<Void, Never>?
    private static var consentSettled = false
    private static var adjustStarted = false
    private static var attributionEnabled = false

    static var authorized: Bool {
        ATTrackingManager.trackingAuthorizationStatus == .authorized
    }

    private static var advertisingID: String? {
        guard authorized else { return nil }
        let value = ASIdentifierManager.shared().advertisingIdentifier.uuidString
        return value == "00000000-0000-0000-0000-000000000000" ? nil : value
    }

    static func requestConsent() async {
        if let consentTask { return await consentTask.value }
        let task = Task {
            defer { consentSettled = true }
            guard let purpose = Bundle.main.object(forInfoDictionaryKey: "NSUserTrackingUsageDescription") as? String,
                  !purpose.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            let clock = ContinuousClock()
            let deadline = clock.now.advanced(by: .seconds(8))
            while ATTrackingManager.trackingAuthorizationStatus == .notDetermined, clock.now < deadline {
                let active = UIApplication.shared.applicationState == .active
                do { try await Task.sleep(for: .milliseconds(active ? 600 : 250)) } catch { return }
                guard active, UIApplication.shared.applicationState == .active, clock.now < deadline,
                      ATTrackingManager.trackingAuthorizationStatus == .notDetermined else { continue }
                // The deadline limits waiting for an active app, never the player's decision.
                _ = await ATTrackingManager.requestTrackingAuthorization()
            }
            // iOS can publish the IDFA a little later than the authorization callback.
            for _ in 0..<20 {
                guard authorized, advertisingID == nil else { break }
                do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
            }
        }
        consentTask = task
        await task.value
    }

    static func prepare() {
        guard consentSettled else { return }
        prepareNotifications()
        let enabled = authorized
        guard enabled != attributionEnabled else { return }
        attributionEnabled = enabled

        guard enabled else {
            if adjustStarted { Adjust.disable() }
            forwardedAPNs = nil
            return
        }
        if !adjustStarted {
            #if DEBUG
            let environment = ADJEnvironmentSandbox
            #else
            let environment = ADJEnvironmentProduction
            #endif
            guard let token = Bundle.main.object(forInfoDictionaryKey: "TrailAdjustToken") as? String,
                  let config = ADJConfig(appToken: token, environment: environment, suppressLogLevel: true) else { return }
            config.logLevel = .suppress
            config.attConsentWaitingInterval = 120
            Adjust.initSdk(config)
            adjustStarted = true
        }
        Adjust.enable()
        forwardRegistrationIfNeeded()
    }

    // MARK: - Notifications

    fileprivate static var messagingAvailable = false
    private static var registrationRequested = false
    private static var notificationCheck: Task<Void, Never>?
    private static var noticesAllowed: Bool?
    private static var registrationFailed = false
    private static var apns: Data?
    private static var forwardedAPNs: Data?
    private static var deliveryToken: String?
    private static var tokenRequest: Task<Void, Never>?

    fileprivate static func prepareNotifications() {
        guard notificationCheck == nil else { return }
        let first = !registrationRequested
        if first {
            registrationRequested = true
            UIApplication.shared.registerForRemoteNotifications()
        }
        noticesAllowed = nil
        notificationCheck = Task {
            defer { notificationCheck = nil }
            let center = UNUserNotificationCenter.current()
            if first {
                _ = try? await center.requestAuthorization(options: [.provisional, .alert, .sound, .badge])
            }
            let status = await center.notificationSettings().authorizationStatus
            noticesAllowed = status == .authorized || status == .provisional || status == .ephemeral
            forwardRegistrationIfNeeded()
        }
    }

    fileprivate static func registerAPNs(_ token: Data?) {
        registrationFailed = token == nil
        guard token != apns else { return }
        tokenRequest?.cancel()
        tokenRequest = nil
        deliveryToken = nil
        forwardedAPNs = nil
        apns = token
        if messagingAvailable {
            Messaging.messaging().apnsToken = token
            if let token { fetchFCM(for: token) }
        }
        forwardRegistrationIfNeeded()
    }

    fileprivate static func refreshFCM(for registration: Data, received token: String?) {
        guard registration == apns else { return }
        guard let token, !token.isEmpty else {
            tokenRequest?.cancel()
            tokenRequest = nil
            deliveryToken = nil
            return
        }
        guard token != deliveryToken else { return }
        deliveryToken = nil
        // A callback queued before a token rotation can arrive after it. Read the
        // current registration instead of trusting an old callback's string.
        tokenRequest?.cancel()
        fetchFCM(for: registration)
    }

    private static func fetchFCM(for registration: Data) {
        tokenRequest = Task {
            // The server expects the FCM token, not a Firebase installation ID.
            guard !Task.isCancelled else { return }
            let token = try? await Messaging.messaging().token()
            guard !Task.isCancelled, registration == apns else { return }
            tokenRequest = nil
            if let token, !token.isEmpty { deliveryToken = token }
        }
    }

    private static func forwardRegistrationIfNeeded() {
        guard attributionEnabled, adjustStarted, authorized, noticesAllowed == true,
              let apns, apns != forwardedAPNs else { return }
        Adjust.setPushToken(apns)
        forwardedAPNs = apns
    }

    // MARK: - Attribution

    static func offerBody(until deadline: ContinuousClock.Instant) async -> Data? {
        guard authorized, attributionEnabled, !Task.isCancelled else { return nil }
        // APNs/FCM can finish while Adjust is still resolving the install.
        async let push: Void = waitForDeliveryToken(until: deadline)
        var fields = await campaign(until: deadline)
        async let userID: String? = callback(until: deadline) { timeout, finish in
            Adjust.adid(withTimeout: timeout) { finish($0) }
        }
        if fields == nil { fields = await campaign(until: deadline) }
        let (identifier, _) = await (userID, push)
        guard !Task.isCancelled, authorized, attributionEnabled else { return nil }
        var body = fields ?? [:]
        body["guid"] = advertisingID ?? UUID().uuidString
        body["userid"] = identifier ?? ""
        body["token"] = noticesAllowed == true ? (deliveryToken ?? "pusherror") : "pusherror"
        return try? JSONEncoder().encode(body)
    }

    private static func campaign(until deadline: ContinuousClock.Instant) async -> [String: String]? {
        await callback(until: deadline) { timeout, finish in
            Adjust.attribution(withTimeout: timeout) { attribution in
                finish(attribution.map(campaignFields))
            }
        }
    }

    private nonisolated static func campaignFields(_ attribution: ADJAttribution) -> [String: String] {
        let json = attribution.jsonResponse as? [String: Any]
        func text(_ value: Any?) -> String? {
            let raw = (value as? String) ?? (value as? NSNumber)?.stringValue
            guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !trimmed.isEmpty else { return nil }
            return trimmed
        }
        let fields: [String: String?] = [
            "network": text(json?["network"]) ?? text(attribution.network),
            "campaign": text(json?["campaign"]) ?? text(attribution.campaign),
            "adgroup": text(json?["adgroup"]) ?? text(attribution.adgroup),
            "creative": text(json?["creative"]) ?? text(attribution.creative)
        ]
        return fields.compactMapValues { $0 }
    }

    private static func waitForDeliveryToken(until deadline: ContinuousClock.Instant) async {
        guard messagingAvailable else { return }
        let clock = ContinuousClock()
        for _ in 0..<12 {
            guard clock.now < deadline, !registrationFailed, noticesAllowed != false, deliveryToken == nil else { return }
            if apns != nil { break }
            do { try await clock.sleep(until: min(deadline, clock.now.advanced(by: .milliseconds(250)))) }
            catch { return }
        }
        guard let registration = apns else { return }
        for _ in 0..<4 {
            guard !Task.isCancelled, clock.now < deadline, registration == apns, noticesAllowed != false,
                  deliveryToken == nil else { return }
            if tokenRequest == nil { fetchFCM(for: registration) }
            do { try await clock.sleep(until: min(deadline, clock.now.advanced(by: .milliseconds(500)))) }
            catch { return }
        }
    }

    // Cancelling route selection stops waiting immediately, even when the SDK
    // still owns its callback until the end of the 2.5 s window.
    private static func callback<Value: Sendable>(
        until deadline: ContinuousClock.Instant,
        _ register: @MainActor (Int, @escaping @Sendable (Value?) -> Void) -> Void
    ) async -> Value? {
        guard !Task.isCancelled, authorized, attributionEnabled, adjustStarted else { return nil }
        let remaining = ContinuousClock.now.duration(to: deadline).components
        let milliseconds = remaining.seconds * 1_000 + remaining.attoseconds / 1_000_000_000_000_000
        guard milliseconds > 0 else { return nil }
        let (stream, continuation) = AsyncStream<Value>.makeStream()
        register(min(2_500, Int(milliseconds))) { value in
            if let value { continuation.yield(value) }
            continuation.finish()
        }
        var iterator = stream.makeAsyncIterator()
        return await iterator.next()
    }
}
