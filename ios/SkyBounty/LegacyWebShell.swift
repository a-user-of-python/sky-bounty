import SwiftUI
import WebKit
import GameController
import UIKit

struct LegacyContentView: View {
    var body: some View {
        GameWebView()
            .ignoresSafeArea()
            .background(Color.black)
    }
}

/// Full-screen WKWebView hosting the bundled game, with a native
/// GCController bridge (WKWebView does not reliably expose the web
/// Gamepad API) and a haptics message handler.
struct GameWebView: UIViewRepresentable {
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        // Default data store: localStorage autosave persists in the app container.
        config.websiteDataStore = .default()

        let userContent = WKUserContentController()
        userContent.add(context.coordinator, name: "haptics")
        let shellFlag = WKUserScript(
            source: "window.__nativeShell = true;",
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true
        )
        userContent.addUserScript(shellFlag)
        config.userContentController = userContent

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.isOpaque = false
        webView.backgroundColor = .black
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.bounces = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.allowsBackForwardNavigationGestures = false

        context.coordinator.webView = webView
        context.coordinator.startControllerBridge()

        if let url = Bundle.main.url(forResource: "game", withExtension: "html") {
            webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKScriptMessageHandler {
        weak var webView: WKWebView?
        private var displayLink: CADisplayLink?
        private var lastPadID: String?

        // MARK: - Controller bridge

        func startControllerBridge() {
            GCController.startWirelessControllerDiscovery(completionHandler: nil)
            let link = CADisplayLink(target: self, selector: #selector(pollController))
            link.preferredFramesPerSecond = 60
            link.add(to: .main, forMode: .common)
            displayLink = link
        }

        @objc private func pollController() {
            guard let webView = webView else { return }
            guard let controller = GCController.controllers().first(where: { $0.extendedGamepad != nil }),
                  let pad = controller.extendedGamepad else {
                if lastPadID != nil {
                    lastPadID = nil
                    webView.evaluateJavaScript("window.__nativePadState = null;", completionHandler: nil)
                }
                return
            }

            let vendor = controller.vendorName ?? "Game Controller"
            lastPadID = vendor

            // Standard web-gamepad button order:
            // A B X Y LB RB LT RT View Menu L3 R3 DUp DDown DLeft DRight Home
            let buttons: [(Bool, Float)] = [
                (pad.buttonA.isPressed, pad.buttonA.value),
                (pad.buttonB.isPressed, pad.buttonB.value),
                (pad.buttonX.isPressed, pad.buttonX.value),
                (pad.buttonY.isPressed, pad.buttonY.value),
                (pad.leftShoulder.isPressed, pad.leftShoulder.value),
                (pad.rightShoulder.isPressed, pad.rightShoulder.value),
                (pad.leftTrigger.isPressed, pad.leftTrigger.value),
                (pad.rightTrigger.isPressed, pad.rightTrigger.value),
                (pad.buttonOptions?.isPressed ?? false, pad.buttonOptions?.value ?? 0),
                (pad.buttonMenu.isPressed, pad.buttonMenu.value),
                (pad.leftThumbstickButton?.isPressed ?? false, pad.leftThumbstickButton?.value ?? 0),
                (pad.rightThumbstickButton?.isPressed ?? false, pad.rightThumbstickButton?.value ?? 0),
                (pad.dpad.up.isPressed, pad.dpad.up.value),
                (pad.dpad.down.isPressed, pad.dpad.down.value),
                (pad.dpad.left.isPressed, pad.dpad.left.value),
                (pad.dpad.right.isPressed, pad.dpad.right.value),
                (pad.buttonHome?.isPressed ?? false, pad.buttonHome?.value ?? 0),
            ]
            let buttonJSON = buttons
                .map { "{\"pressed\":\($0.0),\"value\":\($0.1)}" }
                .joined(separator: ",")

            // GCController thumbsticks are y-up; web gamepad axes are y-down.
            let lx = pad.leftThumbstick.xAxis.value
            let ly = -pad.leftThumbstick.yAxis.value
            let rx = pad.rightThumbstick.xAxis.value
            let ry = -pad.rightThumbstick.yAxis.value
            let nowMs = Int(Date().timeIntervalSince1970 * 1000)
            let safeID = vendor.replacingOccurrences(of: "\"", with: "")

            let js = "window.__nativePadState = {t:\(nowMs),id:\"\(safeID)\",axes:[\(lx),\(ly),\(rx),\(ry)],buttons:[\(buttonJSON)]};"
            webView.evaluateJavaScript(js, completionHandler: nil)
        }

        // MARK: - Haptics bridge

        func userContentController(_ userContentController: WKUserContentController,
                                   didReceive message: WKScriptMessage) {
            guard message.name == "haptics",
                  let body = message.body as? [String: Any] else { return }
            let intensity = (body["intensity"] as? NSNumber)?.doubleValue ?? 0.5
            let pattern = body["pattern"] as? String ?? ""

            switch pattern {
            case "damage", "explosion":
                let generator = UINotificationFeedbackGenerator()
                generator.notificationOccurred(.error)
            case "lock":
                let generator = UISelectionFeedbackGenerator()
                generator.selectionChanged()
            default:
                let style: UIImpactFeedbackGenerator.FeedbackStyle =
                    intensity > 0.66 ? .heavy : (intensity > 0.33 ? .medium : .light)
                let generator = UIImpactFeedbackGenerator(style: style)
                generator.impactOccurred(intensity: CGFloat(max(0.1, min(1.0, intensity))))
            }
        }
    }
}
