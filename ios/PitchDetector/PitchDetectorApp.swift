import SwiftUI

@main
struct PitchDetectorApp: App {
    @AppStorage("appearancePreference") private var appearanceRaw = AppearancePreference.system.rawValue

    var body: some Scene {
        WindowGroup {
            ContentView()
                .preferredColorScheme(AppearancePreference(rawValue: appearanceRaw)?.colorScheme)
        }
    }
}
