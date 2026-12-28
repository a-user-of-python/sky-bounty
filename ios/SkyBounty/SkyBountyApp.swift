import SwiftUI
import AVFoundation

@main
struct SkyBountyApp: App {
    init() {
        // Game audio should play even with the silent switch on.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try? AVAudioSession.sharedInstance().setActive(true)
        // Never let the screen sleep mid-flight.
        UIApplication.shared.isIdleTimerDisabled = true
    }

    var body: some Scene {
        WindowGroup {
            LegacyWebShellView() /* v2.9.5: web shell is the shipping game; native port excluded */
                .statusBarHidden(true)
                .persistentSystemOverlays(.hidden)
        }
    }
}
