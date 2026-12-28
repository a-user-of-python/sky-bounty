import SwiftUI
import MetalKit
import GameController
import QuartzCore
import UIKit

// Sky Bounty native — SwiftUI HUD + menus (visual parity with the web build,
// index.html CSS/HUD DOM). The 3D scene is pure Metal (Renderer); everything
// the player reads or taps is SwiftUI over it. Palette, panel translucency,
// pill shapes and layout zones mirror the web CSS: gold #ffc456 primary,
// green #7ee2a0, red #ff5348, text #e8f0fa, muted #9fb2ca, dark panels
// rgba(10,18,30,0.72)-ish, rounded font, high contrast, low clutter.
//
// Contract (Game.swift / Flight.swift / DataTables.swift):
//   Game: ObservableObject, @Published screen/hud/save/toast/objective/
//   objectiveSub/summaryTitle/summaryBody/summaryRows/canNextMission/
//   var input: InputState, action methods + padMenu(dx:dy:confirm:back:).
//   Renderer(mtkView:game:) is the MTKViewDelegate and owns the sim tick;
//   this file's Coordinator polls GCController/GCKeyboard into game.input.
//   Screen navigation between menu pages sets game.screen directly.

enum SB {
    static let gold = Color(red: 1.0, green: 0.769, blue: 0.337)        // #ffc456
    static let green = Color(red: 0.494, green: 0.886, blue: 0.627)     // #7ee2a0
    static let red = Color(red: 1.0, green: 0.325, blue: 0.282)         // #ff5348
    static let text = Color(red: 0.910, green: 0.941, blue: 0.980)      // #e8f0fa
    static let textHi = Color(red: 0.957, green: 0.969, blue: 0.984)    // #f4f7fb
    static let muted = Color(red: 0.624, green: 0.698, blue: 0.792)     // #9fb2ca
    static let mutedHi = Color(red: 0.725, green: 0.788, blue: 0.871)   // #b9c9de
    static let panel = Color(red: 0.027, green: 0.059, blue: 0.110).opacity(0.88)
    static let panelSoft = Color(red: 0.039, green: 0.071, blue: 0.118).opacity(0.72)
    static let card = Color.white.opacity(0.06)
    static let cardSel = Color(red: 1.0, green: 0.769, blue: 0.337).opacity(0.16)
    static let stroke = Color.white.opacity(0.22)
    static let strokeGold = Color(red: 1.0, green: 0.769, blue: 0.337).opacity(0.45)

    static func money(_ v: Double) -> String {
        "$" + Int(v.rounded()).formatted(.number.grouping(.automatic))
    }
    static func hex(_ v: Int) -> Color {
        Color(red: Double((v >> 16) & 0xff) / 255,
              green: Double((v >> 8) & 0xff) / 255,
              blue: Double(v & 0xff) / 255)
    }
}

// MARK: - Root

struct ContentView: View {
    @StateObject private var game = Game()
    /// Where Settings/Help/Objectives return to (menu vs pause).
    @State private var returnScreen: Screen = .menu
    @State private var regionToast: String?
    @State private var regionToastTask: Task<Void, Never>?

    var body: some View {
        GeometryReader { geo in
            ZStack {
                MetalView(game: game)
                    .ignoresSafeArea()
                if game.screen == .flying || game.screen == .pause {
                    hudLayer(size: geo.size)
                }
                topBar
                screenLayer(size: geo.size)
                if let toast = game.toast, !toast.isEmpty {
                    VStack {
                        Spacer().frame(height: geo.size.height * 0.30)
                        Text(toast)
                            .font(.title3.weight(.heavy))
                            .foregroundStyle(SB.gold)
                            .shadow(color: .black, radius: 6, y: 2)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 24)
                        Spacer()
                    }
                    .allowsHitTesting(false)
                }
                if let region = regionToast, game.screen == .flying {
                    VStack {
                        Spacer()
                        Text(region.uppercased())
                            .font(.headline.weight(.heavy))
                            .tracking(3)
                            .foregroundStyle(SB.textHi)
                            .padding(.horizontal, 18).padding(.vertical, 8)
                            .background(SB.panelSoft, in: Capsule())
                            .overlay(Capsule().stroke(SB.strokeGold, lineWidth: 1))
                            .padding(.bottom, 96)
                    }
                    .allowsHitTesting(false)
                    .transition(.opacity)
                }
            }
        }
        .fontDesign(.rounded)
        .foregroundStyle(SB.text)
        .preferredColorScheme(.dark)
        .onChange(of: game.hud.regionName) { _, name in
            guard game.screen == .flying, let name, !name.isEmpty else { return }
            regionToastTask?.cancel()
            withAnimation(.easeInOut(duration: 0.25)) { regionToast = name }
            regionToastTask = Task {
                try? await Task.sleep(for: .seconds(2.6))
                if !Task.isCancelled {
                    withAnimation(.easeInOut(duration: 0.4)) { regionToast = nil }
                }
            }
        }
    }

    // MARK: Top bar (web #topbar: cash / rank / jet chips, PAD, pause)

    private var topBar: some View {
        VStack {
            HStack(spacing: 8) {
                // Web #topbar .meta: cash/rank/sound live in menus and pause;
                // body.flying hides them. Jet chip stays hidden (web).
                if game.screen != .flying {
                    chip(label: "Cash", value: SB.money(game.save.cash))
                    chip(label: "Rank", value: DataTables.rankFor(xp: game.save.xp).name)
                }
                Spacer(minLength: 0)
                if game.input.padActive {
                    Text("PAD · \(game.padName.isEmpty ? "Controller" : game.padName)")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(SB.green)
                        .lineLimit(1)
                        .padding(.horizontal, 11).padding(.vertical, 7)
                        .background(SB.panelSoft, in: RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10)
                            .stroke(SB.green.opacity(0.7), lineWidth: 1))
                }
                if game.screen != .flying {
                    Button {
                        game.save.settings.muted.toggle()
                        game.applySettings()
                    } label: {
                        Text("Sound: \(game.save.settings.muted ? "Off" : "On")")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 12).frame(minHeight: 44)
                            .background(SB.panelSoft,
                                        in: RoundedRectangle(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10)
                                .stroke(Color.white.opacity(0.35), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
                if game.screen == .flying {
                    Button { game.pause() } label: {
                        Text("II").font(.headline.weight(.heavy))
                            .foregroundStyle(SB.textHi)
                            .frame(width: 48, height: 48)
                            .background(SB.panelSoft, in: Circle())
                            .overlay(Circle().stroke(SB.stroke, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Pause")
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)
            Spacer()
        }
    }

    private func chip(label: String, value: String) -> some View {
        HStack(spacing: 6) {
            Text(label.uppercased())
                .font(.caption.weight(.bold)).foregroundStyle(SB.muted)
            Text(value)
                .font(.subheadline.weight(.bold)).foregroundStyle(SB.textHi)
                .monospacedDigit()
        }
        .padding(.horizontal, 12).padding(.vertical, 7)
        .background(SB.panelSoft, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(SB.strokeGold, lineWidth: 1))
    }

    // MARK: Screen routing

    @ViewBuilder
    private func screenLayer(size: CGSize) -> some View {
        switch game.screen {
        case .flying:
            EmptyView()
        case .menu:
            MenuScreen(game: game, size: size)
        case .missions:
            MissionsScreen(game: game, size: size)
        case .hangar:
            HangarScreen(game: game, size: size)
        case .upgrades:
            UpgradesScreen(game: game, size: size)
        case .bounties:
            BountiesScreen(game: game, size: size)
        case .stats:
            StatsScreen(game: game, size: size)
        case .objectives:
            ObjectivesScreen(game: game, size: size)
        case .settings:
            SettingsScreen(game: game, size: size, back: returnScreen)
        case .help:
            HelpScreen(game: game, size: size, back: returnScreen)
        case .pause:
            PauseScreen(game: game, size: size,
                        openSettings: { returnScreen = .pause; game.screen = .settings },
                        openObjectives: { returnScreen = .pause; game.screen = .objectives })
        case .summary:
            SummaryScreen(game: game, size: size)
        }
    }

    // MARK: HUD

    @ViewBuilder
    private func hudLayer(size: CGSize) -> some View {
        let hud = game.hud
        ZStack {
            // Objective pill, top-center under the top bar (web #objective).
            VStack(spacing: 8) {
                if !game.objective.isEmpty {
                    VStack(spacing: 1) {
                        Text(game.objective)
                            .font(.headline.weight(.bold))
                            .foregroundStyle(SB.textHi)
                            .multilineTextAlignment(.center)
                        if !game.objectiveSub.isEmpty {
                            Text(game.objectiveSub)
                                .font(.subheadline)
                                .foregroundStyle(SB.mutedHi)
                                .multilineTextAlignment(.center)
                        }
                    }
                    .padding(.horizontal, 18).padding(.vertical, 8)
                    .background(SB.panelSoft, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12)
                        .stroke(SB.strokeGold, lineWidth: 1))
                    .frame(maxWidth: min(size.width * 0.92, 560))
                }
                if let warn = warningText(hud) {
                    Text(warn)
                        .font(.title2.weight(.heavy))
                        .tracking(2)
                        .foregroundStyle(SB.red)
                        .shadow(color: .black, radius: 6, y: 2)
                }
                Spacer()
            }
            .padding(.top, 54)
            .allowsHitTesting(false)

            // Markers + lock bracket + lead pipper (normalized -1...1, y up).
            ForEach(hud.markers) { m in
                markerView(m)
                    .position(x: (m.x + 1) / 2 * size.width,
                              y: (1 - m.y) / 2 * size.height)
            }
            if hud.lockProgress > 0 || hud.locked {
                lockBracket(hud)
                    .position(lockPosition(hud, size: size))
            }
            if let lx = hud.leadX, let ly = hud.leadY {
                ZStack {
                    Circle().stroke(SB.green, lineWidth: 2).frame(width: 22, height: 22)
                    Circle().fill(SB.green).frame(width: 4, height: 4)
                }
                .shadow(color: .black.opacity(0.7), radius: 3)
                .position(x: (lx + 1) / 2 * size.width,
                          y: (1 - ly) / 2 * size.height)
                .allowsHitTesting(false)
            }

            crosshair(hud)
                .position(x: size.width / 2, y: size.height / 2)

            // Gauges bottom-left, weapons bottom-right (web .flightbox).
            VStack {
                Spacer()
                HStack(alignment: .bottom) {
                    gauges(hud)
                    Spacer()
                    weapons(hud)
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 14)
            }
            .allowsHitTesting(false)

            if game.screen == .flying && !game.input.padActive {
                TouchControls(game: game, size: size)
            }
        }
    }

    private func warningText(_ hud: HudSnapshot) -> String? {
        if let w = hud.warning, !w.isEmpty { return w }
        if hud.stallWarn { return "STALL" }
        if hud.overheated { return "OVERHEAT" }
        return nil
    }

    private func crosshair(_ hud: HudSnapshot) -> some View {
        ZStack {
            if hud.focusAim {
                Circle().stroke(SB.gold.opacity(0.85), lineWidth: 1.5)
                    .frame(width: 64, height: 64)
            }
            ForEach(0..<4, id: \.self) { i in
                Rectangle()
                    .fill(hud.locked ? SB.red : SB.textHi)
                    .frame(width: i % 2 == 0 ? 14 : 2, height: i % 2 == 0 ? 2 : 14)
                    .offset(x: i == 0 ? -16 : i == 2 ? 16 : 0,
                            y: i == 1 ? -16 : i == 3 ? 16 : 0)
            }
            Circle().fill(SB.textHi).frame(width: 3, height: 3)
            if hud.heat > 0.03 || hud.overheated {
                VStack(spacing: 2) {
                    Spacer().frame(height: 52)
                    if hud.overheated {
                        Text("OVERHEAT").font(.caption.weight(.heavy))
                            .foregroundStyle(SB.red)
                    }
                    bar(fraction: hud.heat,
                        color: hud.overheated ? SB.red : SB.gold, width: 92)
                }
            }
        }
        .shadow(color: .black.opacity(0.8), radius: 2)
        .allowsHitTesting(false)
    }

    private func markerView(_ m: Marker) -> some View {
        let color: Color = m.locked ? SB.red
            : m.kind == "objective" || m.kind == "gate" || m.kind == "ring" ? SB.gold
            : m.kind == "friendly" || m.kind == "pickup" ? SB.green
            : SB.textHi
        return VStack(spacing: 1) {
            Rectangle()
                .stroke(color, lineWidth: 1.6)
                .frame(width: 11, height: 11)
                .rotationEffect(.degrees(45))
            if !m.label.isEmpty {
                Text(m.label)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(color)
                    .shadow(color: .black, radius: 3)
                    .fixedSize()
            }
        }
        .allowsHitTesting(false)
    }

    private func lockPosition(_ hud: HudSnapshot, size: CGSize) -> CGPoint {
        if let m = hud.markers.first(where: { $0.locked }) {
            return CGPoint(x: (m.x + 1) / 2 * size.width,
                           y: (1 - m.y) / 2 * size.height)
        }
        return CGPoint(x: size.width / 2, y: size.height / 2)
    }

    private func lockBracket(_ hud: HudSnapshot) -> some View {
        let color = hud.locked ? SB.red : SB.gold
        return ZStack {
            ForEach(0..<4, id: \.self) { i in
                CornerBracket()
                    .stroke(color, lineWidth: 2.5)
                    .frame(width: 16, height: 16)
                    .rotationEffect(.degrees(Double(i) * 90))
                    .offset(x: i == 0 || i == 3 ? -30 : 30,
                            y: i < 2 ? -30 : 30)
            }
            VStack(spacing: 1) {
                Spacer().frame(height: 78)
                Text(hud.locked ? "LOCK" : "LOCKING")
                    .font(.caption.weight(.heavy)).tracking(1.5)
                    .foregroundStyle(color)
                if !hud.lockName.isEmpty {
                    Text("\(hud.lockName) · \(Int(hud.lockDist.rounded())) m")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(SB.textHi)
                }
                if !hud.locked {
                    bar(fraction: hud.lockProgress, color: SB.gold, width: 72)
                }
            }
        }
        .shadow(color: .black.opacity(0.8), radius: 2)
        .allowsHitTesting(false)
    }

    private func gauges(_ hud: HudSnapshot) -> some View {
        let hullFrac = hud.maxHull > 0 ? hud.hull / hud.maxHull : 0
        return VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text("\(Int(hud.speedKt.rounded()))")
                    .font(.title2.weight(.heavy)).monospacedDigit()
                    .foregroundStyle(SB.textHi)
                Text("KT").font(.caption.weight(.bold)).foregroundStyle(SB.muted)
                Divider().frame(height: 18).overlay(SB.stroke)
                Text("\(Int((hud.altM * 3.28084).rounded()).formatted(.number.grouping(.automatic)))")
                    .font(.title2.weight(.heavy)).monospacedDigit()
                    .foregroundStyle(SB.textHi)
                Text("FT").font(.caption.weight(.bold)).foregroundStyle(SB.muted)
            }
            HStack(spacing: 7) {
                Text("HULL \(Int(hud.hull.rounded()))")
                    .font(.subheadline.weight(.bold)).monospacedDigit()
                    .foregroundStyle(hullFrac < 0.3 ? SB.red : SB.text)
                bar(fraction: hullFrac,
                    color: hullFrac < 0.3 ? SB.red : hullFrac < 0.6 ? SB.gold : SB.green,
                    width: 104)
            }
        }
        .padding(.horizontal, 13).padding(.vertical, 9)
        .background(SB.panelSoft, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(SB.stroke, lineWidth: 1))
    }

    private func weapons(_ hud: HudSnapshot) -> some View {
        VStack(alignment: .trailing, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text("\(Int(hud.missiles.rounded()))")
                    .font(.title2.weight(.heavy)).monospacedDigit()
                    .foregroundStyle(hud.missiles > 0 ? SB.textHi : SB.red)
                Text("MSL").font(.caption.weight(.bold)).foregroundStyle(SB.muted)
                Divider().frame(height: 18).overlay(SB.stroke)
                Text("\(Int(hud.flares.rounded()))")
                    .font(.title2.weight(.heavy)).monospacedDigit()
                    .foregroundStyle(SB.textHi)
                Text("FLR").font(.caption.weight(.bold)).foregroundStyle(SB.muted)
                Divider().frame(height: 18).overlay(SB.stroke)
                Text("\(Int((hud.throttle * 100).rounded()))%")
                    .font(.title3.weight(.heavy)).monospacedDigit()
                    .foregroundStyle(SB.gold)
            }
            HStack(spacing: 7) {
                Text(hud.locked ? "LOCK · \(hud.lockName)"
                     : hud.lockProgress > 0 ? "Locking…" : "No lock")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(hud.locked ? SB.red : SB.mutedHi)
                    .lineLimit(1)
                bar(fraction: hud.throttle, color: SB.gold, width: 72)
            }
        }
        .padding(.horizontal, 13).padding(.vertical, 9)
        .background(SB.panelSoft, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(SB.stroke, lineWidth: 1))
    }

    private func bar(fraction: Double, color: Color, width: CGFloat) -> some View {
        ZStack(alignment: .leading) {
            Capsule().fill(Color.white.opacity(0.18))
            Capsule().fill(color)
                .frame(width: width * CGFloat(max(0, min(1, fraction))))
        }
        .frame(width: width, height: 7)
    }

}

struct CornerBracket: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        return p
    }
}

// MARK: - Shared menu components (web .panel / .big-btn / .btn / .card / .seg)

struct Panel<Content: View>: View {
    let size: CGSize
    var wide = false
    var left = false
    @ViewBuilder var content: Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) { content }
                .padding(22)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(width: min(size.width - 28, wide ? 760 : left ? 580 : 640),
               height: min(size.height - 84, 720))
        .background(SB.panel, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(SB.strokeGold, lineWidth: 1))
        .shadow(color: .black.opacity(0.55), radius: 24, y: 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity,
               alignment: left ? .leading : .center)
        .padding(.top, 44)
    }
}

struct PanelTitle: View {
    let title: String
    var sub: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.largeTitle.weight(.heavy))
                .foregroundStyle(SB.textHi)
                .textCase(.uppercase)
            if let sub, !sub.isEmpty {
                Text(sub).font(.subheadline).foregroundStyle(SB.mutedHi)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct BigButton: View {
    let title: String
    var sub: String?
    var primary = false
    var danger = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(danger ? SB.red
                                         : primary ? Color.black.opacity(0.85) : SB.textHi)
                    if let sub, !sub.isEmpty {
                        Text(sub)
                            .font(.subheadline)
                            .foregroundStyle(primary ? Color.black.opacity(0.65) : SB.mutedHi)
                            .multilineTextAlignment(.leading)
                    }
                }
                Spacer()
                Text("›")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(primary ? Color.black.opacity(0.6) : SB.gold)
            }
            .padding(.horizontal, 16).padding(.vertical, 13)
            .background(primary ? SB.gold : SB.card,
                        in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12)
                .stroke(primary ? SB.gold : SB.stroke, lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }
}

struct SmallButton: View {
    let title: String
    var primary = false
    var danger = false
    var disabled = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.headline.weight(.bold))
                .foregroundStyle(disabled ? SB.muted
                                 : danger ? SB.red
                                 : primary ? Color.black.opacity(0.85) : SB.textHi)
                .padding(.horizontal, 18).padding(.vertical, 10)
                .background(primary && !disabled ? SB.gold : SB.card,
                            in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10)
                    .stroke(primary && !disabled ? SB.gold : SB.stroke, lineWidth: 1))
                .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.55 : 1)
    }
}

struct BackButton: View {
    let action: () -> Void
    var body: some View {
        SmallButton(title: "← Back", action: action)
            .padding(.top, 4)
    }
}

/// One tappable list row (web .card): optional swatch, name, desc, right tag.
struct CardRow<Extra: View>: View {
    var selected = false
    var locked = false
    var swatch: (Color, Color)?
    let name: String
    var desc: String?
    var tag: String
    var tagSub: String?
    var tagGreen = false
    @ViewBuilder var extra: Extra
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                if let swatch {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(LinearGradient(colors: [swatch.0, swatch.0, swatch.1, swatch.1],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 40, height: 40)
                        .overlay(RoundedRectangle(cornerRadius: 8)
                            .stroke(SB.stroke, lineWidth: 1))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(name)
                        .font(.headline.weight(.bold))
                        .foregroundStyle(locked ? SB.muted : SB.textHi)
                        .multilineTextAlignment(.leading)
                    if let desc, !desc.isEmpty {
                        Text(desc)
                            .font(.subheadline).foregroundStyle(SB.mutedHi)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    extra
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 1) {
                    Text(tag)
                        .font(.headline.weight(.heavy)).monospacedDigit()
                        .foregroundStyle(locked ? SB.muted
                                         : tagGreen ? SB.green : SB.gold)
                        .multilineTextAlignment(.trailing)
                    if let tagSub, !tagSub.isEmpty {
                        Text(tagSub)
                            .font(.caption).foregroundStyle(SB.muted)
                            .multilineTextAlignment(.trailing)
                    }
                }
            }
            .padding(.horizontal, 15).padding(.vertical, 13)
            .background(selected ? SB.cardSel : SB.card,
                        in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12)
                .stroke(selected ? SB.gold : SB.stroke, lineWidth: selected ? 1.5 : 1))
            .contentShape(RoundedRectangle(cornerRadius: 12))
            .opacity(locked ? 0.62 : 1)
        }
        .buttonStyle(.plain)
        .disabled(locked)
    }
}

extension CardRow where Extra == EmptyView {
    init(selected: Bool = false, locked: Bool = false,
         swatch: (Color, Color)? = nil, name: String, desc: String? = nil,
         tag: String, tagSub: String? = nil, tagGreen: Bool = false,
         action: @escaping () -> Void) {
        self.init(selected: selected, locked: locked, swatch: swatch,
                  name: name, desc: desc, tag: tag, tagSub: tagSub,
                  tagGreen: tagGreen, extra: { EmptyView() }, action: action)
    }
}

struct StarsView: View {
    let count: Int
    var body: some View {
        HStack(spacing: 1) {
            ForEach(0..<3, id: \.self) { i in
                Text("★")
                    .font(.subheadline)
                    .foregroundStyle(i < count ? SB.gold : Color.white.opacity(0.25))
            }
        }
        .accessibilityLabel("\(count) of 3 stars")
    }
}

struct StatBar: View {
    let label: String
    let value: Double
    let max: Double
    var body: some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.caption.weight(.semibold)).foregroundStyle(SB.muted)
                .frame(width: 58, alignment: .leading)
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.15))
                Capsule().fill(SB.gold)
                    .frame(width: 110 * CGFloat(Swift.max(0, Swift.min(1, value / max))))
            }
            .frame(width: 110, height: 6)
        }
    }
}

/// Segmented row (web .seg): gold-filled selected option.
struct SegRow: View {
    let name: String
    var desc: String?
    let options: [(String, String)]
    let selected: String
    let pick: (String) -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(name).font(.headline.weight(.bold)).foregroundStyle(SB.textHi)
            if let desc, !desc.isEmpty {
                Text(desc).font(.subheadline).foregroundStyle(SB.mutedHi)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 6) {
                ForEach(options, id: \.0) { opt in
                    Button { pick(opt.0) } label: {
                        Text(opt.1)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(opt.0 == selected
                                             ? Color.black.opacity(0.85) : SB.text)
                            .padding(.horizontal, 13).padding(.vertical, 8)
                            .background(opt.0 == selected ? SB.gold : SB.card,
                                        in: Capsule())
                            .overlay(Capsule().stroke(
                                opt.0 == selected ? SB.gold : SB.stroke, lineWidth: 1))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
            }
        }
        .padding(.vertical, 4)
    }
}

struct ToggleRow: View {
    let name: String
    var desc: String?
    @Binding var isOn: Bool
    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.headline.weight(.bold)).foregroundStyle(SB.textHi)
                if let desc, !desc.isEmpty {
                    Text(desc).font(.subheadline).foregroundStyle(SB.mutedHi)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer()
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .tint(SB.gold)
        }
        .padding(.vertical, 4)
    }
}

/// Difficulty presets + AI Scale slider (web .ai-controls, shared by
/// menu / missions / pause / settings).
struct AiControls: View {
    @ObservedObject var game: Game
    var showPeaceful = false
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("Difficulty")
                    .font(.subheadline.weight(.bold)).foregroundStyle(SB.mutedHi)
                ForEach([("easy", "Easy"), ("normal", "Normal"),
                         ("hard", "Hard"), ("ace", "Ace")], id: \.0) { opt in
                    Button { game.setDifficulty(opt.0) } label: {
                        Text(opt.1)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(game.save.settings.difficulty == opt.0
                                             ? Color.black.opacity(0.85) : SB.text)
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .background(game.save.settings.difficulty == opt.0
                                        ? SB.gold : SB.card, in: Capsule())
                            .overlay(Capsule().stroke(SB.stroke, lineWidth: 1))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
            }
            HStack(spacing: 10) {
                Text("AI Scale")
                    .font(.subheadline.weight(.bold)).foregroundStyle(SB.mutedHi)
                Slider(value: Binding(
                    get: { game.save.settings.aiScale },
                    set: { game.setAiScale($0) }), in: 0...100, step: 1)
                    .tint(SB.gold)
                Text("\(Int(game.save.settings.aiScale.rounded()))% · \(difficultyLabel)")
                    .font(.subheadline.weight(.bold)).monospacedDigit()
                    .foregroundStyle(SB.gold)
                    .fixedSize()
            }
            if showPeaceful {
                ToggleRow(name: "Peaceful free flight",
                          desc: "Free Flight with no hostiles — just rings, low gates and the view.",
                          isOn: Binding(
                            get: { game.save.settings.peacefulFree },
                            set: { game.save.settings.peacefulFree = $0
                                   game.applySettings() }))
            }
        }
        .padding(14)
        .background(SB.card, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(SB.stroke, lineWidth: 1))
    }

    private var difficultyLabel: String {
        ["easy": "Easy", "normal": "Normal", "hard": "Hard",
         "ace": "Ace", "custom": "Custom"][game.save.settings.difficulty] ?? "Normal"
    }
}

// MARK: - Touch controls (web #touch: left stick zone, THR +/-, button grid)

struct TouchControls: View {
    @ObservedObject var game: Game
    let size: CGSize
    @State private var stickOrigin: CGPoint?
    @State private var stickPoint: CGPoint?

    var body: some View {
        ZStack {
            // Left-half stick zone: the stick appears under the thumb.
            Color.clear
                .frame(width: size.width * 0.46, height: size.height)
                .contentShape(Rectangle())
                .gesture(stickGesture)
                .position(x: size.width * 0.23, y: size.height / 2)
            if let origin = stickOrigin, let point = stickPoint {
                ZStack {
                    Circle().stroke(Color.white.opacity(0.45), lineWidth: 2)
                        .frame(width: 118, height: 118)
                    Circle().fill(Color.white.opacity(0.35))
                        .frame(width: 52, height: 52)
                        .offset(x: clamped(point.x - origin.x, 44),
                                y: clamped(point.y - origin.y, 44))
                }
                .position(origin)
                .allowsHitTesting(false)
            }
            // Throttle +/-, left side above the gauges.
            VStack(spacing: 10) {
                holdButton("THR +", big: false) {
                    game.input.throttle = min(1, game.input.throttle + 0.15)
                } release: {}
                holdButton("THR −", big: false) {
                    game.input.throttle = max(0.15, game.input.throttle - 0.15)
                } release: {}
            }
            .position(x: 52, y: size.height * 0.52)
            // Right button grid (web order: BOOST PAUSE / AIM FLARE / GUN FIRE).
            VStack(spacing: 12) {
                HStack(spacing: 12) {
                    holdButton("BOOST", big: false) { game.input.boost = true }
                        release: { game.input.boost = false }
                    holdButton("PAUSE", big: false) { game.pause() } release: {}
                }
                HStack(spacing: 12) {
                    holdButton("AIM", big: false) { game.input.focusAim = true }
                        release: { game.input.focusAim = false }
                    holdButton("FLARE", big: false) { game.input.flarePressed = true }
                        release: {}
                }
                HStack(spacing: 12) {
                    holdButton("BRAKE", big: false) { game.input.brake = true }
                        release: { game.input.brake = false }
                    holdButton("GUN", big: false) { game.input.fire = true }
                        release: { game.input.fire = false }
                }
                HStack(spacing: 12) {
                    Spacer().frame(width: 64)
                    holdButton("FIRE", big: true) { game.input.missilePressed = true }
                        release: {}
                }
            }
            .position(x: size.width - 86, y: size.height - 252)
        }
    }

    private func clamped(_ v: CGFloat, _ limit: CGFloat) -> CGFloat {
        max(-limit, min(limit, v))
    }

    private var stickGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .onChanged { v in
                if stickOrigin == nil { stickOrigin = v.startLocation }
                stickPoint = v.location
                guard let origin = stickOrigin else { return }
                game.input.touchActive = true
                game.input.padActive = false
                game.input.roll = Double(clamped(v.location.x - origin.x, 90)) / 90
                game.input.pitch = Double(-clamped(v.location.y - origin.y, 90)) / 90
            }
            .onEnded { _ in
                stickOrigin = nil
                stickPoint = nil
                game.input.roll = 0
                game.input.pitch = 0
            }
    }

    private func holdButton(_ label: String, big: Bool,
                            press: @escaping () -> Void,
                            release: @escaping () -> Void) -> some View {
        HoldButton(label: label, big: big, press: press, release: release)
    }
}

struct HoldButton: View {
    let label: String
    var big = false
    let press: () -> Void
    let release: () -> Void
    @State private var pressed = false
    var body: some View {
        Text(label)
            .font(.subheadline.weight(.heavy))
            .foregroundStyle(pressed ? Color.black.opacity(0.85) : SB.textHi)
            .frame(width: big ? 76 : 64, height: big ? 76 : 64)
            .background(pressed ? SB.gold : SB.panelSoft, in: Circle())
            .overlay(Circle().stroke(big ? SB.gold : SB.stroke,
                                     lineWidth: big ? 2 : 1.5))
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    if !pressed {
                        pressed = true
                        press()
                    }
                }
                .onEnded { _ in
                    pressed = false
                    release()
                })
            .accessibilityLabel(label)
    }
}

// MARK: - Main menu

struct MenuScreen: View {
    @ObservedObject var game: Game
    let size: CGSize
    @State private var confirmReset = false
    @State private var showLoadCode = false
    @State private var loadText = ""

    var body: some View {
        Panel(size: size, left: true) {
            VStack(alignment: .leading, spacing: 2) {
                (Text("SKY ").foregroundStyle(SB.textHi)
                 + Text("BOUNTY").foregroundStyle(SB.gold))
                    .font(.system(size: 44, weight: .heavy, design: .rounded))
                    .tracking(1.76)   // .04em at 44px (web h1)
                Text("Sixty-five contracts across six chapters — coast, forest, desert, "
                     + "frozen peaks, a city under siege, and the Shattered Frontier. "
                     + "Earn cash, buy jets, collect bounties.")
                    .font(.subheadline).foregroundStyle(SB.mutedHi)
                    .fixedSize(horizontal: false, vertical: true)
            }
            // Web v2.9.4 main menu order and refreshMenu() subtitles.
            BigButton(title: "Missions", sub: missionsSub, primary: true) {
                game.screen = .missions
            }
            BigButton(title: "Daily Contract", sub: dailySub) {
                game.startDaily()
            }
            BigButton(title: "Endless Bounty",
                      sub: "Escalating waves · best wave \(game.save.bestWave)"
                           + " · best score \(game.save.bestScore)") {
                game.startEndless()
            }
            BigButton(title: "Free Flight", sub: freeFlightSub) {
                game.startFreeFlight()
            }
            BigButton(title: "Hangar", sub: hangarSub) {
                game.screen = .hangar
            }
            BigButton(title: "Upgrades",
                      sub: "Engine, armor, missiles, cannon, radar, flares") {
                game.screen = .upgrades
            }
            BigButton(title: "Bounty Board", sub: bountySub) {
                game.screen = .bounties
            }
            BigButton(title: "Pilot Record", sub: statsSub) {
                game.screen = .stats
            }
            BigButton(title: "Settings",
                      sub: "Quality, difficulty, sensitivity, sound & music") {
                game.screen = .settings
            }
            BigButton(title: "Controls, Controller & Fullscreen",
                      sub: "Touch, keyboard, gamepad, Add to Home Screen") {
                game.screen = .help
            }
            Text("W A S D / arrows pitch & bank   Shift afterburner   Space cannon\n"
                 + "F hold focus aim · G missile · V flares   Q/E throttle   P pause\n"
                 + "On touch: left stick flies, buttons fire. Bank to turn — pull "
                 + "through the vapor cone at full speed.")
                .font(.footnote).foregroundStyle(SB.mutedHi)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
            // Row buttons: Fullscreen / Copy save / Load save / Reset progress.
            HStack(spacing: 10) {
                SmallButton(title: "⛶ Fullscreen") {
                    game.showToast("Already fullscreen — running in the native app.")
                }
                SmallButton(title: "Copy save code") {
                    UIPasteboard.general.string = game.exportCode()
                    game.showToast("Save code copied")
                }
                SmallButton(title: "Load save code") { showLoadCode = true }
                SmallButton(title: "Reset progress", danger: true) {
                    confirmReset = true
                }
            }
            .padding(.top, 4)
            AiControls(game: game, showPeaceful: true)
            if game.input.padActive {
                Text("A Select   B Back   LB RB Section   Menu Settings   Sticks Move")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(SB.text)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(game.input.padActive && !game.padName.isEmpty
                 ? "Controller connected: \(game.padName) — A select · B back · "
                   + "either stick moves · Menu settings/pause. Native app."
                 : "No controller detected — plug in a USB controller or pair one in "
                   + "iOS Settings → Bluetooth, then press any button. Touch works too. "
                   + "Native app.")
                .font(.footnote.weight(game.input.padActive ? .bold : .semibold))
                .foregroundStyle(game.input.padActive ? SB.green : SB.mutedHi)
                .fixedSize(horizontal: false, vertical: true)
            Text("Progress saves automatically on this device where storage is allowed. "
                 + "Save codes remain as backup/transfer.")
                .font(.footnote).foregroundStyle(SB.mutedHi)
                .fixedSize(horizontal: false, vertical: true)
            Text("Sky Bounty v\(DataTables.APP_VERSION)")
                .font(.footnote.weight(.bold)).foregroundStyle(SB.muted)
                .tracking(0.5)
        }
        .confirmationDialog("Reset all progress?",
                            isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Reset progress", role: .destructive) { game.resetSave() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Cash, jets, upgrades, missions, bounties and stars all go back "
                 + "to a fresh save. This cannot be undone.")
        }
        .alert("Load save code", isPresented: $showLoadCode) {
            TextField("Paste save code", text: $loadText)
            Button("Load") {
                let ok = game.importCode(
                    loadText.trimmingCharacters(in: .whitespacesAndNewlines))
                game.showToast(ok ? "Save loaded" : "That code didn't load.")
                if ok { loadText = "" }
            }
            Button("Cancel", role: .cancel) { loadText = "" }
        } message: {
            Text("Paste a save code exported from the web build or another device.")
        }
    }

    private var missionsDone: Int {
        game.save.missionsDone.values.filter { $0 }.count
    }
    private var totalStars: Int { game.save.stars.values.reduce(0, +) }
    private var bountiesClaimed: Int {
        game.save.bountiesClaimed.values.filter { $0 }.count
    }
    private var missionsSub: String {
        if let next = DataTables.MISSIONS.first(where: {
            game.save.missionsDone[$0.id] != true
        }) {
            return "\(missionsDone) / \(DataTables.MISSIONS.count) complete"
                + " · next: \(next.short) (\(DataTables.CHAPTERS[next.chapter].name))"
        }
        return "\(missionsDone) / \(DataTables.MISSIONS.count) complete"
            + " · all clear, replay for cash"
    }
    private var dailySub: String {
        let dd = game.dailyDef()
        let chapter = DataTables.CHAPTERS[dd.chapter].name
        let bonus = SB.money(DataTables.ECONOMY["dailyBonus"] ?? 1100)
        let claimed = game.save.dailyDone != nil && game.save.dailyDone == dd.dailyKey
        return "\(chapter) · \(dd.brief)"
            + (claimed ? " · bonus claimed" : " · +\(bonus) bonus today")
    }
    private var freeFlightSub: String {
        if game.save.settings.peacefulFree {
            return "Peaceful — no hostiles, ring challenges and low gates"
        }
        return "Open sky · up to \(Core.freeCap()) hostiles at AI "
            + "\(Int(game.save.settings.aiScale))% · tracked bounties"
    }
    private var hangarSub: String {
        let owned = DataTables.JETS.filter { game.save.owned[$0.id] == true }.count
        let name = DataTables.jetById(game.save.jet)?.name ?? game.save.jet
        return "\(owned) / \(DataTables.JETS.count) jets owned · flying the \(name)"
    }
    private var bountySub: String {
        "\(bountiesClaimed) / \(DataTables.BOUNTIES.count) claimed"
            + (game.save.trackedBounty != nil ? " · tracking an ace" : "")
    }
    private var statsSub: String {
        let rank = DataTables.rankFor(xp: game.save.xp).name
        let skins = DataTables.SKINS.filter { skin in
            totalStars >= skin.stars
                && (skin.bountyUnlock == nil
                    || game.save.bountiesClaimed[skin.bountyUnlock!] == true)
        }.count
        return "\(rank) · \(totalStars) stars · \(skins)/\(DataTables.SKINS.count) skins"
    }
}

// MARK: - Missions (grouped by chapter)

struct MissionsScreen: View {
    @ObservedObject var game: Game
    let size: CGSize
    var body: some View {
        Panel(size: size, wide: true) {
            PanelTitle(title: "Missions",
                       sub: "65 contracts in 6 chapters. Finish one to unlock the next — "
                            + "every map is generated from its own seed. Replays pay half.")
            AiControls(game: game)
            ForEach(Array(DataTables.CHAPTERS.enumerated()), id: \.offset) { ci, chapter in
                let missions = DataTables.MISSIONS.filter { $0.chapter == ci }
                let done = missions.filter { game.save.missionsDone[$0.id] == true }.count
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("\(ci + 1). \(chapter.name)")
                            .font(.title3.weight(.heavy)).foregroundStyle(SB.gold)
                        Text("\(done)/\(missions.count)")
                            .font(.subheadline.weight(.bold)).foregroundStyle(SB.muted)
                        Text(chapter.blurb)
                            .font(.subheadline).foregroundStyle(SB.mutedHi)
                            .lineLimit(1)
                    }
                    .padding(.top, 8)
                    ForEach(missions) { mission in
                        missionCard(mission)
                    }
                }
            }
            BackButton { game.screen = .menu }
        }
    }

    private func missionCard(_ m: MissionDef) -> some View {
        let idx = DataTables.MISSIONS.firstIndex(where: { $0.id == m.id }) ?? 0
        let unlocked = idx == 0
            || game.save.missionsDone[DataTables.MISSIONS[idx - 1].id] == true
        let done = game.save.missionsDone[m.id] == true
        return CardRow(
            locked: !unlocked,
            name: m.name + (done ? " ✓" : ""),
            desc: "\(m.brief) · \(m.biome) · \(m.time)",
            tag: unlocked ? SB.money(done ? m.reward / 2 : m.reward) : "Locked",
            tagSub: unlocked
                ? DataTables.CHAPTERS[m.chapter].name
                : "Finish mission \(m.num - 1)",
            extra: { StarsView(count: game.save.stars[m.id] ?? 0) },
            action: { game.startMission(m.id) })
    }
}

// MARK: - Hangar

struct HangarScreen: View {
    @ObservedObject var game: Game
    let size: CGSize
    var body: some View {
        Panel(size: size, wide: true) {
            PanelTitle(title: "Hangar",
                       sub: "Your selected jet is flying behind this panel. Buy it, then fly it.")
            ForEach(DataTables.JETS) { jet in
                let owned = game.save.owned[jet.id] == true
                let selected = game.save.jet == jet.id
                CardRow(
                    selected: selected,
                    swatch: (SB.hex(jet.color), SB.hex(jet.accent)),
                    name: jet.name + (selected ? " · selected" : ""),
                    desc: jet.desc,
                    tag: owned ? (selected ? "Flying" : "Select") : SB.money(jet.price),
                    tagSub: owned ? "Owned"
                        : game.save.cash >= jet.price ? "Buy"
                        : "Need \(SB.money(jet.price - game.save.cash)) more",
                    tagGreen: owned,
                    extra: {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 18) {
                                StatBar(label: "Speed", value: jet.speed, max: 95)
                                StatBar(label: "Agility", value: jet.agility, max: 1.55)
                                StatBar(label: "Armor", value: jet.armor, max: 220)
                            }
                            HStack(spacing: 18) {
                                StatBar(label: "Cannon", value: jet.cannon, max: 18)
                                StatBar(label: "Missiles", value: jet.missiles, max: 12)
                                StatBar(label: "Radar", value: jet.radar, max: 1550)
                            }
                        }
                        .padding(.top, 4)
                    },
                    action: { game.buyOrSelectJet(jet.id) })
            }
            BackButton { game.screen = .menu }
        }
    }
}

// MARK: - Upgrades

struct UpgradesScreen: View {
    @ObservedObject var game: Game
    let size: CGSize
    var body: some View {
        Panel(size: size, wide: true) {
            PanelTitle(title: "Upgrades",
                       sub: "Six tracks, five levels each. They apply to every jet you own.")
            ForEach(DataTables.UPGRADES) { upg in
                let level = game.save.upgrades[upg.id] ?? 0
                let maxed = level >= 5
                let cost = upgradeCost(base: upg.base, level: level)
                CardRow(
                    locked: maxed,
                    name: upg.name,
                    desc: upg.desc,
                    tag: maxed ? "MAX" : SB.money(cost),
                    tagSub: maxed ? "Fully upgraded"
                        : game.save.cash >= cost ? "Level \(level) → \(level + 1)"
                        : "Need \(SB.money(cost - game.save.cash)) more",
                    extra: {
                        HStack(spacing: 3) {
                            ForEach(0..<5, id: \.self) { i in
                                Text("●")
                                    .font(.caption)
                                    .foregroundStyle(i < level
                                                     ? SB.gold
                                                     : Color.white.opacity(0.25))
                            }
                            Text("Level \(level) / 5")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(SB.muted)
                                .padding(.leading, 4)
                        }
                    },
                    action: { game.buyUpgrade(upg.id) })
            }
            BackButton { game.screen = .menu }
        }
    }

    /// Web upgradeCost: round(base * 2.05^level / 10) * 10.
    private func upgradeCost(base: Double, level: Int) -> Double {
        (base * pow(2.05, Double(level)) / 10).rounded() * 10
    }
}

// MARK: - Bounty board

struct BountiesScreen: View {
    @ObservedObject var game: Game
    let size: CGSize
    var body: some View {
        Panel(size: size, wide: true) {
            PanelTitle(title: "Bounty Board",
                       sub: "Track an ace and they will be waiting in Free Flight. "
                            + "Shoot them down, collect the cash.")
            ForEach(DataTables.BOUNTIES) { bounty in
                bountyCard(bounty)
            }
            BackButton { game.screen = .menu }
        }
    }

    private var standardClaimed: Int {
        DataTables.BOUNTIES.filter {
            $0.elite != true && game.save.bountiesClaimed[$0.id] == true
        }.count
    }

    private func bountyCard(_ b: BountyDef) -> some View {
        let claimed = game.save.bountiesClaimed[b.id] == true
        let tracked = game.save.trackedBounty == b.id
        let unlocked = b.elite != true || standardClaimed >= (b.unlockClaimed ?? 0)
        let threat = b.threat ?? (b.payout >= 3000 ? 3 : b.payout >= 1600 ? 2 : 1)
        var extras = "Threat " + String(repeating: "◆", count: threat)
        if let wingmen = b.wingmen, wingmen > 0 { extras += " · \(wingmen) wingmen" }
        if let condition = b.condition {
            extras += " · Bonus +50%: \(condition.label)"
        }
        if let title = b.title { extras += " · Title: \(title)" }
        if b.skinId != nil { extras += " · Paint reward" }
        return CardRow(
            selected: tracked,
            locked: claimed || !unlocked,
            swatch: (SB.hex(b.color), SB.hex(b.color)),
            name: "\(b.name) · \(b.jet)" + (b.elite == true ? " · ELITE" : ""),
            desc: extras + "\n" + b.desc,
            tag: claimed ? "Claimed ✓" : !unlocked ? "Locked" : SB.money(b.payout),
            tagSub: claimed ? "Paid in full"
                : !unlocked
                    ? "Claim \(b.unlockClaimed ?? 0) standard bounties "
                      + "(\(standardClaimed)/\(b.unlockClaimed ?? 0))"
                    : tracked ? "Tracked — fly Free Flight" : "Tap to track",
            tagGreen: claimed,
            action: { game.trackBounty(tracked ? nil : b.id) })
    }
}

// MARK: - Pilot record (stats, skins, NG+, save codes)

struct StatsScreen: View {
    @ObservedObject var game: Game
    let size: CGSize
    @State private var exportText = ""
    @State private var importText = ""
    @State private var importMessage: String?
    @State private var confirmReset = false

    var body: some View {
        Panel(size: size, wide: true) {
            PanelTitle(title: "Pilot Record", sub: rankLine)
            ForEach(statRows, id: \.0) { row in
                HStack {
                    Text(row.0).font(.headline.weight(.semibold))
                        .foregroundStyle(SB.text)
                    Spacer()
                    Text(row.1).font(.headline.weight(.heavy)).monospacedDigit()
                        .foregroundStyle(SB.gold)
                }
                .padding(.horizontal, 15).padding(.vertical, 11)
                .background(SB.card, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12)
                    .stroke(SB.stroke, lineWidth: 1))
            }
            Text("Paint schemes")
                .font(.title3.weight(.heavy)).foregroundStyle(SB.textHi)
                .padding(.top, 6)
            Text("Earn stars in missions to unlock skins. Applies to every jet.")
                .font(.subheadline).foregroundStyle(SB.mutedHi)
            ForEach(DataTables.SKINS) { skin in
                skinCard(skin)
            }
            Text("New Game+")
                .font(.title3.weight(.heavy)).foregroundStyle(SB.textHi)
                .padding(.top, 6)
            if game.save.missionsDone["m50"] == true {
                ToggleRow(name: "New Game+",
                          desc: "Tougher enemies, double cash. For pilots who finished the siege.",
                          isOn: Binding(get: { game.save.ngPlus },
                                        set: { _ in game.toggleNGPlus() }))
            } else {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("New Game+").font(.headline.weight(.bold))
                            .foregroundStyle(SB.muted)
                        Text("Finish mission 50 to unlock tougher enemies and double cash.")
                            .font(.subheadline).foregroundStyle(SB.mutedHi)
                    }
                    Spacer()
                    Text("Locked").font(.headline.weight(.bold))
                        .foregroundStyle(SB.muted)
                }
                .padding(.vertical, 4)
            }
            Text("Save code")
                .font(.title3.weight(.heavy)).foregroundStyle(SB.textHi)
                .padding(.top, 6)
            Text("Progress saves automatically on this device. Save codes are "
                 + "backup/transfer — the same code works in the web build.")
                .font(.subheadline).foregroundStyle(SB.mutedHi)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                SmallButton(title: "Export save code") {
                    exportText = game.exportCode()
                }
                if !exportText.isEmpty {
                    SmallButton(title: "Copy") {
                        UIPasteboard.general.string = exportText
                    }
                }
            }
            if !exportText.isEmpty {
                TextField("Save code", text: $exportText)
                    .font(.footnote.monospaced())
                    .foregroundStyle(SB.text)
                    .textFieldStyle(.plain)
                    .padding(10)
                    .background(SB.card, in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10)
                        .stroke(SB.stroke, lineWidth: 1))
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
            }
            HStack(spacing: 10) {
                TextField("Paste a save code to import", text: $importText)
                    .font(.footnote.monospaced())
                    .foregroundStyle(SB.text)
                    .textFieldStyle(.plain)
                    .padding(10)
                    .background(SB.card, in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10)
                        .stroke(SB.stroke, lineWidth: 1))
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                SmallButton(title: "Import", disabled: importText.isEmpty) {
                    let ok = game.importCode(
                        importText.trimmingCharacters(in: .whitespacesAndNewlines))
                    importMessage = ok ? "Save imported." : "That code didn't load."
                    if ok { importText = "" }
                }
            }
            if let importMessage {
                Text(importMessage)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(importMessage.hasPrefix("Save")
                                     ? SB.green : SB.red)
            }
            HStack(spacing: 10) {
                BackButton { game.screen = .menu }
                Spacer()
                SmallButton(title: "Reset progress", danger: true) {
                    confirmReset = true
                }
            }
        }
        .confirmationDialog("Reset all progress?",
                            isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Reset progress", role: .destructive) { game.resetSave() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Cash, jets, upgrades, missions, bounties and stars all go back "
                 + "to a fresh save. This cannot be undone.")
        }
    }

    private var totalStars: Int { game.save.stars.values.reduce(0, +) }

    private var rankLine: String {
        let rank = DataTables.rankFor(xp: game.save.xp)
        var line = "Rank \(rank.name) · \(Int(game.save.xp.rounded())) XP"
        if let next = DataTables.RANKS.first(where: { game.save.xp < $0.xp }) {
            line += " · \(Int((next.xp - game.save.xp).rounded())) XP to \(next.name)"
        } else {
            line += " · top rank"
        }
        if game.save.ngPlus { line += " · New Game+ active (2× cash)" }
        return line
    }

    private var statRows: [(String, String)] {
        [
            ("Missions complete",
             "\(game.save.missionsDone.values.filter { $0 }.count) / \(DataTables.MISSIONS.count)"),
            ("Stars", "\(totalStars) / \(DataTables.MISSIONS.count * 3)"),
            ("Kills", "\(game.save.kills)"),
            ("Bounties claimed",
             "\(game.save.bountiesClaimed.values.filter { $0 }.count) / \(DataTables.BOUNTIES.count)"),
            ("Endless best", "Wave \(game.save.bestWave) · score \(game.save.bestScore)"),
            ("Cash", SB.money(game.save.cash)),
        ]
    }

    private func skinCard(_ skin: SkinDef) -> some View {
        let unlocked = totalStars >= skin.stars
            && (skin.bountyUnlock == nil
                || game.save.bountiesClaimed[skin.bountyUnlock!] == true)
        let selected = game.save.skin == skin.id
        return CardRow(
            selected: selected,
            locked: !unlocked,
            swatch: (skin.body.map(SB.hex) ?? SB.hex(0xaebfd2),
                     skin.accent.map(SB.hex) ?? SB.gold),
            name: skin.name + (selected ? " · equipped" : ""),
            desc: skin.desc,
            tag: unlocked ? (selected ? "Equipped" : "Equip")
                : skin.bountyUnlock != nil ? "Elite bounty" : "\(skin.stars) ★",
            tagSub: unlocked ? "Unlocked"
                : skin.bountyUnlock != nil ? "Claim the elite bounty"
                : "You have \(totalStars) ★",
            tagGreen: selected,
            action: { game.equipSkin(skin.id) })
    }
}

// MARK: - Settings

struct SettingsScreen: View {
    @ObservedObject var game: Game
    let size: CGSize
    let back: Screen
    var body: some View {
        Panel(size: size, wide: true) {
            PanelTitle(title: "Settings",
                       sub: "Tuned forgiving by default. Changes apply immediately "
                            + "and travel inside your save code.")
            AiControls(game: game, showPeaceful: true)
            SegRow(name: "Graphics quality",
                   desc: "Auto targets your display rate (up to 120 fps) and scales "
                         + "resolution, shadows, forests, water and effects to hold it. "
                         + "High favours detail, Low favours frame rate.",
                   options: [("auto", "Auto"), ("high", "High"),
                             ("medium", "Medium"), ("low", "Low")],
                   selected: game.save.settings.quality) { value in
                game.save.settings.quality = value
                game.applySettings()
            }
            SegRow(name: "Device tier",
                   desc: "Auto detects your chip (currently: \(game.governor.tier)) "
                         + "and budgets resolution, shadows, streaming radius, trees, "
                         + "particles and tick rates for it. iPhone 7 targets a smooth "
                         + "30; other tiers follow your display rate.",
                   options: [("auto", "Auto"), ("iphone7", "iPhone 7"),
                             ("mid", "Mid"), ("pro", "Pro")],
                   selected: game.save.settings.deviceTier) { value in
                game.save.settings.deviceTier = value
                game.governor.autoScale = 1
                game.applySettings()
            }
            SegRow(name: "Frame rate cap",
                   desc: "Auto is uncapped and follows your display — 120 fps on a "
                         + "120Hz screen. Lower caps reduce heat and battery use.",
                   options: [("auto", "Auto"), ("120", "120"), ("90", "90"),
                             ("60", "60"), ("30", "30")],
                   selected: game.save.settings.fpsCap) { value in
                game.save.settings.fpsCap = value
                game.applySettings()
            }
            ToggleRow(name: "Sound",
                      desc: "Engine, weapons, lock tones and explosions.",
                      isOn: settingBinding(\.muted, inverted: true))
            ToggleRow(name: "Music",
                      desc: "Ambient synth pads under the engine.",
                      isOn: settingBinding(\.music))
            ToggleRow(name: "Invert Y",
                      desc: "Stick up = nose down, flight-sim style.",
                      isOn: settingBinding(\.invertY))
            ToggleRow(name: "Auto-level",
                      desc: "Wings gently level themselves when you release the stick.",
                      isOn: settingBinding(\.autoLevel))
            ToggleRow(name: "Controller rumble",
                      desc: "Vibration on fire, damage, lock and explosions.",
                      isOn: settingBinding(\.rumble))
            ToggleRow(name: "Hull regen",
                      desc: "Off (default): hull damage persists for the whole flight "
                            + "at every difficulty — repair with green pickups from "
                            + "destroyed aces/ground targets, or fly low over the "
                            + "friendly base tower. On: hull slowly repairs out of "
                            + "combat (rate scales with AI Scale, none at Hard+).",
                      isOn: settingBinding(\.hullRegen))
            ToggleRow(name: "Gun cooldown",
                      desc: "On (default): sustained cannon fire builds heat — about "
                            + "3.5s of holding the trigger overheats and locks the gun "
                            + "until it vents below 30%. Short bursts never overheat. "
                            + "Cannon upgrades add heat capacity and cooling. "
                            + "Off: unlimited fire.",
                      isOn: settingBinding(\.gunCooldown))
            BackButton { game.screen = back }
        }
    }

    private func settingBinding(_ keyPath: WritableKeyPath<Settings, Bool>,
                                inverted: Bool = false) -> Binding<Bool> {
        Binding(
            get: { game.save.settings[keyPath: keyPath] != inverted },
            set: { value in
                game.save.settings[keyPath: keyPath] = value != inverted
                game.applySettings()
            })
    }
}

// MARK: - Objectives / Help

struct ObjectivesScreen: View {
    @ObservedObject var game: Game
    let size: CGSize
    var body: some View {
        Panel(size: size, wide: true) {
            PanelTitle(title: "Objectives")
            if !game.objective.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text(game.objective)
                        .font(.title3.weight(.bold)).foregroundStyle(SB.textHi)
                    if !game.objectiveSub.isEmpty {
                        Text(game.objectiveSub)
                            .font(.body).foregroundStyle(SB.mutedHi)
                    }
                }
                .padding(15)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(SB.cardSel, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12)
                    .stroke(SB.strokeGold, lineWidth: 1))
            }
            HelpText()
            HStack(spacing: 10) {
                SmallButton(title: "Back to the fight", primary: true) {
                    game.resume()
                }
                SmallButton(title: "Abandon & menu", danger: true) {
                    game.quitToMenu()
                }
            }
            .padding(.top, 4)
        }
    }
}

struct HelpScreen: View {
    @ObservedObject var game: Game
    let size: CGSize
    let back: Screen
    var body: some View {
        Panel(size: size, wide: true) {
            PanelTitle(title: "Controls & Controller",
                       sub: "Touch, keyboard and gamepad all fly the same jet. "
                            + "Use a controller and the touch controls hide themselves; "
                            + "touch the screen and they come straight back.")
            HelpText()
            BackButton { game.screen = back }
        }
    }
}

struct HelpText: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            section("Touch",
                    "Drag anywhere on the left side of the screen to fly — the stick "
                    + "appears under your thumb and pitches & banks (bank to turn). "
                    + "THR +/− sets throttle. GUN cannon (hold) · FIRE missile · "
                    + "AIM hold = Focus Aim · FLARE countermeasures · BOOST afterburner "
                    + "· BRAKE airbrake · PAUSE pauses.")
            section("Controller",
                    "Left stick pitch + roll · right stick camera look · A boost (hold) "
                    + "· B airbrake (hold) · X switch locked target · Y camera "
                    + "(Chase / Nose / Far) · LB flares · RB launch missile · "
                    + "LT Focus Aim (hold) · RT cannon (hold — fires with or without "
                    + "Focus Aim) · D-pad up/down throttle · Menu pause · "
                    + "View/Create objectives. Menus: A activates, B goes back, "
                    + "either stick or the D-pad moves selection.\n"
                    + "Wired USB controller: plug it straight into the iPhone's USB-C "
                    + "or Lightning port (adapter if needed) — no Bluetooth pairing is "
                    + "required. Press any button and it connects.\n"
                    + "Wireless: pair in iOS Settings → Bluetooth, then press any button.")
            section("Keyboard",
                    "W A S D or arrows pitch & bank · Shift afterburner · Ctrl brake · "
                    + "Space cannon · F hold = Focus Aim · G or Enter missile · "
                    + "V flares · X switch target · Q/E throttle · C camera · "
                    + "M mute · P pause · Tab objectives. Menus: arrows move, "
                    + "Enter confirm, Esc back.")
            section("Flying & fighting",
                    "The green circle is your cannon lead point — aim there, not at "
                    + "the jet. The cannon builds heat under sustained fire (bar under "
                    + "the crosshair): burst, don't hose — overheat locks it until it "
                    + "vents. Hull damage persists — there is no magic regen unless "
                    + "you turn Hull regen on in Settings. Destroyed aces and ground "
                    + "targets drop green repair pickups, and flying low over the "
                    + "friendly base tower repairs you.")
            section("Difficulty & realism",
                    "AI Scale drives enemy count/accuracy/aggression and realism "
                    + "together: low is arcade (strong aim assist, stall protection, "
                    + "forgiving missiles), high is a sim (energy bleed, stall/spin, "
                    + "G-LOC, notching and terrain masking, damage degrades your jet). "
                    + "Presets: Easy 25 · Normal 50 · Hard 75 · Ace 100. Rewards "
                    + "scale with AI Scale.")
            section("The world",
                    "Six regions — pine forest, red desert, murky swamp, snow peaks, "
                    + "farmland plains and coast — and the ground itself takes damage: "
                    + "missiles dig craters, shot-down planes tumble and crater where "
                    + "they land, and a crater dug below water level floods if it "
                    + "connects to the sea, a lake or the river. Frame rate follows "
                    + "your display up to 120 fps (Settings → Frame rate cap). "
                    + "v2.9: device tiers (Settings → Device tier) scale resolution, "
                    + "shadows, streaming distance and effects; Low Power Mode steps "
                    + "quality down to a smooth 60 instead of stuttering. v2.9.2: the "
                    + "diagnostic FPS counter is gone. v2.9.4: the performance pop-up "
                    + "is gone too — quality adapts silently and never interrupts a "
                    + "flight (manual graphics controls stay in Settings).")
        }
    }

    private func section(_ title: String, _ body: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.headline.weight(.heavy)).foregroundStyle(SB.gold)
            Text(body)
                .font(.body).foregroundStyle(SB.text)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Pause / Perf / Summary

struct PauseScreen: View {
    @ObservedObject var game: Game
    let size: CGSize
    let openSettings: () -> Void
    let openObjectives: () -> Void
    var body: some View {
        Panel(size: size) {
            PanelTitle(title: "Paused",
                       sub: game.objective.isEmpty ? nil
                            : game.objective
                              + (game.objectiveSub.isEmpty ? "" : " — \(game.objectiveSub)"))
            AiControls(game: game, showPeaceful: true)
            BigButton(title: "Resume", primary: true) { game.resume() }
            BigButton(title: "Objectives",
                      sub: "What you're doing and how the controls work") {
                openObjectives()
            }
            BigButton(title: "Settings",
                      sub: "Quality, difficulty, sound & music") {
                openSettings()
            }
            BigButton(title: "Restart") { game.restart() }
            BigButton(title: "Abandon & return to menu", danger: true) {
                game.quitToMenu()
            }
            Text("W A S D pitch & bank · Shift afterburner · Space cannon · "
                 + "F Focus Aim · G missile · P pause")
                .font(.footnote).foregroundStyle(SB.muted)
        }
    }
}

struct SummaryScreen: View {
    @ObservedObject var game: Game
    let size: CGSize
    var body: some View {
        Panel(size: size) {
            PanelTitle(title: game.summaryTitle.isEmpty
                            ? "Mission complete" : game.summaryTitle,
                       sub: game.summaryBody.isEmpty ? nil : game.summaryBody)
            ForEach(Array(game.summaryRows.enumerated()), id: \.offset) { _, row in
                HStack {
                    Text(row.0).font(.headline.weight(.semibold))
                        .foregroundStyle(SB.text)
                    Spacer()
                    Text(row.1).font(.headline.weight(.heavy)).monospacedDigit()
                        .foregroundStyle(SB.gold)
                }
                .padding(.horizontal, 15).padding(.vertical, 11)
                .background(SB.card, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12)
                    .stroke(SB.stroke, lineWidth: 1))
            }
            HStack(spacing: 10) {
                if game.canNextMission {
                    SmallButton(title: "Next mission", primary: true) {
                        game.nextMission()
                    }
                }
                SmallButton(title: "Fly again") { game.restart() }
                SmallButton(title: "Menu") { game.quitToMenu() }
            }
            .padding(.top, 4)
        }
    }
}

// MARK: - Metal view + controller/keyboard polling
//
// Coordinator polls GCController (full web mapping: left stick pitch/roll,
// A boost, B brake, X target, Y camera, LB flares, RB missile, LT Focus Aim,
// RT cannon, D-pad throttle, Menu pause, Options objectives; menus: A
// confirm, B back, sticks/D-pad move via game.padMenu) and GCKeyboard
// (WASD/arrows, Shift, Ctrl, Space, F, G/Enter, V, X, Q/E, C, M, P, Tab;
// menus: arrows/Enter/Esc via padMenu) into game.input at display rate.
// Last-input-device wins: pad activity sets input.padActive (touch UI
// hides), touch sets input.touchActive and clears padActive, keyboard
// activity clears both. Edge flags (missilePressed etc.) are set on press
// only; Game consumes/clears them each tick.

struct MetalView: UIViewRepresentable {
    let game: Game

    func makeUIView(context: Context) -> MTKView {
        let view = MTKView()
        view.isOpaque = true
        view.backgroundColor = .black
        let renderer = Renderer(mtkView: view, game: game)
        view.delegate = renderer
        context.coordinator.renderer = renderer
        context.coordinator.start()
        return view
    }

    func updateUIView(_ uiView: MTKView, context: Context) {
        if uiView.delegate == nil {
            uiView.delegate = context.coordinator.renderer
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(game: game) }

    final class Coordinator: NSObject {
        let game: Game
        var renderer: Renderer?
        private var link: CADisplayLink?
        private var prev: [String: Bool] = [:]
        private var navDirX = 0
        private var navDirY = 0
        private var navNextAt: CFTimeInterval = 0
        private var keyboardDriving = false
        private var hadPad = false
        private var activeController: GCController?
        private var observers: [NSObjectProtocol] = []

        init(game: Game) { self.game = game }
        deinit {
            for o in observers { NotificationCenter.default.removeObserver(o) }
            link?.invalidate()
        }

        func start() {
            // Wired USB-C/Lightning controllers connect through GameController
            // automatically (no MFi pairing); wireless ones use discovery.
            // Observe connect/disconnect so the active pad is tracked live.
            let nc = NotificationCenter.default
            observers.append(nc.addObserver(
                forName: .GCControllerDidConnect, object: nil, queue: .main
            ) { [weak self] note in
                guard let c = note.object as? GCController else { return }
                self?.attach(c)
            })
            observers.append(nc.addObserver(
                forName: .GCControllerDidDisconnect, object: nil, queue: .main
            ) { [weak self] note in
                guard let self, let c = note.object as? GCController else { return }
                if self.activeController === c { self.activeController = nil }
                if GCController.controllers().allSatisfy({ $0.extendedGamepad == nil
                    && $0.microGamepad == nil }) {
                    self.padGone()
                }
            })
            for c in GCController.controllers() { attach(c) }
            GCController.startWirelessControllerDiscovery(completionHandler: nil)
            let link = CADisplayLink(target: self, selector: #selector(poll))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 80,
                                                           maximum: 120,
                                                           preferred: 120)
            link.add(to: .main, forMode: .common)
            self.link = link
        }

        private func attach(_ c: GCController) {
            guard c.extendedGamepad != nil || c.microGamepad != nil else { return }
            if activeController == nil {
                activeController = c
            } else if activeController?.extendedGamepad == nil,
                      c.extendedGamepad != nil {
                activeController = c
            }
            c.playerIndex = .index1
        }

        private func shortPadName(_ raw: String) -> String {
            let lower = raw.lowercased()
            if lower.contains("gamesir") { return "GameSir" }
            if lower.contains("xbox") { return "Xbox" }
            if lower.contains("dualsense") { return "DualSense" }
            if lower.contains("dualshock") || lower.contains("playstation") {
                return "PlayStation"
            }
            if lower.contains("backbone") { return "Backbone" }
            if lower.contains("8bitdo") { return "8BitDo" }
            return raw.isEmpty ? "Controller" : raw
        }

        private func padGone() {
            guard hadPad || game.input.padActive else { return }
            hadPad = false
            if game.input.padActive {
                game.input.padActive = false
                clearFlightInputs()
            }
            if !game.padName.isEmpty { game.padName = "" }
        }

        private func edge(_ key: String, _ now: Bool) -> Bool {
            let was = prev[key] ?? false
            prev[key] = now
            return now && !was
        }

        @objc func poll() {
            pollPad()
            pollKeyboard()
        }

        // MARK: Gamepad

        private func pollPad() {
            // Prefer extendedGamepad (GameSir/Xbox/DualSense/Backbone); fall
            // back to microGamepad (Siri Remote) so something still works.
            let all = GCController.controllers()
            let chosen: GCController?
            if let a = activeController, all.contains(where: { $0 === a }),
               a.extendedGamepad != nil || a.microGamepad != nil {
                chosen = a
            } else {
                chosen = all.first(where: { $0.extendedGamepad != nil })
                    ?? all.first(where: { $0.microGamepad != nil })
            }
            guard let controller = chosen else {
                padGone()
                return
            }
            activeController = controller
            if controller.playerIndex != .index1 { controller.playerIndex = .index1 }
            hadPad = true
            guard let pad = controller.extendedGamepad else {
                pollMicroPad(controller)
                return
            }
            let wire = shortPadName(controller.vendorName ?? "Controller")
            let (lx, ly) = deadzoned(pad.leftThumbstick.xAxis.value,
                                     pad.leftThumbstick.yAxis.value)
            let (rx, ry) = deadzoned(pad.rightThumbstick.xAxis.value,
                                     pad.rightThumbstick.yAxis.value)
            let buttons: [(String, Bool)] = [
                ("a", pad.buttonA.isPressed), ("b", pad.buttonB.isPressed),
                ("x", pad.buttonX.isPressed), ("y", pad.buttonY.isPressed),
                ("lb", pad.leftShoulder.isPressed),
                ("rb", pad.rightShoulder.isPressed),
                ("lt", pad.leftTrigger.value > 0.15),
                ("rt", pad.rightTrigger.value > 0.15),
                ("menu", pad.buttonMenu.isPressed),
                ("options", pad.buttonOptions?.isPressed ?? false),
                ("du", pad.dpad.up.isPressed), ("dd", pad.dpad.down.isPressed),
                ("dl", pad.dpad.left.isPressed), ("dr", pad.dpad.right.isPressed),
            ]
            let activity = buttons.contains { $0.1 }
                || hypot(lx, ly) > 0.35 || hypot(rx, ry) > 0.35
            if activity {
                if !game.input.padActive { game.input.padActive = true }
                if game.input.touchActive { game.input.touchActive = false }
                if game.padName != wire { game.padName = wire }
            }
            let flying = game.screen == .flying
            if flying {
                if game.input.padActive {
                    game.input.roll = lx
                    game.input.pitch = ly   // GC y-up: stick up = pitch up
                    game.input.lookX = rx
                    game.input.lookY = ry
                    game.input.lookBack =
                        pad.rightThumbstickButton?.isPressed ?? false
                    game.input.boost = pad.buttonA.isPressed
                    game.input.brake = pad.buttonB.isPressed
                    game.input.fire = pad.rightTrigger.value > 0.15
                    game.input.focusAim = pad.leftTrigger.value > 0.15
                }
                if edge("rb", pad.rightShoulder.isPressed) {
                    game.input.missilePressed = true
                }
                if edge("lb", pad.leftShoulder.isPressed) {
                    game.input.flarePressed = true
                }
                if edge("x", pad.buttonX.isPressed)
                    || edge("dl", pad.dpad.left.isPressed)
                    || edge("dr", pad.dpad.right.isPressed) {
                    game.input.targetPressed = true
                }
                if edge("y", pad.buttonY.isPressed) {
                    game.input.cameraPressed = true
                }
                if edge("du", pad.dpad.up.isPressed) {
                    game.input.throttle = min(1, game.input.throttle + 0.15)
                }
                if edge("dd", pad.dpad.down.isPressed) {
                    game.input.throttle = max(0.15, game.input.throttle - 0.15)
                }
                if edge("options", pad.buttonOptions?.isPressed ?? false) {
                    game.pause()
                    game.screen = .objectives
                }
                if edge("menu", pad.buttonMenu.isPressed) {
                    game.input.pausePressed = true
                }
                // Keep edge state fresh for buttons shared with menus.
                _ = edge("a", pad.buttonA.isPressed)
                _ = edge("b", pad.buttonB.isPressed)
                navDirX = 0; navDirY = 0
            } else {
                // Menu navigation: D-pad edges + either stick with repeat.
                if edge("du", pad.dpad.up.isPressed) {
                    game.padMenu(dx: 0, dy: -1, confirm: false, back: false)
                }
                if edge("dd", pad.dpad.down.isPressed) {
                    game.padMenu(dx: 0, dy: 1, confirm: false, back: false)
                }
                if edge("dl", pad.dpad.left.isPressed)
                    || edge("lb", pad.leftShoulder.isPressed) {
                    game.padMenu(dx: -1, dy: 0, confirm: false, back: false)
                }
                if edge("dr", pad.dpad.right.isPressed)
                    || edge("rb", pad.rightShoulder.isPressed) {
                    game.padMenu(dx: 1, dy: 0, confirm: false, back: false)
                }
                let dirX = abs(lx) >= abs(rx)
                    ? (lx > 0.55 ? 1 : lx < -0.55 ? -1 : 0)
                    : (rx > 0.55 ? 1 : rx < -0.55 ? -1 : 0)
                let dirY = abs(ly) >= abs(ry)
                    ? (ly < -0.55 ? 1 : ly > 0.55 ? -1 : 0)
                    : (ry < -0.55 ? 1 : ry > 0.55 ? -1 : 0)
                let now = CACurrentMediaTime()
                if dirX != navDirX || dirY != navDirY {
                    navDirX = dirX; navDirY = dirY
                    if dirX != 0 || dirY != 0 {
                        game.padMenu(dx: dirX, dy: dirY,
                                     confirm: false, back: false)
                    }
                    navNextAt = now + 0.38
                } else if (dirX != 0 || dirY != 0) && now >= navNextAt {
                    game.padMenu(dx: dirX, dy: dirY, confirm: false, back: false)
                    navNextAt = now + 0.16
                }
                if edge("a", pad.buttonA.isPressed) {
                    game.padMenu(dx: 0, dy: 0, confirm: true, back: false)
                }
                if edge("b", pad.buttonB.isPressed) {
                    game.padMenu(dx: 0, dy: 0, confirm: false, back: true)
                }
                if edge("options", pad.buttonOptions?.isPressed ?? false),
                   game.screen == .pause {
                    game.screen = .objectives
                }
                if edge("menu", pad.buttonMenu.isPressed) {
                    if game.screen == .pause { game.resume() }
                    else if game.screen != .settings { game.screen = .settings }
                }
                _ = edge("x", pad.buttonX.isPressed)
                _ = edge("y", pad.buttonY.isPressed)
            }
        }

        /// Micro gamepad fallback (e.g. Siri Remote): dpad flies, A fires,
        /// X launches a missile, Menu pauses; menus use dpad/A/Menu.
        private func pollMicroPad(_ controller: GCController) {
            guard let m = controller.microGamepad else { return }
            let wire = shortPadName(controller.vendorName ?? "Controller")
            let lx = Double(m.dpad.xAxis.value), ly = Double(m.dpad.yAxis.value)
            let a = m.buttonA.isPressed
            let x = m.buttonX.isPressed
            let menu = m.buttonMenu.isPressed
            let activity = a || x || menu || abs(lx) > 0.35 || abs(ly) > 0.35
            if activity {
                if !game.input.padActive { game.input.padActive = true }
                if game.input.touchActive { game.input.touchActive = false }
                if game.padName != wire { game.padName = wire }
            }
            let flying = game.screen == .flying
            if flying {
                if game.input.padActive {
                    game.input.roll = lx
                    game.input.pitch = ly
                    game.input.fire = a
                }
                if edge("mrb", x) { game.input.missilePressed = true }
                if edge("mm", menu) { game.input.pausePressed = true }
                _ = edge("ma", a)
                navDirX = 0; navDirY = 0
            } else {
                if edge("mdu", ly > 0.55) {
                    game.padMenu(dx: 0, dy: -1, confirm: false, back: false)
                }
                if edge("mdd", ly < -0.55) {
                    game.padMenu(dx: 0, dy: 1, confirm: false, back: false)
                }
                if edge("mdl", lx < -0.55) {
                    game.padMenu(dx: -1, dy: 0, confirm: false, back: false)
                }
                if edge("mdr", lx > 0.55) {
                    game.padMenu(dx: 1, dy: 0, confirm: false, back: false)
                }
                if edge("ma", a) {
                    game.padMenu(dx: 0, dy: 0, confirm: true, back: false)
                }
                if edge("mx", x) {
                    game.padMenu(dx: 0, dy: 0, confirm: false, back: true)
                }
                if edge("mm", menu) {
                    if game.screen == .pause { game.resume() }
                    else if game.screen != .settings { game.screen = .settings }
                }
            }
        }

        private func deadzoned(_ x: Float, _ y: Float) -> (Double, Double) {
            let dx = Double(x), dy = Double(y)
            let mag = hypot(dx, dy)
            let dz = 0.12
            guard mag >= dz, mag > 0 else { return (0, 0) }
            let scaled = min(1, (mag - dz) / (1 - dz)) / mag
            return (dx * scaled, dy * scaled)
        }

        private func clearFlightInputs() {
            game.input.pitch = 0
            game.input.roll = 0
            game.input.boost = false
            game.input.brake = false
            game.input.fire = false
            game.input.focusAim = false
        }

        // MARK: Keyboard

        private func pollKeyboard() {
            guard let kb = GCKeyboard.coalesced?.keyboardInput else { return }
            func key(_ code: GCKeyCode) -> Bool {
                kb.button(forKeyCode: code)?.isPressed ?? false
            }
            let flying = game.screen == .flying
            if flying {
                let pitch = (key(.keyW) || key(.upArrow) ? 1.0 : 0)
                    - (key(.keyS) || key(.downArrow) ? 1.0 : 0)
                let roll = (key(.keyD) || key(.rightArrow) ? 1.0 : 0)
                    - (key(.keyA) || key(.leftArrow) ? 1.0 : 0)
                let anyKey = pitch != 0 || roll != 0
                    || key(.leftShift) || key(.rightShift) || key(.leftControl)
                    || key(.spacebar) || key(.keyF)
                if anyKey {
                    keyboardDriving = true
                    game.input.padActive = false
                    game.input.touchActive = false
                }
                if keyboardDriving {
                    game.input.pitch = pitch
                    game.input.roll = roll
                    game.input.boost = key(.leftShift) || key(.rightShift)
                    game.input.brake = key(.leftControl)
                    game.input.fire = key(.spacebar)
                    game.input.focusAim = key(.keyF)
                    if !anyKey { keyboardDriving = false }
                }
                if edge("k-missile", key(.keyG) || key(.returnOrEnter)) {
                    game.input.missilePressed = true
                }
                if edge("k-flare", key(.keyV)) { game.input.flarePressed = true }
                if edge("k-target", key(.keyX)) { game.input.targetPressed = true }
                if edge("k-camera", key(.keyC)) { game.input.cameraPressed = true }
                if edge("k-thr-up", key(.keyE)) {
                    game.input.throttle = min(1, game.input.throttle + 0.15)
                }
                if edge("k-thr-dn", key(.keyQ)) {
                    game.input.throttle = max(0.15, game.input.throttle - 0.15)
                }
                if edge("k-objectives", key(.tab)) {
                    game.pause()
                    game.screen = .objectives
                }
                if edge("k-pause", key(.keyP) || key(.escape)) {
                    game.input.pausePressed = true
                }
                game.input.lookBack = key(.keyB)
                if edge("k-mute", key(.keyM)) {
                    game.save.settings.muted.toggle()
                    game.applySettings()
                }
            } else {
                if edge("k-up", key(.upArrow) || key(.keyW)) {
                    game.padMenu(dx: 0, dy: -1, confirm: false, back: false)
                }
                if edge("k-down", key(.downArrow) || key(.keyS)) {
                    game.padMenu(dx: 0, dy: 1, confirm: false, back: false)
                }
                if edge("k-left", key(.leftArrow) || key(.keyA)) {
                    game.padMenu(dx: -1, dy: 0, confirm: false, back: false)
                }
                if edge("k-right", key(.rightArrow) || key(.keyD)) {
                    game.padMenu(dx: 1, dy: 0, confirm: false, back: false)
                }
                if edge("k-confirm", key(.returnOrEnter) || key(.spacebar)) {
                    game.padMenu(dx: 0, dy: 0, confirm: true, back: false)
                }
                if edge("k-back", key(.escape)) {
                    game.padMenu(dx: 0, dy: 0, confirm: false, back: true)
                }
                if edge("k-pause", key(.keyP)), game.screen == .pause {
                    game.resume()
                }
            }
        }
    }
}
