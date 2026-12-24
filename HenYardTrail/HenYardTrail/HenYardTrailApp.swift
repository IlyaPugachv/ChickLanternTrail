import SwiftUI

@main
struct HenYardTrailApp: App {
    @State private var trail = TrailStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(trail)
        }
    }
}
