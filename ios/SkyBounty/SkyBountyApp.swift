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
            LegacyWebShellView() /* web shell is the shipping game; native port excluded */
                /* v2.9.6 black-bar fix: without ignoresSafeArea SwiftUI
                   insets the web view by the landscape safe area
                   (Dynamic Island side), letterboxing the game with
                   black bars left/right. The page already pads its UI
                   with env(safe-area-inset-*) and viewport-fit=cover,
                   so the canvas can safely run edge to edge. */
                .ignoresSafeArea()
                .statusBarHidden(true)
                .persistentSystemOverlays(.hidden)
        }
    }
}
