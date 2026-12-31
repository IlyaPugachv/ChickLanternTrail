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
    private static var orientations = UIInterfaceOrientationMask.portrait

    func application(
        _ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        Self.orientations
    }

    static func setOrientations(_ mask: UIInterfaceOrientationMask) {
        let changed = orientations != mask
        orientations = mask
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            for window in scene.windows {
                window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            }
            if changed && scene.activationState == .foregroundActive {
                scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask))
            }
        }
    }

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

    private static var authorized: Bool {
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
                _ = await ATTrackingManager.requestTrackingAuthorization()
            }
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
        guard !adjustStarted else { return }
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
        forwardRegistrationIfNeeded()
    }

    fileprivate static var messagingAvailable = false
    private static var registrationRequested = false
    private static var registrationFailed = false
    private static var apns: Data?
    private static var forwardedAPNs: Data?
    private static var deliveryToken: String?
    private static var tokenRequest: Task<Void, Never>?

    fileprivate static func prepareNotifications() {
        guard !registrationRequested else { return }
        registrationRequested = true
        UIApplication.shared.registerForRemoteNotifications()
        let options: UNAuthorizationOptions = [.provisional, .alert, .sound, .badge]
        UNUserNotificationCenter.current().requestAuthorization(options: options) { _, _ in }
    }

    fileprivate static func registerAPNs(_ token: Data?) {
        registrationFailed = token == nil
        guard token == nil || token != apns else { return }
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
        tokenRequest?.cancel()
        fetchFCM(for: registration)
    }

    private static func fetchFCM(for registration: Data?) {
        tokenRequest = Task {
            guard !Task.isCancelled else { return }
            let token = try? await Messaging.messaging().token()
            guard !Task.isCancelled, !registrationFailed, registration == apns else { return }
            tokenRequest = nil
            if let token, !token.isEmpty { deliveryToken = token }
        }
    }

    private static func forwardRegistrationIfNeeded() {
        guard adjustStarted, let apns, apns != forwardedAPNs else { return }
        Adjust.setPushToken(apns)
        forwardedAPNs = apns
    }

    static func adRequestBody(campaign: [String: String]?, until deadline: ContinuousClock.Instant) async -> TrailAdRequestBody {
        async let push: Void = waitForDeliveryToken(until: deadline)
        async let userID: String? = callback(until: deadline) { timeout, finish in
            Adjust.adid(withTimeout: timeout) { finish($0) }
        }
        let (identifier, _) = await (userID, push)
        return TrailAdRequestBody(
            guid: advertisingID ?? UIDevice.current.identifierForVendor?.uuidString ?? UUID().uuidString,
            token: deliveryToken ?? "pusherror",
            userid: identifier ?? "",
            network: campaign?["network"],
            campaign: campaign?["campaign"],
            adgroup: campaign?["adgroup"],
            creative: campaign?["creative"]
        )
    }

    static func campaign(until deadline: ContinuousClock.Instant) async -> [String: String]? {
        await callback(until: deadline) { timeout, finish in
            Adjust.attribution(withTimeout: timeout) { attribution in
                finish(attribution.map(campaignFields))
            }
        }
    }

    private nonisolated static func campaignFields(_ attribution: ADJAttribution) -> [String: String] {
        let raw: Any? = attribution.jsonResponse
        let data = (raw as? Data) ?? (raw as? String)?.data(using: .utf8)
        let json = (raw as? [String: Any]) ?? data.flatMap {
            (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any]
        }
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
        let clock = ContinuousClock()
        guard messagingAvailable, clock.now < deadline, !registrationFailed, deliveryToken == nil else { return }
        if tokenRequest == nil { fetchFCM(for: apns) }
        for _ in 0..<12 {
            guard clock.now < deadline, !registrationFailed, deliveryToken == nil else { return }
            if apns != nil { break }
            do { try await clock.sleep(until: min(deadline, clock.now.advanced(by: .milliseconds(250)))) }
            catch { return }
        }
        guard let registration = apns else { return }
        for _ in 0..<4 {
            guard !Task.isCancelled, clock.now < deadline, registration == apns,
                  deliveryToken == nil else { return }
            if tokenRequest == nil { fetchFCM(for: registration) }
            do { try await clock.sleep(until: min(deadline, clock.now.advanced(by: .milliseconds(500)))) }
            catch { return }
        }
    }

    private static func callback<Value: Sendable>(
        until deadline: ContinuousClock.Instant,
        _ register: @MainActor (Int, @escaping @Sendable (Value?) -> Void) -> Void
    ) async -> Value? {
        guard !Task.isCancelled, adjustStarted else { return nil }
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
