import AdSupport
import AdjustSdk
import AppTrackingTransparency
import FBSDKCoreKit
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
    private static var facebookStarted = false
    private static var adjustStarted = false
    private static var attributionEnabled = false

    static var authorized: Bool {
        ATTrackingManager.trackingAuthorizationStatus == .authorized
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
                do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
                guard UIApplication.shared.applicationState == .active, clock.now < deadline,
                      ATTrackingManager.trackingAuthorizationStatus == .notDetermined else { continue }
                // The deadline limits waiting for an active app, never the player's decision.
                _ = await ATTrackingManager.requestTrackingAuthorization()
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

        if enabled && !facebookStarted {
            ApplicationDelegate.shared.application(UIApplication.shared, didFinishLaunchingWithOptions: nil)
            facebookStarted = true
        }
        if facebookStarted {
            Settings.shared.isAdvertiserIDCollectionEnabled = enabled
            Settings.shared.isAutoLogAppEventsEnabled = enabled
        }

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

    private static func prepareNotifications() {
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

    static func offerBody() async -> Data? {
        guard attributionEnabled, adjustStarted, authorized, !Task.isCancelled else { return nil }
        async let userID: String? = callback { finish in
            Adjust.adid(withTimeout: 2_500) { finish($0) }
        }
        async let campaign: [String: String]? = callback { finish in
            Adjust.attribution(withTimeout: 2_500) { attribution in
                let values: [String: String?] = [
                    "network": attribution?.network, "campaign": attribution?.campaign,
                    "adgroup": attribution?.adgroup, "creative": attribution?.creative
                ]
                finish(values.compactMapValues { value in
                    guard let text = value?.trimmingCharacters(in: .whitespacesAndNewlines),
                          !text.isEmpty else { return nil }
                    return text
                })
            }
        }
        async let push: Void = waitForDeliveryToken()
        let (identifier, fields, _) = await (userID, campaign, push)
        guard !Task.isCancelled, authorized, attributionEnabled,
              let identifier, !identifier.isEmpty else { return nil }
        let advertisingID = ASIdentifierManager.shared().advertisingIdentifier.uuidString
        guard advertisingID != "00000000-0000-0000-0000-000000000000" else { return nil }
        var body = fields ?? [:]
        body["guid"] = advertisingID
        body["userid"] = identifier
        if noticesAllowed == true { body["token"] = deliveryToken }
        return try? JSONEncoder().encode(body)
    }

    private static func waitForDeliveryToken() async {
        guard messagingAvailable else { return }
        for _ in 0..<10 {
            if registrationFailed || noticesAllowed == false || (deliveryToken != nil && noticesAllowed == true) {
                return
            }
            do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
        }
    }

    // Cancelling route selection stops waiting immediately, even when the SDK
    // still owns its callback until the end of the 2.5 s window.
    private static func callback<Value: Sendable>(
        _ register: @MainActor (@escaping @Sendable (Value?) -> Void) -> Void
    ) async -> Value? {
        guard !Task.isCancelled, authorized, attributionEnabled else { return nil }
        let (stream, continuation) = AsyncStream<Value>.makeStream()
        register { value in
            if let value { continuation.yield(value) }
            continuation.finish()
        }
        var iterator = stream.makeAsyncIterator()
        return await iterator.next()
    }
}
