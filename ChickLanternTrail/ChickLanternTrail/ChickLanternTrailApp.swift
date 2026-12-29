import SwiftUI

@main
struct ChickLanternTrailApp: App {
    static let displayName = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
        ?? "Chick Lantern Trail"

    @UIApplicationDelegateAdaptor(TrailAppDelegate.self) private var appDelegate
    @State private var trail = TrailStore()
    @State private var launch = TrailLaunch()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(trail)
                .environment(launch)
        }
    }
}
