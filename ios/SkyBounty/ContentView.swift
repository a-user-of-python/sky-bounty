import SwiftUI
import MetalKit
import GameController

// Stage-1 native checkpoint: Metal flight over golden-seeded terrain.
// HUD is SwiftUI overlay (justification: identical layout work is stage 3;
// SwiftUI gives Dynamic Type/contrast for free and zero GPU cost, while
// the 3D scene is pure Metal). Governor menu per the 70% rule.
struct ContentView: View {
    @State private var showPerfMenu = false
    @State private var renderer: Renderer?
    var body: some View {
        ZStack {
            MetalView(renderer: $renderer)
                .ignoresSafeArea()
            VStack {
                HStack {
                    Text("SKY BOUNTY v3.0 native stage 1")
                        .font(.headline).foregroundStyle(.white)
                        .padding(8).background(.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 8))
                    Spacer()
                    Text(renderer?.fpsText ?? "")
                        .font(.headline.monospacedDigit()).foregroundStyle(.white)
                        .padding(8).background(.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 8))
                }
                Spacer()
                Text("Left stick fly · A boost · B brake · touch drag steer")
                    .font(.subheadline).foregroundStyle(.white)
                    .padding(8).background(.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 8))
            }
            .padding()
            if showPerfMenu {
                VStack(spacing: 16) {
                    Text("Performance").font(.title2.bold())
                    Text("Frame rate dropped below 70% of this display's refresh rate.")
                        .multilineTextAlignment(.center)
                    Button("Auto-tune for this phone") {
                        renderer?.governor.autoTune(); showPerfMenu = false
                    }.buttonStyle(.borderedProminent)
                    Button("Keep current settings") {
                        renderer?.governor.dismissed = true; showPerfMenu = false
                    }
                }
                .padding(24)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                .padding(40)
            }
        }
        .onReceive(Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()) { _ in
            if renderer?.governor.needsMenu == true { showPerfMenu = true }
        }
    }
}

struct MetalView: UIViewRepresentable {
    @Binding var renderer: Renderer?
    func makeUIView(context: Context) -> MTKView {
        let view = MTKView()
        let r = Renderer(mtkView: view)
        view.delegate = r
        DispatchQueue.main.async { renderer = r }
        context.coordinator.renderer = r
        context.coordinator.start()
        let pan = UIPanGestureRecognizer(target: context.coordinator,
                                         action: #selector(Coordinator.pan(_:)))
        view.addGestureRecognizer(pan)
        return view
    }
    func updateUIView(_ uiView: MTKView, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject {
        var renderer: Renderer?
        private var link: CADisplayLink?
        func start() {
            GCController.startWirelessControllerDiscovery(completionHandler: nil)
            let l = CADisplayLink(target: self, selector: #selector(poll))
            l.preferredFramesPerSecond = 120
            l.add(to: .main, forMode: .common)
            link = l
        }
        @objc func poll() {
            guard let r = renderer,
                  let pad = GCController.controllers().first?.extendedGamepad else { return }
            // JS mapping: left stick pitch/roll, A boost, B brake.
            r.input.roll = Double(pad.leftThumbstick.xAxis.value)
            r.input.pitch = Double(-pad.leftThumbstick.yAxis.value)
            r.input.boost = pad.buttonA.isPressed
            r.input.brake = pad.buttonB.isPressed
        }
        @objc func pan(_ g: UIPanGestureRecognizer) {
            guard let r = renderer, let v = g.view else { return }
            let t = g.translation(in: v)
            r.input.roll = max(-1, min(1, Double(t.x) / 160))
            r.input.pitch = max(-1, min(1, Double(t.y) / 160))
            if g.state == .ended || g.state == .cancelled {
                r.input.roll = 0; r.input.pitch = 0
            }
        }
    }
}
