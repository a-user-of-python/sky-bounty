import SwiftUI
import WebKit
import GameController
import CoreHaptics
import UIKit
import QuartzCore

/// Web shell entry point: WKWebView loading bundled game.html (web
/// v2.9.6) with native controller + haptics bridges. Native Swift/Metal
/// port sources remain in the repo, excluded from the build target.
///
/// 120Hz reality (researched 2026-12-27): WKWebView pins
/// requestAnimationFrame near 60fps by design (WebKit bug 294338);
/// CADisableMinimumFrameDurationOnPhone unlocks native/CoreAnimation
/// only, not the web view. Safari has a feature flag
/// (PreferPageRenderingUpdatesNear60FPSEnabled) with no public
/// WKWebView equivalent. Below: (1) public display-link pacing at
/// 120Hz keeps the panel from dropping to 60 and polls the pad at
/// 120Hz; (2) a guarded PRIVATE-API attempt to flip that WebKit
/// preference via WKPreferences' private _setEnabled:forFeature:.
/// Reports say the flip is ignored on iOS 26+; it is included because
/// this build is sideloaded (no App Store review), it is
/// responds(to:)-guarded, and if a future iOS honors it the game
/// loop is already dt-based and correct at 120. Do not ship this
/// selector to the App Store.
struct LegacyWebShellView: UIViewRepresentable {
    func makeCoordinator() -> Coordinator { Coordinator() }

    /// PRIVATE API (sideload only, see header): flip WebKit's internal
    /// PreferPageRenderingUpdatesNear60FPSEnabled preference off via
    /// WKPreferences._setEnabled:forFeature: if the selector exists.
    /// No-op where absent/ignored (reported ignored on iOS 26+).
    static func unlockHighRefreshRate(preferences: WKPreferences? = nil) {
        let prefs = preferences ?? WKPreferences()
        let sel = NSSelectorFromString("_setEnabled:forFeature:")
        let listSel = NSSelectorFromString("_features")
        guard prefs.responds(to: sel), prefs.responds(to: listSel),
              let features = prefs.perform(listSel)?.takeUnretainedValue() as? [AnyObject]
        else { return }
        typealias SetEnabled = @convention(c) (AnyObject, Selector, Bool, AnyObject) -> Void
        let imp = prefs.method(for: sel)
        let setEnabled = unsafeBitCast(imp, to: SetEnabled.self)
        for feature in features {
            let nameSel = NSSelectorFromString("name")
            guard feature.responds(to: nameSel),
                  let name = feature.perform(nameSel)?.takeUnretainedValue() as? String,
                  name.contains("PreferPageRenderingUpdatesNear60FPS")
            else { continue }
            setEnabled(prefs, sel, false, feature)
        }
    }

    func makeUIView(context: Context) -> WKWebView {
        Self.unlockHighRefreshRate()
        let config = WKWebViewConfiguration()
        Self.unlockHighRefreshRate(preferences: config.preferences)
        config.websiteDataStore = .default() // localStorage autosave persists
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []

        let ucc = WKUserContentController()
        ucc.addUserScript(WKUserScript(
            source: "window.__nativeShell=true;",
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true))
        ucc.add(context.coordinator, name: "haptics")
        config.userContentController = ucc

        let web = WKWebView(frame: .zero, configuration: config)
        web.isOpaque = true
        web.backgroundColor = .black
        web.scrollView.isScrollEnabled = false
        web.scrollView.bounces = false
        web.scrollView.contentInsetAdjustmentBehavior = .never
        /* v2.9.6 black-bar fix (belt + braces with ignoresSafeArea in
           the app scene): no scroll-view insets, no safe-area layout
           margins, fill whatever frame SwiftUI gives us. */
        web.scrollView.contentInset = .zero
        web.scrollView.scrollIndicatorInsets = .zero
        web.scrollView.insetsLayoutMarginsFromSafeArea = false
        web.insetsLayoutMarginsFromSafeArea = false
        web.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        if #available(iOS 16.4, *) { web.isInspectable = false }

        context.coordinator.webView = web
        context.coordinator.startPadPolling()

        if let url = Bundle.main.url(forResource: "game", withExtension: "html") {
            web.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }
        return web
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKScriptMessageHandler {
        weak var webView: WKWebView?
        private var displayLink: CADisplayLink?
        private var lastPadID: String?
        private let impact = UIImpactFeedbackGenerator(style: .medium)
        private let heavy = UIImpactFeedbackGenerator(style: .heavy)
        private let light = UIImpactFeedbackGenerator(style: .light)

        func startPadPolling() {
            GCController.startWirelessControllerDiscovery(completionHandler: nil)
            // CADisplayLink like the known-good v2.7-v2.9 shell (Timer in
            // the revert rewrite could starve under SwiftUI runloop modes).
            let link = CADisplayLink(target: self, selector: #selector(pushPadState))
            // 120Hz pad polling + panel pacing (public API). JS reads
            // __nativePadState per rAF; fresher state = lower latency
            // even while rAF itself stays 60 in WKWebView.
            if #available(iOS 15.0, *) {
                link.preferredFrameRateRange = CAFrameRateRange(
                    minimum: 60, maximum: 120, preferred: 120)
            } else {
                link.preferredFramesPerSecond = 120
            }
            link.add(to: .main, forMode: .common)
            displayLink = link
        }

        @objc private func pushPadState() {
            guard let web = webView else { return }
            // REGRESSION FIX v2.9.3: the revert rewrite used
            // controllers().first?.extendedGamepad — if the first listed
            // controller is not the extended profile (GameSir presents
            // multiple HID profiles), injection silently stopped and JS
            // fell back to WKWebView's web gamepad: buttons alive, axes
            // dead. Known-good shell filtered for extendedGamepad.
            // Now: among ALL extended pads pick the one with activity
            // (stick deflection or button), else the first extended pad.
            let pads: [(GCController, GCExtendedGamepad)] =
                GCController.controllers().compactMap { c in
                    c.extendedGamepad.map { (c, $0) }
                }
            guard !pads.isEmpty else {
                if lastPadID != nil {
                    lastPadID = nil
                    web.evaluateJavaScript("window.__nativePadState=null;",
                                           completionHandler: nil)
                }
                return
            }
            func activity(_ pad: GCExtendedGamepad) -> Float {
                let axes = abs(pad.leftThumbstick.xAxis.value)
                    + abs(pad.leftThumbstick.yAxis.value)
                    + abs(pad.rightThumbstick.xAxis.value)
                    + abs(pad.rightThumbstick.yAxis.value)
                let btns: [GCControllerButtonInput] = [
                    pad.buttonA, pad.buttonB, pad.buttonX, pad.buttonY,
                    pad.leftShoulder, pad.rightShoulder,
                    pad.leftTrigger, pad.rightTrigger, pad.buttonMenu,
                    pad.dpad.up, pad.dpad.down, pad.dpad.left, pad.dpad.right]
                return axes + btns.reduce(0) { $0 + $1.value }
            }
            let (controller, pad) = pads.max {
                activity($0.1) < activity($1.1)
            } ?? pads[0]
            func b(_ pressed: Bool, _ value: Float) -> String {
                "{\"pressed\":\(pressed),\"value\":\(value)}"
            }
            func btn(_ input: GCControllerButtonInput) -> String {
                b(input.isPressed, input.value)
            }
            // Standard mapping: A,B,X,Y,LB,RB,LT,RT,View,Menu,L3,R3,
            // DUp,DDown,DLeft,DRight,Home. ly/ry down-positive (negate GC y).
            let buttons = [
                btn(pad.buttonA), btn(pad.buttonB), btn(pad.buttonX), btn(pad.buttonY),
                btn(pad.leftShoulder), btn(pad.rightShoulder),
                btn(pad.leftTrigger), btn(pad.rightTrigger),
                pad.buttonOptions.map(btn) ?? b(false, 0),
                btn(pad.buttonMenu),
                pad.leftThumbstickButton.map(btn) ?? b(false, 0),
                pad.rightThumbstickButton.map(btn) ?? b(false, 0),
                btn(pad.dpad.up), btn(pad.dpad.down),
                btn(pad.dpad.left), btn(pad.dpad.right),
                pad.buttonHome.map(btn) ?? b(false, 0),
            ].joined(separator: ",")
            let id = (controller.vendorName ?? "Native controller")
                .replacingOccurrences(of: "\"", with: "")
            lastPadID = id
            let lx = pad.leftThumbstick.xAxis.value
            let ly = -pad.leftThumbstick.yAxis.value
            let rx = pad.rightThumbstick.xAxis.value
            let ry = -pad.rightThumbstick.yAxis.value
            let t = Int(Date().timeIntervalSince1970 * 1000)
            let js = "window.__nativePadState={t:\(t),id:\"\(id)\",axes:[\(lx),\(ly),\(rx),\(ry)],buttons:[\(buttons)]};"
            web.evaluateJavaScript(js, completionHandler: nil)
        }

        // Cached controller haptics engines per locality; creating one per
        // pulse adds latency and can fail under rapid fire (native v3.1
        // Audio.swift Haptics.rumbleController pattern).
        private var rumbleEngines: [GCHapticsLocality: CHHapticEngine] = [:]
        private var rumbleControllerID: ObjectIdentifier?

        func userContentController(_ userContentController: WKUserContentController,
                                   didReceive message: WKScriptMessage) {
            guard message.name == "haptics",
                  let body = message.body as? [String: Any] else { return }
            // JS posts one message per pulse: {intensity, durationMs,
            // pattern: fire|damage|lock|explosion}, already gated by the
            // in-game rumble toggle and spaced duration+55ms in JS.
            let pattern = body["pattern"] as? String ?? ""
            let intensity = min(1.0, max(0.0, (body["intensity"] as? NSNumber)?.doubleValue ?? 0.5))
            let durationMs = min(1000.0, max(10.0, (body["durationMs"] as? NSNumber)?.doubleValue ?? 60))
            // Phone side.
            switch pattern {
            case "explosion", "damage":
                heavy.prepare(); heavy.impactOccurred(intensity: CGFloat(max(0.1, intensity)))
            case "lock":
                light.prepare(); light.impactOccurred(intensity: CGFloat(max(0.1, intensity)))
            default:
                impact.prepare(); impact.impactOccurred(intensity: CGFloat(max(0.1, intensity)))
            }
            // Controller side: GameSir rumble, same pulse.
            rumbleController(pattern: pattern, intensity: intensity, durationMs: durationMs)
        }

        private func rumbleController(pattern: String, intensity: Double, durationMs: Double) {
            guard let controller = GCController.controllers()
                    .first(where: { $0.haptics != nil }),
                  let deviceHaptics = controller.haptics
            else { return } // no actuator: phone haptics already fired
            let cid = ObjectIdentifier(controller)
            if rumbleControllerID != cid {
                rumbleEngines.removeAll()
                rumbleControllerID = cid
            }
            // Default locality always; handles too when the pad exposes
            // them, so both grip motors rumble like dual-rumble in JS.
            var localities: [GCHapticsLocality] = [.default]
            if deviceHaptics.supportedLocalities.contains(.handles) {
                localities.append(.handles)
            }
            // Sharpness mirrors JS weak magnitude feel per pattern family.
            let sharpness: Float
            switch pattern {
            case "explosion": sharpness = 0.55
            case "damage": sharpness = 0.40
            case "lock": sharpness = 0.55
            default: sharpness = 0.26 // fire (cannon/missile/flare)
            }
            for locality in localities {
                if rumbleEngines[locality] == nil {
                    let engine = deviceHaptics.createEngine(withLocality: locality)
                    engine?.stoppedHandler = { [weak self] _ in
                        DispatchQueue.main.async { self?.rumbleEngines[locality] = nil }
                    }
                    engine?.resetHandler = { [weak engine] in try? engine?.start() }
                    rumbleEngines[locality] = engine
                }
                guard let engine = rumbleEngines[locality] else { continue }
                do {
                    try engine.start()
                    let event = CHHapticEvent(
                        eventType: .hapticContinuous,
                        parameters: [
                            CHHapticEventParameter(parameterID: .hapticIntensity,
                                                   value: Float(intensity)),
                            CHHapticEventParameter(parameterID: .hapticSharpness,
                                                   value: sharpness),
                        ],
                        relativeTime: 0,
                        duration: durationMs / 1000)
                    let pat = try CHHapticPattern(events: [event], parameters: [])
                    let player = try engine.makePlayer(with: pat)
                    try player.start(atTime: CHHapticTimeImmediate)
                } catch {
                    rumbleEngines[locality] = nil // rebuild next pulse
                }
            }
        }
    }
}
