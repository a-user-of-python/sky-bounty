import SwiftUI
import WebKit
import GameController
import CoreHaptics
import UIKit

/// Web shell entry point (revert 2026-12-27): WKWebView loading bundled
/// game.html (web v2.9.1) with native controller + haptics bridges.
/// Native Swift/Metal port sources remain in the repo, excluded from the
/// build target until/unless the port resumes.
struct LegacyWebShellView: UIViewRepresentable {
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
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
        private var timer: Timer?
        private let impact = UIImpactFeedbackGenerator(style: .medium)
        private let heavy = UIImpactFeedbackGenerator(style: .heavy)
        private let light = UIImpactFeedbackGenerator(style: .light)

        func startPadPolling() {
            GCController.startWirelessControllerDiscovery {}
            timer?.invalidate()
            // ~60Hz controller feed, matching the JS bridge contract.
            timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
                self?.pushPadState()
            }
            if let t = timer { RunLoop.main.add(t, forMode: .common) }
        }

        private func pushPadState() {
            guard let web = webView else { return }
            guard let pad = GCController.controllers().first?.extendedGamepad else {
                // No controller: stop stamping so JS sees stale -> disconnect.
                return
            }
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
            let id = (GCController.controllers().first?.vendorName ?? "Native controller")
                .replacingOccurrences(of: "\"", with: "")
            let t = Int(Date().timeIntervalSince1970 * 1000)
            let js = "window.__nativePadState={t:\(t),id:\"\(id)\",axes:[\(pad.leftThumbstick.xAxis.value),\(-pad.leftThumbstick.yAxis.value),\(pad.rightThumbstick.xAxis.value),\(-pad.rightThumbstick.yAxis.value)],buttons:[\(buttons)]};"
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
