import Foundation
import simd
import Combine

enum Screen: Equatable {
    case menu, missions, hangar, upgrades, bounties, stats, objectives
    case settings, help, pause, summary, flying
}
struct Marker: Identifiable {
    let id = UUID()
    var x: Double = 0
    var y: Double = 0
    var kind: String
    var label: String
    var locked: Bool
    var pos: SIMD3<Double> = SIMD3(repeating: 0)
    init(kind: String, label: String, locked: Bool, pos: SIMD3<Double>) {
        self.kind = kind; self.label = label; self.locked = locked; self.pos = pos
    }
}
struct HudSnapshot {
    var speedKt: Double = 0
    var altM: Double = 0
    var hull: Double = 0
    var maxHull: Double = 1
    var missiles: Double = 0
    var flares: Double = 0
    var heat: Double = 0
    var overheated = false
    var throttle: Double = 0.62
    var lockProgress: Double = 0
    var locked = false
    var lockName: String = ""
    var lockDist: Double = 0
    var focusAim = false
    var warning: String? = nil
    var stallWarn = false
    var regionName: String? = nil
    var markers: [Marker] = []
    var leadX: Double? = nil
    var leadY: Double? = nil
    var fps: Double = 0
    var frameMs: Double = 0
    var onePercentLow: Double = 0
    var displayHz: Double = 0
    var capReason: String = ""
    var tier: String = ""
    var governorState: String = ""
    var cpuMs: Double = 0; var gpuMs: Double = 0; var simMs: Double = 0
    var drawCalls: Int = 0; var triangles: Int = 0
}
final class Enemy: Identifiable {
    let id: Int; var kind: String // drone | ace
    var pos: SIMD3<Double>; var quat = simd_quatd(ix: 0, iy: 0, iz: 0, r: 1)
    var hp: Double; var maxHp: Double; var speed: Double; var agility: Double
    var fireCd: Double; var mslCd: Double; var phase: Double
    var center: SIMD3<Double>; var bounty: BountyDef?; var name: String
    var radius: Double; var dead = false; var elite = false
    var attackTower = false, attackTransport = false
    var color: Int; var burstLeft = 0
    var aiState = "patrol"; var aiT: Double = 0; var fleeCount = 0
    var state = "patrol"; var stateT: Double = 0
    var vel = SIMD3<Double>(repeating: 0); var curSpeed: Double = 0
    var bank: Double = 0; var home = SIMD3<Double>(repeating: 0)
    var patrolA: Double = 0; var rally = SIMD3<Double>(repeating: 0)
    var evadeDir: Double = 1; var burst = 0; var burstT: Double = 0
    var smokeT: Double = 0
    var fleeCd: Double = 0; var aiSeed: Double
    init(id: Int, kind: String, pos: SIMD3<Double>, hp: Double, speed: Double,
         agility: Double, name: String, radius: Double, color: Int) {
        self.id = id; self.kind = kind; self.pos = pos
        self.hp = hp; self.maxHp = hp; self.speed = speed; self.agility = agility
        self.name = name; self.radius = radius; self.color = color
        self.center = pos; self.home = pos; self.curSpeed = speed; self.phase = Double.random(in: 0..<10)
        self.aiSeed = Double.random(in: 0..<10)
        self.fireCd = 1; self.mslCd = 4
    }
    func fwd() -> SIMD3<Double> { quat.act(SIMD3(0, 0, -1)) }
}
final class GroundTarget: Identifiable {
    let id: Int; var kind: String // turret | sam | depot
    var pos: SIMD3<Double>; var baseY: Double; var rotY: Double
    var hp: Double; var maxHp: Double; var fireCd: Double; var mslCd: Double
    var name: String; var radius: Double; var dead = false; var burstLeft = 0
    var burst = 0; var burstT: Double = 0
    init(id: Int, kind: String, pos: SIMD3<Double>, baseY: Double, rotY: Double, hp: Double) {
        self.id = id; self.kind = kind; self.pos = pos; self.baseY = baseY
        self.rotY = rotY; self.hp = hp; self.maxHp = hp
        self.name = kind == "turret" ? "AA Turret" : kind == "sam" ? "SAM Site" : "Fuel Depot"
        self.radius = kind == "depot" ? 12 : 9.5
        self.fireCd = 1.4 + Double.random(in: 0..<1.4)
        self.mslCd = 3 + Double.random(in: 0..<3)
    }
}
final class Bullet {
    var pos: SIMD3<Double>; var prev: SIMD3<Double>; var vel: SIMD3<Double>
    var dmg: Double; var life: Double; var friendly: Bool; var dead = false
    init(pos: SIMD3<Double>, prev: SIMD3<Double>, vel: SIMD3<Double>,
         life: Double, friendly: Bool, dmg: Double) {
        self.pos = pos; self.prev = prev; self.vel = vel
        self.life = life; self.friendly = friendly; self.dmg = dmg
    }
}
final class MissileEnt {
    var pos: SIMD3<Double>; var vel: SIMD3<Double>
    var targetEnemy: Enemy?; var targetGround: GroundTarget?
    var friendly: Bool; var dmg: Double; var life: Double = 14
    var broken = false; var smokeT: Double = 0; var dead = false
    var decoy = false; var trailT: Double = 0
    var quat = simd_quatd(ix: 0, iy: 0, iz: 0, r: 1)
    init(pos: SIMD3<Double>, vel: SIMD3<Double>, friendly: Bool, dmg: Double = 85) {
        self.pos = pos; self.vel = vel; self.friendly = friendly; self.dmg = dmg
    }
}
final class Particle {
    var pos: SIMD3<Double>; var vel: SIMD3<Double>
    var life: Double; var maxLife: Double; var size: Double
    var color: SIMD3<Float>; var grav: Double; var mode: String
    init(pos: SIMD3<Double>, vel: SIMD3<Double>, life: Double,
         maxLife: Double, size: Double, color: SIMD3<Float>,
         grav: Double, mode: String) {
        self.pos = pos; self.vel = vel; self.life = life
        self.maxLife = maxLife; self.size = size; self.color = color
        self.grav = grav; self.mode = mode
    }
}
final class Pickup {
    var pos: SIMD3<Double>; var amount: Double; var life: Double = 30
    var dead = false
    init(pos: SIMD3<Double>, amount: Double) { self.pos = pos; self.amount = amount }
}
final class RingEnt {
    var pos: SIMD3<Double>; var heading: Double; var done = false
    var event = false; var low = false; var expiresAt: Double = 0
    init(pos: SIMD3<Double>, heading: Double) { self.pos = pos; self.heading = heading }
}
final class Rubble {
    var pos: SIMD3<Double>; var vel: SIMD3<Double>
    var rot: Double; var rotV: Double; var scale: Double; var settled = false
    init(pos: SIMD3<Double>, vel: SIMD3<Double>, rot: Double,
         rotV: Double, scale: Double) {
        self.pos = pos; self.vel = vel; self.rot = rot
        self.rotV = rotV; self.scale = scale
    }
}
final class DynTree {
    var pos: SIMD3<Double>; var vel: SIMD3<Double>
    var quat = simd_quatd(ix: 0, iy: 0, iz: 0, r: 1)
    var angVel: SIMD3<Double>; var scale: Double; var kind: String
    var color: Int; var rest = false; var settled = false
    var ang = SIMD3<Double>(repeating: 0)
    init(pos: SIMD3<Double>, vel: SIMD3<Double>, angVel: SIMD3<Double>,
         scale: Double, kind: String, color: Int) {
        self.pos = pos; self.vel = vel; self.angVel = angVel
        self.scale = scale; self.kind = kind; self.color = color
    }
}
struct Prop {
    var id: Int; var kind: String // pine|fir|round|cactus|dead|rock|mesa|building
    var x: Double; var z: Double; var y: Double
    var scale: Double; var rotY: Double; var color: Int
    var w: Double = 0; var top: Double = 0 // buildings collision / rock sy / mesa height
    var d: Double = 0 // mesa depth scale
}
struct Cloud {
    var pos: SIMD3<Double>; var scale: Double; var drift: Double
    var seed: Double = 0
}
final class WaterPatch {
    var cx: Double; var cz: Double; var cells = 28; var cell: Double = 20
    var h: [Double]; var v: [Double]; var alpha: [Double]
    var calmT: Double = 0; var energy: Double = 1
    init(cx: Double, cz: Double) {
        self.cx = cx; self.cz = cz
        h = [Double](repeating: 0, count: cells * cells)
        v = h; alpha = h
    }
}
struct MissionState {
    var type: String = "free"; var kills = 0; var groundKills = 0
    var gatesDone = 0; var timer: Double = 0; var timeLimit: Double = 0
    var towerHp: Double = 650; var towerMax: Double = 650
    var wave = 0; var spawnT: Double = 3; var earned: Double = 0
    var phase = 0; var finished = false; var weapon: String? = nil
    var startElapsed: Double = 0; var need = 0; var score = 0
    var eventT: Double = 26; var craterCount = 0
    var markerPos: SIMD3<Double>? = nil
    var bridgeSegs: [(x: Double, z: Double, deckY: Double, depotId: Int, dropT: Double)] = []
    var bridgeWinT: Double = 0; var runwayCraters = 0
    var huntBountyId: String? = nil; var huntMissiles = 0
    var huntDamage: Double = 0; var huntStart: Double = 0
}

final class Game: ObservableObject {
    @Published var screen: Screen = .menu
    @Published var hud = HudSnapshot()
    @Published var save: SaveState
    @Published var toast: String? = nil
    @Published var objective: String = ""
    @Published var objectiveSub: String = ""
    @Published var summaryTitle: String = ""
    @Published var summaryBody: String = ""
    @Published var summaryRows: [(String, String)] = []
    @Published var canNextMission: Bool = false
    @Published var focusIndex: Int = 0
    @Published var padName: String = ""
    var input = InputState()
    var markers: [Marker] = []
    var lead: SIMD3<Double>? = nil
    let player = Player()
    var governor: Governor
    var enemies: [Enemy] = []
    var groundTargets: [GroundTarget] = []
    var bullets: [Bullet] = []
    var missiles: [MissileEnt] = []
    var particles: [Particle] = []
    var pickups: [Pickup] = []
    var rings: [RingEnt] = []
    var rubble: [Rubble] = []
    var dynTrees: [DynTree] = []
    var waterPatches: [WaterPatch] = []
    var clouds: [Cloud] = []
    var propsByChunk: [Int64: [Prop]] = [:]
    var scatteredChunks: Set<Int64> = []
    var scatterJobs: [Int64: ScatterJob] = [:]
    var chunkTreeCounts: [Int64: [String: Int]] = [:]
    static func chunkKey(_ gx: Int, _ gz: Int) -> Int64 { (Int64(gx + 512) << 32) | Int64(gz + 512) }
    var buildings: [Prop] = []
    var villagePositions: [(x: Double, z: Double)] = []
    var destroyedProps: Set<Int> = []
    var transport: Enemy? = nil
    var mission: MissionDef? = nil
    var ms: MissionState? = nil
    var freeFlight = false
    var elapsed: Double = 0
    var lockEnemy: Enemy? = nil
    var lockGround: GroundTarget? = nil
    var lockProgress: Double = 0
    var lockGrace: Double = 0
    var lockBeepT: Double = 0
    var radarFilter = 0 // 0 all, 1 air, 2 ground
    var cameraMode = 0 // 0 chase, 1 cockpit, 2 far
    var warnMissile: Double = 0
    var toastT: Double = 0
    var regionToast: String? = nil
    var regionToastT: Double = 0
    var towerHp: Double = 100
    var shake: Double = 0
    var toastUntil: Double = 0
    var warning: String? = nil
    var warningUntil: Double = 0
    var lastRegion: String? = nil
    var regionToastAt: Double = -99
    var directorT: Double = 0
    var waterSimAcc: Double = 0
    var deathTimer: Double = -1
    var sessionCraters: [Crater]? = nil
    var nextId = 1
    var menuOrbitT: Double = 0
    var hudT: Double = 0
    var autosaveT: Double = 0
    var displayHz: Double = 120
    var perfCpuMs = 0.0, perfGpuMs = 0.0, perfSimMs = 0.0
    var perfDrawCalls = 0, perfTriangles = 0
    // camera projection set by renderer for markers/lead
    var camPos = SIMD3<Double>(0, 300, 0)
    var camFwd = SIMD3<Double>(0, 0, -1)
    var camRight = SIMD3<Double>(1, 0, 0)
    var camUp = SIMD3<Double>(0, 1, 0)
    var camFovY: Double = 66 * .pi / 180
    var camAspect: Double = 2

    init() {
        save = SaveManager.load()
        governor = Governor(nativeHz: 120)
        syncSettings()
        // Web initial world is forest / seed 42 / golden (free flight uses 777).
        rebuildWorld(biome: "forest", seed: 42, time: "golden", weather: "clear")
        resetPlayerAt(-300, max(360, Core.heightAt(-300, 320) + 250), 320, heading: 0.8)
        if ProcessInfo.processInfo.arguments.contains("-autofly") {
            startFreeFlight()
            ms?.startElapsed = elapsed
        }
    }
    func syncSettings() {
        Core.aiScale = save.settings.aiScale
        Core.hullRegenSetting = save.settings.hullRegen
        AudioEngine.shared.muted = save.settings.muted
        AudioEngine.shared.musicEnabled = save.settings.music
        Haptics.enabled = save.settings.rumble
    }
    func applySettings() {
        syncSettings()
        SaveManager.save(save)
        objectWillChange.send()
    }
    var jetDef: JetDef {
        DataTables.JETS.first { $0.id == save.jet } ?? DataTables.JETS[0]
    }
    var skinDef: SkinDef {
        DataTables.SKINS.first { $0.id == save.skin } ?? DataTables.SKINS[0]
    }
    private var statsCache: [String: Double]? = nil
    private var statsKey = ""
    func stats() -> [String: Double] {
        let key = "\(save.jet)|\(save.upgrades)"
        if key == statsKey, let c = statsCache { return c }
        let j = jetDef
        let coreJet = Core.Jet(id: j.id, price: j.price, speed: j.speed,
                               agility: j.agility, armor: j.armor,
                               cannon: j.cannon, missiles: j.missiles, radar: j.radar)
        var out = Core.stats(jet: coreJet, upgrades: save.upgrades)
        out["maxFlares"] = out["flares"]
        out["heatPerShot"] = 0.045
        statsCache = out; statsKey = key
        return out
    }
    func fmt(_ n: Double) -> String {
        let v = Int(n.rounded())
        let f = NumberFormatter(); f.numberStyle = .decimal
        return "$" + (f.string(from: NSNumber(value: v)) ?? "\(v)")
    }
    func showToast(_ msg: String) {
        toast = msg; toastT = 2.2; toastUntil = elapsed + 2.2
    }
    func earnCash(_ n0: Double, _ label: String) {
        var n = (n0 * (Core.diff()["reward"] ?? 1)).rounded()
        if save.ngPlus { n *= 2 }
        save.cash += n
        if ms != nil { ms!.earned += n }
        showToast("+\(fmt(n)) · \(label)")
        AudioEngine.shared.sfx("cash")
        autosaveSoon()
    }
    func earnXP(_ n0: Double) {
        func rank(_ xp: Double) -> String {
            var r = DataTables.RANKS.first?.name ?? "Cadet"
            for x in DataTables.RANKS where xp >= x.xp { r = x.name }
            return r
        }
        let before = rank(save.xp)
        save.xp += (n0 * (Core.diff()["reward"] ?? 1)).rounded()
        let after = rank(save.xp)
        if after != before {
            let idx = DataTables.RANKS.firstIndex { $0.name == after } ?? 0
            let bonus = (DataTables.ECONOMY["rankBonusBase"] ?? 600)
                + Double(idx) * (DataTables.ECONOMY["rankBonusStep"] ?? 350)
            save.cash += bonus
            showToast("Rank up: \(after) · +\(fmt(bonus))")
            AudioEngine.shared.sfx("win"); Haptics.fire("win")
        }
        autosaveSoon()
    }
    func autosaveSoon() { autosaveT = 0.3 }
    func autosaveNow() { SaveManager.save(save) }
    func nid() -> Int { defer { nextId += 1 }; return nextId }

    // MARK: world generation (deterministic scatter, JS rebuildWorld parity)
    func rebuildWorld(biome: String, seed: Double, time: String, weather: String,
                      preserveCraters: Bool = false) {
        Core.worldCfg = Core.WorldCfg(biome: biome, seed: seed, time: time, weather: weather)
        if !preserveCraters { Core.craters = []; destroyedProps = [] }
        enemies = []; groundTargets = []; bullets = []; missiles = []
        particles = []; pickups = []; rings = []; rubble = []; dynTrees = []
        waterPatches = []; transport = nil
        lockEnemy = nil; lockGround = nil; lockProgress = 0
        propsByChunk = [:]; scatteredChunks = []; scatterJobs = [:]
        chunkTreeCounts = [:]; buildings = []; villagePositions = []
        let b = Core.biome()
        // towns / villages (JS positions formula)
        if biome == "city" {
            makeTown(Core.CITY.x, Core.CITY.z, Core.CITY.r, 360, 36, 241, 0)
        } else if biome == "coast" {
            makeTown(520, 520, 210, 90, 20, 75, 0)
        }
        let villageCount = biome == "city" ? 4 : 6
        for vi in 0..<villageCount {
            let va = Core.rand(seed * 3.1 + Double(vi) * 17.7) * Double.pi * 2
            let vr = 2300 + Core.rand(seed * 5.3 + Double(vi) * 23.9) * 3300
            let vx = cos(va) * vr, vz = sin(va) * vr
            if Core.heightAt(vx, vz) < b.water + 6 { continue }
            if hypot(vx - Core.CITY.x, vz - Core.CITY.z) < 700 { continue }
            villagePositions.append((vx, vz))
            makeTown(vx, vz, 150 + Core.rand(Double(vi) * 7.1) * 90,
                     26 + Int(Core.rand(Double(vi) * 9.3) * 16),
                     14, 52, Double(vi) * 131.7)
        }
        // tower building collision prop
        let tp = towerXZ()
        let tfg = Core.footprintGround(tp.x, tp.z, 30, 30, 0)
        addProp(Prop(id: nid(), kind: "tower", x: tp.x, z: tp.z, y: tfg.min - 3,
                     scale: 1, rotY: 0, color: 0xffe2b0, w: 28, top: tfg.min + 286))
        // Vegetation / rocks / mesas scatter per 800u chunk on demand
        // (ensureScatterChunk, exact web startScatter parity).
        // Clouds: 150 soft billboards (web cloudData formula).
        clouds = (0..<150).map { ci in
            let i = Double(ci)
            return Cloud(
                pos: SIMD3((Core.rand(i * 3.3 + seed) - 0.5) * 15000,
                           740 + Core.rand(i * 6.7) * 380,
                           (Core.rand(i * 4.9 + seed) - 0.5) * 15000),
                scale: 120 + Core.rand(i * 8.1) * 200,
                drift: 5 + Core.rand(i * 11.7) * 9,
                seed: Core.rand(i * 13.9))
        }
        lastRegion = nil
    }
    // MARK: - per-chunk scatter (1:1 JS startScatter / stepScatter / finalize)
    private func scatterId(_ gx: Int, _ gz: Int, _ index: Int) -> Int {
        let a = Int64(gx & 0xFFFF), b = Int64(gz & 0xFFFF)
        return Int((a << 40) | (b << 24) | Int64(index & 0xFFFFFF))
    }
    private static func hsl(_ h0: Double, _ s: Double, _ l: Double) -> Int {
        let h = ((h0.truncatingRemainder(dividingBy: 1)) + 1)
            .truncatingRemainder(dividingBy: 1)
        func hue(_ p: Double, _ q: Double, _ t0: Double) -> Double {
            var t = t0
            if t < 0 { t += 1 }; if t > 1 { t -= 1 }
            if t < 1 / 6 { return p + (q - p) * 6 * t }
            if t < 1 / 2 { return q }
            if t < 2 / 3 { return p + (q - p) * (2 / 3 - t) * 6 }
            return p
        }
        let r: Double, g: Double, b: Double
        if s == 0 { r = l; g = l; b = l } else {
            let q = l < 0.5 ? l * (1 + s) : l + s - l * s
            let p = 2 * l - q
            r = hue(p, q, h + 1 / 3); g = hue(p, q, h); b = hue(p, q, h - 1 / 3)
        }
        func c(_ v: Double) -> Int { Int(max(0, min(255, (v * 255).rounded()))) }
        return (c(r) << 16) | (c(g) << 8) | c(b)
    }
    private func treeColor(kind: String, reg: String, tint: Double) -> Int {
        if kind == "cactus" {
            return Game.hsl(0.33 + tint * 0.04, 0.42, 0.3 + tint * 0.13)
        }
        if kind == "dead" {
            return Game.hsl(0.08, 0.14, 0.62 + tint * 0.2)
        }
        let tc = (Core.REGIONS[reg] ?? Core.REGIONS["forest"]!).treeCol
        let a = Core.hex(tc[0]), b = Core.hex(tc[1]), c = Core.hex(tc[2])
        let lo = tint < 0.5 ? a : b, hi = tint < 0.5 ? b : c
        let f = Float((tint * 2).truncatingRemainder(dividingBy: 1))
        let m = lo + (hi - lo) * f
        return (Int((m.x * 255).rounded()) << 16)
            | (Int((m.y * 255).rounded()) << 8) | Int((m.z * 255).rounded())
    }
    /// Sliced state for one web scatter chunk (startScatter/stepScatter).
    final class ScatterJob {
        let key: Int64, gcx: Int, gcz: Int
        let cx: Double, cz: Double
        let seedBase: Double, target: Int, centerRegion: String
        let biome: Core.Biome, cfg: Core.WorldCfg
        var accepted = 0, attempts = 0, phase = 0
        var rn = 0, rg = 0, mn = 0, mg = 0
        var props: [Prop] = []
        let rockTarget: Int
        init(gcx: Int, gcz: Int) {
            self.gcx = gcx; self.gcz = gcz
            key = Game.chunkKey(gcx, gcz)
            cx = Double(gcx) * 800; cz = Double(gcz) * 800
            biome = Core.biome(); cfg = Core.worldCfg
            centerRegion = Core.regionAt(cx, cz)
            let perChunk = (biome.tree * pow(800.0 / 4700.0, 2)).rounded()
            target = max(6, Int((perChunk
                * (Core.REGIONS[centerRegion]?.density ?? 0.8)).rounded()))
            seedBase = cfg.seed * 7919 + cx * 0.731 + cz * 1.317
            rockTarget = centerRegion == "desert" ? 22
                : centerRegion == "snow" ? 18 : 12
        }
    }
    /// Advance one scatter job; budgetSec <= 0 runs to completion.
    private func stepScatterJob(_ j: ScatterJob, budgetSec: Double) -> Bool {
        let t0 = CFAbsoluteTimeGetCurrent()
        let cx = j.cx, cz = j.cz, seedBase = j.seedBase
        let b = j.biome, cfg = j.cfg
        if j.phase == 0 {
            while j.accepted < j.target && j.attempts < j.target * 6 + 80 {
                j.attempts += 1
                let attempts = j.attempts
                let a = Double(attempts)
                let px = cx + (Core.rand(seedBase + a * 3.71) - 0.5) * 800
                let pz = cz + (Core.rand(seedBase + a * 5.93) - 0.5) * 800
                let reg = Core.regionAt(px, pz)
                let snowW = Core.regionWeights(px, pz)["snow"] ?? 0
                let ph = Core.heightAt(px, pz)
                let minH = reg == "swamp" ? b.water + 0.6 : b.water + 4
                if ph >= minH && ph <= b.snow + 120 - snowW * 160
                    && !(cfg.biome == "city"
                        && hypot(px - Core.CITY.x, pz - Core.CITY.z) < Core.CITY.r * 0.98)
                    && hypot(px + 900, pz - 900) >= 190
                    && hypot(px - Core.towerPos.x, pz - Core.towerPos.z) >= 80
                    && abs(Core.heightAt(px + 18, pz) - ph) <= 26 {
                    let cluster = Core.vnoise(px * 0.0011 + cfg.seed * 3,
                                              pz * 0.0011 + cfg.seed * 5)
                    let gate: Double = reg == "forest" ? 0.3 : reg == "swamp" ? 0.42
                        : reg == "plains" ? 0.5 : 0.12
                    var pass = !(cluster < gate && Core.rand(seedBase + a * 1.31) > 0.14)
                    if pass && reg == "plains" {
                        let wx = ((px.truncatingRemainder(dividingBy: 300) + 300)
                            .truncatingRemainder(dividingBy: 300) + 300)
                            .truncatingRemainder(dividingBy: 300)
                        let wz = ((pz.truncatingRemainder(dividingBy: 300) + 300)
                            .truncatingRemainder(dividingBy: 300) + 300)
                            .truncatingRemainder(dividingBy: 300)
                        let ex = min(abs(wx), 300 - abs(wx))
                        let ez = min(abs(wz), 300 - abs(wz))
                        if min(ex, ez) > 30 && Core.rand(seedBase + a * 1.97) > 0.22 {
                            pass = false
                        }
                    }
                    if pass {
                        let kr = Core.rand(seedBase + a * 2.17)
                        let kind: String
                        switch reg {
                        case "desert": kind = kr < 0.66 ? "cactus" : kr < 0.8 ? "dead" : "round"
                        case "swamp": kind = kr < 0.44 ? "dead" : kr < 0.84 ? "round" : "pine"
                        case "snow": kind = kr < 0.6 ? "fir" : "pine"
                        case "plains": kind = kr < 0.85 ? "round" : "pine"
                        case "coast": kind = kr < 0.5 ? "round" : kr < 0.85 ? "pine" : "fir"
                        default: kind = kr < 0.54 ? "pine" : kr < 0.84 ? "fir" : "round"
                        }
                        let sc = (kind == "cactus" ? 0.8 : 0.75)
                            + Core.rand(seedBase + a * 1.73) * 1.3
                        let rot = Core.rand(seedBase + a * 2.9) * Double.pi * 2
                        let tint = Core.rand(seedBase + a * 4.3)
                        j.props.append(Prop(
                            id: scatterId(j.gcx, j.gcz, attempts), kind: kind,
                            x: px, z: pz, y: ph - 0.4, scale: sc, rotY: rot,
                            color: treeColor(kind: kind, reg: reg, tint: tint)))
                        j.accepted += 1
                    }
                }
                if budgetSec > 0 && (attempts & 3) == 0
                    && CFAbsoluteTimeGetCurrent() - t0 >= budgetSec { return false }
            }
            j.phase = 1
            if budgetSec > 0 && CFAbsoluteTimeGetCurrent() - t0 >= budgetSec {
                return false
            }
        }
        if j.phase == 1 {
            while j.rn < j.rockTarget && j.rg < 160 {
                j.rg += 1
                let rg = j.rg, a = Double(rg)
                let rx = cx + (Core.rand(seedBase + a * 7.1) - 0.5) * 800
                let rz = cz + (Core.rand(seedBase + a * 8.3) - 0.5) * 800
                let rh = Core.heightAt(rx, rz)
                if rh >= b.water + 1
                    && !(cfg.biome == "city"
                         && hypot(rx - Core.CITY.x, rz - Core.CITY.z) < Core.CITY.r) {
                    let s2 = (0.5 + Core.rand(seedBase + a * 2.9) * 2.1)
                        * ((j.centerRegion == "desert" || j.centerRegion == "snow") ? 1.7 : 1)
                    let col = Game.hsl(0.07 + Core.rand(seedBase + a * 4) * 0.04,
                                       0.18 + Core.rand(seedBase + a * 5) * 0.2,
                                       0.34 + Core.rand(seedBase + a * 6) * 0.24)
                    j.props.append(Prop(
                        id: scatterId(j.gcx, j.gcz, 100000 + rg),
                        kind: "rock", x: rx, z: rz, y: rh - 1.5,
                        scale: s2 * 14, rotY: Core.rand(seedBase + a * 2) * 3,
                        color: col, w: 0.72))
                    j.rn += 1
                }
                if budgetSec > 0 && (rg & 15) == 0
                    && CFAbsoluteTimeGetCurrent() - t0 >= budgetSec { return false }
            }
            j.phase = 2
            if budgetSec > 0 && CFAbsoluteTimeGetCurrent() - t0 >= budgetSec {
                return false
            }
        }
        if j.phase == 2 {
            if j.centerRegion == "desert" {
                while j.mn < 3 && j.mg < 60 {
                    j.mg += 1
                    let mg = j.mg, a = Double(mg)
                    let mx = cx + (Core.rand(seedBase + a * 11.3) - 0.5) * 800
                    let mz = cz + (Core.rand(seedBase + a * 12.7) - 0.5) * 800
                    let mh = Core.heightAt(mx, mz)
                    if mh >= b.water + 8 {
                        let ms = 55 + Core.rand(seedBase + a * 3.3) * 95
                        let mhgt = 34 + Core.rand(seedBase + a * 5) * 52
                        let msz = ms * (0.7 + Core.rand(seedBase + a * 6) * 0.6)
                        let col = Game.hsl(0.055, 0.42,
                                           0.4 + Core.rand(seedBase + a * 7) * 0.14)
                        j.props.append(Prop(
                            id: scatterId(j.gcx, j.gcz, 200000 + mg),
                            kind: "mesa", x: mx, z: mz, y: mh - 7,
                            scale: ms, rotY: Core.rand(seedBase + a * 4) * .pi,
                            color: col, w: mhgt, d: msz))
                        j.mn += 1
                    }
                    if budgetSec > 0 && (mg & 15) == 0
                        && CFAbsoluteTimeGetCurrent() - t0 >= budgetSec { return false }
                }
            }
            j.phase = 3
        }
        return true
    }
    private func commitScatterJob(_ j: ScatterJob) {
        scatterJobs[j.key] = nil
        guard !scatteredChunks.contains(j.key) else { return }
        scatteredChunks.insert(j.key)
        if !j.props.isEmpty {
            propsByChunk[j.key, default: []].append(contentsOf: j.props)
        }
        var counts: [String: Int] = [:]
        for p in j.props { counts[p.kind, default: 0] += 1 }
        chunkTreeCounts[j.key] = counts
    }
    /// Generate one web chunk's trees/rocks/mesas synchronously (chunk
    /// center = gx*800, gz*800, spanning ±400). Deterministic, idempotent.
    @discardableResult
    func ensureScatterChunk(_ gcx: Int, _ gcz: Int) -> Bool {
        let key = Game.chunkKey(gcx, gcz)
        if scatteredChunks.contains(key) { return false }
        let j = scatterJobs[key] ?? ScatterJob(gcx: gcx, gcz: gcz)
        while !stepScatterJob(j, budgetSec: 0) {}
        commitScatterJob(j)
        return true
    }
    /// Time-budgeted streaming scatter around (focusX, focusZ): nearest
    /// chunks first, matching web queueFrameJob budget slices.
    func pumpScatter(focusX: Double, focusZ: Double, radius: Double,
                     budgetMs: Double) {
        let ccx = Int((focusX / 800).rounded())
        let ccz = Int((focusZ / 800).rounded())
        let reach = Int(ceil(radius / 800)) + 1
        var todo: [(Double, Int, Int)] = []
        for dx in -reach...reach {
            for dz in -reach...reach {
                let gx = ccx + dx, gz = ccz + dz
                let key = Game.chunkKey(gx, gz)
                if scatteredChunks.contains(key) { continue }
                let cx = Double(gx) * 800, cz = Double(gz) * 800
                if abs(cx) > Core.WORLD || abs(cz) > Core.WORLD { continue }
                let d = hypot(cx - focusX, cz - focusZ)
                if d > radius { continue }
                todo.append((d, gx, gz))
            }
        }
        if todo.isEmpty { return }
        todo.sort { $0.0 < $1.0 }
        let deadline = CFAbsoluteTimeGetCurrent() + max(0.0005, budgetMs / 1000)
        for (_, gx, gz) in todo {
            let key = Game.chunkKey(gx, gz)
            if scatteredChunks.contains(key) { continue }
            let j = scatterJobs[key] ?? {
                let nj = ScatterJob(gcx: gx, gcz: gz)
                scatterJobs[key] = nj
                return nj
            }()
            let remain = deadline - CFAbsoluteTimeGetCurrent()
            if stepScatterJob(j, budgetSec: remain) {
                commitScatterJob(j)
            }
            if CFAbsoluteTimeGetCurrent() >= deadline { break }
        }
    }
    func buildingFloorAt(_ x: Double, _ z: Double) -> Double {
        var floor = -1e9
        for b in buildings {
            let hw = max(b.w, 14)
            if abs(x - b.x) < hw && abs(z - b.z) < hw {
                floor = max(floor, b.top + 3.2)
            }
        }
        return floor
    }
    func towerXZ() -> (x: Double, z: Double) {
        Core.worldCfg.biome == "city" ? (Core.CITY.x, Core.CITY.z) : (520, -320)
    }
        func addProp(_ p: Prop) {
        // Chunks are centered on multiples of 800 (web CHUNK grid).
        let key = Game.chunkKey(Int((p.x / 800).rounded()),
                                Int((p.z / 800).rounded()))
        propsByChunk[key, default: []].append(p)
        if p.kind == "building" || p.kind == "tower" { buildings.append(p) }
    }
    func makeTown(_ cx: Double, _ cz: Double, _ cr: Double, _ count: Int,
                  _ hMin: Double, _ hMax: Double, _ seedOff: Double) {
        let b = Core.biome()
        for i in 0..<count {
            let a = Core.rand(seedOff + Double(i) * 3.17 + Core.worldCfg.seed) * Double.pi * 2
            let rr = sqrt(Core.rand(seedOff + Double(i) * 5.71)) * cr
            let x = cx + cos(a) * rr, z = cz + sin(a) * rr
            let h = Core.heightAt(x, z)
            if h < b.water + 3 { continue }
            let rot = Core.rand(Double(i) * 7.7 + seedOff) * Double.pi
            let fg = Core.footprintGround(x, z, 16, 16, rot)
            if fg.slope > 55 { continue } // never hang off a cliff
            let bh = hMin + Core.rand(Double(i) * 11.3 + seedOff) * (hMax - hMin)
            let w = 15 + Core.rand(Double(i) * 13.9) * 20
            addProp(Prop(id: nid(), kind: "building", x: x, z: z, y: fg.min - 1,
                         scale: bh, rotY: rot, color: 0xb8bcc4, w: w,
                         top: fg.min - 1 + bh))
        }
    }
    func resetPlayerAt(_ x: Double, _ y: Double, _ z: Double, heading: Double) {
        let st = stats(); let rz = Core.realism()
        player.pos = SIMD3(x, y, z)
        player.quat = simd_quatd(angle: heading, axis: SIMD3(0, 1, 0))
        player.speed = (st["maxSpeed"] ?? 105) * 0.8
        player.throttle = 0.8; input.throttle = 0.8
        player.maxHull = st["maxHull"] ?? 100; player.hull = player.maxHull
        player.missiles = Int(st["maxMissiles"] ?? 4) + rz.mslBonus
        player.flares = Int(st["flares"] ?? 6) + rz.flareBonus
        player.flareCd = 0; player.dead = false; player.invuln = 1.2
        player.fireCd = 0; player.mslCd = 0
        player.sPitch = 0; player.sRoll = 0; player.sPitchV = 0; player.sRollV = 0
        player.gunHeat = 0; player.gunOverheated = false; player.overheated = false; player.gunCoolDelay = 0
        player.lastDamage = -99; player.stallT = 0; player.gTime = 0; player.glocT = 0
        player.span = 0.55 + 4.6 * jetDef.shape.span
        lockEnemy = nil; lockGround = nil; lockProgress = 0
        deathTimer = -1
    }
}

// MARK: - Spawning (JS spawnDrone/spawnAce/spawnGround/spawnRing)
extension Game {
    func lookQuat(from: SIMD3<Double>, to: SIMD3<Double>) -> simd_quatd {
        let f = simd_normalize(to - from)
        let axis = simd_cross(SIMD3<Double>(0, 0, -1), f)
        let s = simd_length(axis), c = simd_dot(SIMD3<Double>(0, 0, -1), f)
        if s < 0.0001 { return simd_quatd(ix: 0, iy: 0, iz: 0, r: 1) }
        return simd_quatd(angle: atan2(s, c), axis: axis / s)
    }
    @discardableResult
    func spawnDrone(_ x: Double, _ y: Double, _ z: Double, hp: Double = 38,
                    speed: Double = 34, agility: Double = 1, scale: Double = 1,
                    color: Int = 0xff5348, name: String = "Drone",
                    attackTower: Bool = false, attackTransport: Bool = false) -> Enemy {
        let d = Core.diff()
        let h = (hp * (d["hp"] ?? 1) * scale * (save.ngPlus ? 1.35 : 1)).rounded()
        let e = Enemy(id: nid(), kind: "drone", pos: SIMD3(x, y, z), hp: h,
                      speed: speed * 1.8 * (0.85 + 0.35 * Core.aiT()),
                      agility: agility, name: name, radius: 5.4, color: color)
        e.fireCd = (1 + Double.random(in: 0..<1.6)) * (d["react"] ?? 1)
        e.mslCd = (4 + Double.random(in: 0..<4)) * (d["msl"] ?? 1)
        e.attackTower = attackTower; e.attackTransport = attackTransport
        e.quat = lookQuat(from: e.pos, to: player.pos)
        enemies.append(e); return e
    }
    @discardableResult
    func spawnAce(_ bounty: BountyDef, _ x: Double, _ y: Double, _ z: Double,
                  scale: Double = 1) -> Enemy {
        let d = Core.diff(); let elite = bounty.elite ?? false
        let h = (bounty.hp * 0.92 * (d["hp"] ?? 1) * scale * (elite ? 1.45 : 1)).rounded()
        let e = Enemy(id: nid(), kind: "ace", pos: SIMD3(x, y, z), hp: h,
                      speed: bounty.speed * 1.45 * (0.88 + 0.3 * Core.aiT())
                          * (elite ? 1.07 : 1),
                      agility: bounty.agility + (elite ? 0.22 : 0),
                      name: bounty.name, radius: 7.6, color: bounty.color)
        e.bounty = bounty; e.elite = elite
        e.fireCd = 1.2 * (d["react"] ?? 1); e.mslCd = 3.5 * (d["msl"] ?? 1)
        e.quat = lookQuat(from: e.pos, to: player.pos)
        enemies.append(e); return e
    }
    @discardableResult
    func spawnBountyHunt(_ b: BountyDef, _ x: Double, _ y: Double, _ z: Double) -> Enemy {
        let ace = spawnAce(b, x, y, z)
        let wing = b.wingmen ?? 0
        for i in 0..<wing {
            let a = Double(i) / Double(max(1, wing)) * Double.pi * 2
            let wx = x + cos(a) * 150, wz = z + sin(a) * 150
            spawnDrone(wx, Core.safeAlt(wx, wz, 240), wz, hp: 62, speed: 44,
                       agility: 1.1, color: b.color, name: "Wingman")
        }
        if ms != nil {
            ms!.huntBountyId = b.id; ms!.huntStart = elapsed
            ms!.huntMissiles = 0; ms!.huntDamage = 0
        }
        return ace
    }
    @discardableResult
    func spawnGround(_ kind: String, _ x: Double, _ z: Double,
                     scale: Double = 1) -> GroundTarget {
        let rotY = Core.rand(x + z) * Double.pi * 2
        let fg = Core.footprintGround(x, z, 11, 11, rotY)
        let y = fg.min - 0.6
        let baseHp: Double = kind == "depot" ? 130 : kind == "sam" ? 95 : 80
        let hp = (baseHp * (Core.diff()["hp"] ?? 1) * scale).rounded()
        let g = GroundTarget(id: nid(), kind: kind,
                             pos: SIMD3(x, y + (kind == "depot" ? 6 : 5), z),
                             baseY: y, rotY: rotY, hp: hp)
        g.fireCd = (1.4 + Double.random(in: 0..<1.4)) * (Core.diff()["react"] ?? 1)
        g.mslCd = (3 + Double.random(in: 0..<3)) * (Core.diff()["msl"] ?? 1)
        groundTargets.append(g); return g
    }
    @discardableResult
    func spawnRing(_ x: Double, _ y: Double, _ z: Double, heading: Double) -> RingEnt {
        let r = RingEnt(pos: SIMD3(x, y, z), heading: heading)
        rings.append(r); return r
    }
    func scatterPoint(_ seed: Double, _ i: Int, _ rMin: Double, _ rMax: Double)
        -> (Double, Double) {
        let a = Core.rand(seed + Double(i) * 3.17) * Double.pi * 2
        let r = rMin + Core.rand(seed + Double(i) * 5.71) * (rMax - rMin)
        return (cos(a) * r, sin(a) * r * 0.82)
    }
    func setObjective(_ main: String, _ sub: String) {
        objective = main; objectiveSub = sub
    }
    func enterFlight() {
        screen = .flying; toast = nil
        AudioEngine.shared.start()
        AudioEngine.shared.updateMusic(flying: true)
    }
    // MARK: mission setup (JS setupMission, all types)
    func setupMission(_ def: MissionDef) {
        freeFlight = false; mission = def
        rebuildWorld(biome: def.biome, seed: def.seed, time: def.time,
                     weather: def.weather)
        var st = MissionState()
        st.type = def.type
        st.weapon = def.type == "missile" ? "missile"
            : def.type == "cannon" ? "cannon" : nil
        st.startElapsed = elapsed
        ms = st
        resetPlayerAt(-900, Core.safeAlt(-900, 900, 230), 900, heading: -0.78)
        let ch = def.chapter
        func drones(_ n0: Int, _ hp: Double, _ speed: Double? = nil,
                    attackTransport: Bool = false, color: Int = 0xff5348,
                    name: String = "Drone") {
            let n = max(1, Int((Double(n0) * (0.45 + 0.85 * Core.aiT())).rounded()))
            for k in 0..<n {
                let pt = scatterPoint(def.seed + Double(k) * 13, k,
                                      520 * (def.spread ?? 1), 1580 * (def.spread ?? 1))
                spawnDrone(pt.0, Core.safeAlt(pt.0, pt.1, 190 + Double((k * 67) % 130)),
                           pt.1, hp: hp, speed: speed ?? (35 + Double(ch) * 2.2),
                           agility: 0.95 + Double(ch) * 0.07, scale: def.scale,
                           color: color, name: name, attackTransport: attackTransport)
            }
        }
        func grounds(_ n0: Int) {
            let n = max(1, Int((Double(n0) * (0.7 + 0.5 * Core.aiT())).rounded()))
            let kinds = ["turret", "sam", "depot", "turret", "sam", "depot", "turret", "sam"]
            for k in 0..<n {
                var pt = scatterPoint(def.seed + 500 + Double(k) * 17, k,
                                      360 * (def.spread ?? 1), 1480 * (def.spread ?? 1))
                if Core.heightAt(pt.0, pt.1) < Core.biome().water + 4 {
                    pt.0 *= 0.45; pt.1 *= 0.45
                }
                spawnGround(kinds[k % kinds.count], pt.0, pt.1, scale: def.scale)
            }
        }
        func gates(_ n: Int, _ above: Double, _ timer: Double) {
            ms!.timeLimit = timer; ms!.timer = timer; ms!.need = n
            var pts: [(Double, Double, Double)] = []
            for k in 0..<n {
                let f = Double(k) / Double(max(1, n - 1))
                let sp = def.spread ?? 1
                let gx = (-1350 + f * 3050) * sp + sin(f * 5.2 + def.seed) * 380
                let gz = (1420 - f * 2880) * sp + cos(f * 4.1 + def.seed) * 350
                pts.append((gx, max(Core.heightAt(gx, gz) + above,
                                    Core.biome().water + above + 26), gz))
            }
            for j in 0..<n {
                let nxt = pts[min(j + 1, n - 1)], prv = pts[max(j - 1, 0)]
                let hd = atan2(-(nxt.0 - prv.0), -(nxt.2 - prv.2))
                spawnRing(pts[j].0, pts[j].1, pts[j].2, heading: hd)
            }
        }
        switch def.type {
        case "drones", "missile", "cannon":
            drones(def.count + 2, def.type == "cannon" ? 40 : 50)
            ms!.need = enemies.count
            setObjective("\(def.brief) (\(ms!.need))",
                def.type == "missile" ? "Cannon disabled — lock on and fire missiles (RB / FIRE)"
                : def.type == "cannon" ? "Missiles disabled — get close and use the cannon"
                : "Hold LT / AIM to focus · RB / FIRE launches a missile · RT is the cannon")
        case "strike":
            grounds(def.count + 1)
            if ch >= 1 { drones(2, 44) }
            ms!.need = groundTargets.count
            setObjective("Destroy \(ms!.need) ground targets",
                         "SAMs launch missiles — break hard when warned")
        case "rings":
            gates(8 + ch, 155, 235 - Double(ch) * 10)
            setObjective("Fly through \(ms!.need) gates",
                         "Follow the gold marker · boost on the straights")
        case "lowalt":
            gates(def.chapter == 5 ? def.count : 7 + ch, 62,
                  (215 - Double(ch) * 9) * (def.spread ?? 1))
            setObjective("Thread \(ms!.need) low gates",
                         "Stay low and smooth — the ridges are not forgiving")
        case "defense":
            ms!.timeLimit = 100; ms!.timer = 100
            let tp = towerXZ()
            resetPlayerAt(tp.x - 680, Core.safeAlt(tp.x - 680, tp.z + 560, 240),
                          tp.z + 560, heading: -0.85)
            spawnDefenseWave()
            setObjective("Defend the \(def.biome == "city" ? "Meridian Tower" : "base spire")",
                         "Survive until the timer ends — tower hull is in the objective bar")
        case "escort":
            spawnTransport()
            drones(3 + ch, 46, 38, attackTransport: true)
            setObjective("Escort the transport to the drop zone",
                         "Drones will go for the transport — stay between them and it")
        case "ace":
            let ace = DataTables.BOUNTIES[(ch * 2 + 1) % 10]
            spawnAce(ace, 420, Core.safeAlt(420, -420, 240), -420, scale: def.scale)
            drones(2 + ch / 2, 62, 42, color: ace.color, name: "Wingman")
            setObjective("Shoot down \(ace.name) and the wingmen",
                         "Bounty pays out if you have not claimed it")
        case "finale":
            drones(4 + ch, 56); grounds(3 + ch)
            let ace = def.aceId.flatMap { id in DataTables.BOUNTIES.first { $0.id == id } }
                ?? DataTables.BOUNTIES[[0, 6, 7, 8, 4][min(ch, 4)]]
            setObjective("Phase 1: clear the drones and ground targets",
                         "\(ace.name) is coming")
        case "intercept":
            let aceB = def.aceId.flatMap { id in DataTables.BOUNTIES.first { $0.id == id } }
                ?? DataTables.BOUNTIES[3]
            spawnBountyHunt(aceB, 1250, Core.safeAlt(1250, -1450, 270), -1450)
            if (aceB.wingmen ?? 0) == 0 {
                drones(2, 58, 42, color: aceB.color, name: "Wingman")
            }
            ms!.need = enemies.count
            setObjective("\(def.brief) — \(aceB.name)",
                         "He will chase, flee and regroup. Cut the corner, watch the marker")
        case "breach", "flood":
            let spot = findShoreline()
            ms!.markerPos = spot
            if def.type == "breach" {
                spawnGround("depot", spot.x, spot.z, scale: def.scale)
                spawnGround("depot", spot.x + 90, spot.z + 70, scale: def.scale)
                spawnGround("turret", spot.x - 80, spot.z + 90, scale: def.scale)
                drones(2, 52, 40)
                ms!.need = groundTargets.count
                setObjective(def.brief,
                    "Kill the levee targets at the marker — craters below water level flood if connected to the sea")
            } else {
                drones(2, 52, 40); ms!.need = 1
                setObjective(def.brief,
                    "Crater the shoreline at the marker with missiles until water flows in")
            }
        case "runway":
            ms!.need = 4
            drones(3, 54, 42)
            let rp = villagePositions.first ?? (x: 1800, z: -1600)
            ms!.markerPos = SIMD3(rp.x, Core.heightAt(rp.x, rp.z), rp.z)
            spawnGround("turret", rp.x + 160, rp.z + 120, scale: def.scale)
            spawnGround("sam", rp.x - 170, rp.z - 110, scale: def.scale)
            setObjective(def.brief,
                "Marker is the enemy strip — 4 missile/drone/plane craters within it")
        case "bridge":
            let bz = -200.0
            let bx = sin(bz * 0.00062 + def.seed) * 1500 - 500
            let deckY = max(Core.heightAt(bx - 190, bz), Core.heightAt(bx + 190, bz),
                            Core.biome().water + 30) + 16
            ms!.markerPos = SIMD3(bx, deckY, bz)
            for bi in 0..<3 {
                let segX = bx + Double(bi - 1) * 125
                let dep = spawnGround("depot", segX, bz, scale: def.scale)
                dep.baseY = deckY + 3.5; dep.pos.y = deckY + 9
                ms!.bridgeSegs.append((segX, bz, deckY, dep.id, 0))
            }
            spawnGround("turret", bx + 230, bz + 90, scale: def.scale)
            drones(2, 54, 42)
            ms!.need = groundTargets.count
            setObjective(def.brief, "Drop the three deck depots — the bridge follows")
        default:
            drones(def.count + 2, 50)
            ms!.need = enemies.count
            setObjective(def.brief, def.desc)
        }
        enterFlight()
    }
    func findShoreline() -> SIMD3<Double> {
        let water = Core.biome().water
        var best: (Double, Double)? = nil; var bd = 1e12
        var z = -3200.0
        while z <= 3200 {
            var x = -5600.0
            while x <= 2400 {
                let h = Core.baseHeightAt(x, z)
                if h > water + 1.5 && h < water + 8.5 &&
                    (Core.baseHeightAt(x - 240, z) < water - 2
                     || Core.baseHeightAt(x + 240, z) < water - 2
                     || Core.baseHeightAt(x, z - 240) < water - 2
                     || Core.baseHeightAt(x, z + 240) < water - 2) {
                    let d = hypot(x + 900, z - 900)
                    if d < bd { bd = d; best = (x, z) }
                }
                x += 80
            }
            z += 160
        }
        let p = best ?? (-1600, 0)
        return SIMD3(p.0, Core.heightAt(p.0, p.1), p.1)
    }
    func spawnDefenseWave() {
        guard ms != nil else { return }
        ms!.wave += 1
        let n = max(1, Int((Double(2 + ms!.wave + (mission?.chapter ?? 0))
            * (0.5 + 0.8 * Core.aiT())).rounded()))
        let tp = towerXZ()
        for i in 0..<n {
            let a = Double(i) / Double(n) * Double.pi * 2 + Double(ms!.wave) * 1.3
            let x = tp.x + cos(a) * 1180, z = tp.z + sin(a) * 1180
            spawnDrone(x, Core.safeAlt(x, z, 230 + Double((i * 67) % 130)), z,
                       hp: 44, speed: 40, scale: mission?.scale ?? 1,
                       attackTower: true)
        }
        showToast("Wave \(ms!.wave) inbound")
    }
    func spawnTransport() {
        let e = Enemy(id: nid(), kind: "transport",
                      pos: SIMD3(-820, Core.safeAlt(-820, 620, 210), 620),
                      hp: 520, speed: 64, agility: 0.5, name: "Transport",
                      radius: 13, color: 0x35e065)
        transport = e
    }
    var transportDest: SIMD3<Double> {
        SIMD3(2150, Core.safeAlt(2150, -1750, 220), -1750)
    }
}

// MARK: - Modes / economy / save actions (UI contract)
extension Game {
    func startMission(_ id: String) {
        guard let def = DataTables.MISSIONS.first(where: { $0.id == id }) else { return }
        AudioEngine.shared.start()
        setupMission(def)
    }
    func startFreeFlight() {
        AudioEngine.shared.start()
        let preserve = freeFlight && (screen == .summary || screen == .pause
                                      || screen == .flying)
        let savedCraters = preserve ? Core.craters : nil
        let savedDestroyed = preserve ? destroyedProps : nil
        freeFlight = true; mission = nil
        rebuildWorld(biome: "forest", seed: 777, time: "golden", weather: "clear",
                     preserveCraters: preserve)
        if let savedCraters { Core.craters = savedCraters }
        if let savedDestroyed { destroyedProps = savedDestroyed }
        var st = MissionState(); st.type = "free"; st.spawnT = 3
        st.startElapsed = elapsed; st.eventT = save.settings.peacefulFree ? 14 : 26
        ms = st
        resetPlayerAt(-900, Core.safeAlt(-900, 900, 230), 900, heading: -0.78)
        let peaceful = save.settings.peacefulFree
        if !peaceful {
            let initial = min(Core.freeCap(), Int((Double(Core.freeCap()) / 2).rounded()))
            for i in 0..<initial {
                let ang = -0.78 + (Double(i) - Double(initial - 1) / 2) * 0.85
                let dx = player.pos.x + sin(ang) * 1550
                let dz = player.pos.z - cos(ang) * 1550
                spawnDrone(dx, Core.safeAlt(dx, dz, 210), dz)
            }
            spawnGround("turret", -200, 300); spawnGround("sam", 220, -380)
            for (vi, vp) in villagePositions.enumerated() {
                spawnGround(vi % 3 == 0 ? "sam" : vi % 3 == 1 ? "turret" : "depot",
                            vp.x + 120, vp.z - 90)
            }
        }
        spawnGround("depot", -480, -260)
        if peaceful {
            setObjective("Peaceful Free Flight",
                         "No hostiles — ring challenges and low gates pay cash")
            enterFlight(); return
        }
        if let tb = save.trackedBounty,
           let b = DataTables.BOUNTIES.first(where: { $0.id == tb }),
           save.bountiesClaimed[b.id] != true {
            spawnBountyHunt(b, 300, Core.safeAlt(300, -420, 260), -420)
            setObjective("Bounty tracked: \(b.name) — \(fmt(b.payout))",
                         "Follow the marker · \(b.jet)"
                         + (b.condition.map { " · Bonus: \($0.label)" } ?? "")
                         + ((b.wingmen ?? 0) > 0 ? " · \(b.wingmen!) wingmen" : ""))
            enterFlight(); return
        }
        setObjective("Free Flight",
                     "AI \(Int(save.settings.aiScale))% · up to \(Core.freeCap()) hostiles · drones and targets pay cash")
        enterFlight()
    }
    func dailyDef() -> MissionDef {
        let now = Date()
        let cal = Calendar.current
        let key = String(format: "%04d-%02d-%02d", cal.component(.year, from: now),
                         cal.component(.month, from: now), cal.component(.day, from: now))
        var seed = 0
        for c in key.unicodeScalars { seed = seed &* 31 &+ Int(c.value) }
        // JS bitwise ops coerce to int32: match `seed>>3` / `seed>>5` exactly.
        let seed32 = Int(Int32(truncatingIfNeeded: seed))
        let types = ["drones", "strike", "rings", "escort", "defense", "ace", "lowalt", "finale"]
        let type = types[abs(seed) % types.count]
        let ci = abs(seed32 >> 3) % 5
        let ch = DataTables.CHAPTERS[ci]
        let brief = DataTables.MISSION_TYPES.first { $0.type == type }?.brief ?? type
        return MissionDef(id: "daily", num: 0, chapter: ci, index: 5, type: type,
                          name: "Daily Contract", short: "Daily Contract",
                          desc: "Today's seeded contract over \(ch.name).",
                          brief: brief, biome: ch.biome,
                          seed: Double(abs(seed) % 90000 + 5000),
                          time: DataTables.TIMES[abs(seed32 >> 5) % DataTables.TIMES.count],
                          weather: "clear",
                          reward: DataTables.ECONOMY["dailyReward"] ?? 1400,
                          count: 6, scale: 1.15, spread: nil, aceId: nil,
                          daily: true, dailyKey: key)
    }
    func startDaily() { AudioEngine.shared.start(); setupMission(dailyDef()) }
    func startEndless() {
        AudioEngine.shared.start()
        freeFlight = false; mission = nil
        let seed = Double(10000 + Int.random(in: 0..<80000))
        let biomes = ["coast", "forest", "desert", "frozen", "city"]
        rebuildWorld(biome: biomes.randomElement()!, seed: seed,
                     time: "golden", weather: "clear")
        var st = MissionState(); st.type = "endless"; st.startElapsed = elapsed
        ms = st
        resetPlayerAt(-900, Core.safeAlt(-900, 900, 230), 900, heading: -0.78)
        spawnEndlessWave()
        enterFlight()
    }
    func spawnEndlessWave() {
        guard ms != nil else { return }
        ms!.wave += 1
        let wave = ms!.wave
        let n = max(1, Int((Double(min(3 + wave, 11)) * (0.6 + 0.7 * Core.aiT())).rounded()))
        for i in 0..<n {
            let p = interceptSpawnPos(1250 + Double((i * 173) % 550), 85)
            spawnDrone(p.x, Core.safeAlt(p.x, p.z, 220 + Double((i * 61) % 140)), p.z,
                       hp: 44 + Double(wave) * 5,
                       speed: 36 + min(16, Double(wave) * 1.4),
                       agility: 0.95 + Double(wave) * 0.03,
                       scale: 1 + Double(wave) * 0.05)
        }
        if wave % 3 == 0 {
            let ace = DataTables.BOUNTIES[(wave / 3) % 10]
            let p = interceptSpawnPos(1800, 60)
            spawnAce(ace, p.x, p.y + 30, p.z, scale: 1 + Double(wave) * 0.04)
            showToast("Wave \(wave) — \(ace.name) joins the hunt")
        } else { showToast("Wave \(wave) inbound") }
        setObjective("Endless Bounty — wave \(wave)",
                     "Score \(ms!.score) · best wave \(save.bestWave) · survive")
    }
    func interceptSpawnPos(_ dist: Double, _ spreadDeg: Double)
        -> (x: Double, y: Double, z: Double) {
        var f = player.fwd(); f.y = 0
        if simd_length_squared(f) < 0.01 { f = SIMD3(0, 0, -1) }
        f = simd_normalize(f)
        let ang = Double.random(in: -1...1) * spreadDeg * Double.pi / 180
        let dx = f.x * cos(ang) - f.z * sin(ang)
        let dz = f.x * sin(ang) + f.z * cos(ang)
        var x = player.pos.x + dx * dist, z = player.pos.z + dz * dist
        let rr = hypot(x, z)
        if rr > Core.BOUND_R - 500 {
            x *= (Core.BOUND_R - 500) / rr; z *= (Core.BOUND_R - 500) / rr
        }
        return (x, Core.safeAlt(x, z, 230 + Double.random(in: 0..<90)), z)
    }
    func endMission(win: Bool, reason: String) {
        guard var st = ms, !st.finished else { return }
        st.finished = true; ms = st
        toast = nil
        AudioEngine.shared.engine(speedRatio: 0, boosting: false, active: false)
        var rows: [(String, String)] = []
        canNextMission = false
        if st.type == "endless" {
            let isBest = st.wave > save.bestWave || st.score > save.bestScore
            save.bestWave = max(save.bestWave, st.wave)
            save.bestScore = max(save.bestScore, st.score)
            summaryTitle = "Endless Bounty over"
            summaryBody = "You fell on wave \(st.wave)"
                + (isBest ? " — new personal best!" : "")
                + " The bounty board keeps your score."
            rows.append(("Score", "\(st.score)"))
            rows.append(("Wave reached", "\(st.wave)  ·  best \(save.bestWave)"))
            earnXP(Double(st.wave) * 30)
        } else if freeFlight {
            summaryTitle = win ? "Free flight over" : "Shot down"
            summaryBody = reason
        } else if let m = mission {
            let replay = save.missionsDone[m.id] == true
            var reward: Double = 0
            if win {
                reward = ((replay ? m.reward / 2 : m.reward)
                    * (Core.diff()["reward"] ?? 1)).rounded()
                save.cash += reward
                save.missionsDone[m.id] = true
                let hullFrac = player.maxHull > 0 ? player.hull / player.maxHull : 0
                let stars = 1 + (hullFrac > 0.45 ? 1 : 0) + (hullFrac > 0.78 ? 1 : 0)
                save.stars[m.id] = max(save.stars[m.id] ?? 0, stars)
                let flyTime = Int((elapsed - st.startElapsed).rounded())
                if m.type == "rings" || m.type == "lowalt" {
                    if save.bestTimes[m.id] == nil || Double(flyTime) < save.bestTimes[m.id]! {
                        save.bestTimes[m.id] = Double(flyTime)
                    }
                }
                rows.append(("Rating", String(repeating: "★", count: stars)
                    + String(repeating: "☆", count: 3 - stars)
                    + "  ·  hull \(Int((hullFrac * 100).rounded()))%"))
                rows.append(("Flight time",
                    "\(flyTime / 60):\(String(format: "%02d", flyTime % 60))"))
                AudioEngine.shared.sfx("win")
                earnXP(70 + Double(m.chapter) * 45)
                if m.daily == true, let key = m.dailyKey {
                    if save.dailyDone != key {
                        save.dailyDone = key
                        let db = ((DataTables.ECONOMY["dailyBonus"] ?? 1100)
                            * (Core.diff()["reward"] ?? 1)).rounded()
                        save.cash += db
                        rows.append(("Daily bonus", fmt(db)))
                    } else { rows.append(("Daily bonus", "Already claimed today")) }
                }
                if let idx = DataTables.MISSIONS.firstIndex(where: { $0.id == m.id }),
                   idx < DataTables.MISSIONS.count - 1 {
                    canNextMission = true
                }
            }
            summaryTitle = win ? "Mission complete" : "Mission failed"
            summaryBody = reason.isEmpty ? m.desc : reason
            rows.append(("Mission reward" + (replay && win ? " (replay)" : ""),
                         win ? fmt(reward) : "$0"))
        }
        rows.append(("Kills this flight", "\(st.kills + st.groundKills)"))
        rows.append(("Cash earned in the air", fmt(st.earned)))
        rows.append(("Cash balance", fmt(save.cash)))
        summaryRows = rows
        screen = .summary
        autosaveNow()
        objectWillChange.send()
    }
    func quitToMenu() {
        Core.craters = []; destroyedProps = []
        toast = nil
        autosaveNow()
        mission = nil; freeFlight = false; ms = nil
        enemies = []; groundTargets = []; bullets = []; missiles = []
        rings = []; transport = nil
        rebuildWorld(biome: "forest", seed: 42, time: "golden", weather: "clear")
        resetPlayerAt(-300, max(360, Core.heightAt(-300, 320) + 250), 320, heading: 0.8)
        AudioEngine.shared.engine(speedRatio: 0, boosting: false, active: false)
        AudioEngine.shared.updateMusic(flying: false)
        screen = .menu
        objectWillChange.send()
    }
    func pause() { if screen == .flying { screen = .pause } }
    func resume() { if screen == .pause { screen = .flying } }
    func restart() {
        if freeFlight { startFreeFlight() }
        else if ms?.type == "endless" { startEndless() }
        else if let m = mission {
            if m.daily == true { startDaily() } else { startMission(m.id) }
        }
    }
    func nextMission() {
        guard let m = mission,
              let idx = DataTables.MISSIONS.firstIndex(where: { $0.id == m.id }),
              idx + 1 < DataTables.MISSIONS.count else { return }
        startMission(DataTables.MISSIONS[idx + 1].id)
    }
    func buyOrSelectJet(_ id: String) {
        guard let j = DataTables.JETS.first(where: { $0.id == id }) else { return }
        if save.owned[id] == true {
            save.jet = id; showToast("\(j.name) selected")
        } else if save.cash >= j.price {
            save.cash -= j.price; save.owned[id] = true; save.jet = id
            showToast("\(j.name) purchased")
            AudioEngine.shared.sfx("win")
        } else { showToast("Need \(fmt(j.price - save.cash)) more"); return }
        autosaveNow(); objectWillChange.send()
    }
    func upgradeCost(_ u: UpgradeDef) -> Double {
        let lv = save.upgrades[u.id] ?? 0
        return (u.base * pow(DataTables.ECONOMY["upgradeGrowth"] ?? 2.05, Double(lv))).rounded()
    }
    func buyUpgrade(_ id: String) {
        guard let u = DataTables.UPGRADES.first(where: { $0.id == id }) else { return }
        let lv = save.upgrades[id] ?? 0
        if lv >= 5 { showToast("Max level"); return }
        let cost = upgradeCost(u)
        if save.cash < cost { showToast("Need \(fmt(cost - save.cash)) more"); return }
        save.cash -= cost; save.upgrades[id] = lv + 1
        showToast("\(u.name) level \(lv + 1)")
        AudioEngine.shared.sfx("cash")
        autosaveNow(); objectWillChange.send()
    }
    func equipSkin(_ id: String) {
        guard let s = DataTables.SKINS.first(where: { $0.id == id }) else { return }
        let stars = save.stars.values.reduce(0, +)
        if let bu = s.bountyUnlock, save.bountiesClaimed[bu] != true {
            showToast("Claim that bounty to unlock"); return
        }
        if stars < s.stars { showToast("Need \(s.stars) stars"); return }
        save.skin = id; showToast("\(s.name) equipped")
        autosaveNow(); objectWillChange.send()
    }
    func trackBounty(_ id: String?) {
        save.trackedBounty = id
        autosaveNow(); objectWillChange.send()
    }
    func setDifficulty(_ name: String) {
        let presets = ["easy": 25.0, "normal": 50, "hard": 75, "ace": 100]
        guard let v = presets[name] else { return }
        save.settings.difficulty = name; save.settings.aiScale = v
        applySettings()
    }
    func setAiScale(_ v: Double) {
        save.settings.aiScale = max(0, min(100, v.rounded()))
        save.settings.difficulty = ["easy": 25.0, "normal": 50, "hard": 75, "ace": 100]
            .first { $0.value == save.settings.aiScale }?.key ?? "custom"
        applySettings()
    }
    func exportCode() -> String { SaveManager.exportCode(save) }
    func importCode(_ code: String) -> Bool {
        guard let s = SaveManager.importCode(code) else { return false }
        save = s; syncSettings(); autosaveNow()
        objectWillChange.send(); return true
    }
    func resetSave() {
        save = SaveState.fresh(); syncSettings(); autosaveNow()
        objectWillChange.send()
    }
    func toggleNGPlus() {
        save.ngPlus.toggle(); autosaveNow(); objectWillChange.send()
    }
    func padMenu(dx: Int, dy: Int, confirm: Bool, back: Bool) {
        if screen == .flying { return }
        if dy != 0 { focusIndex = max(0, focusIndex + dy) }
        if dx != 0 { focusIndex = max(0, focusIndex + dx) }
        if back {
            switch screen {
            case .pause: resume()
            case .summary: quitToMenu()
            case .menu: break
            default: screen = .menu
            }
        }
        if confirm {
            switch screen {
            case .menu:
                // Web v2.9.4 order: Missions, Daily, Endless, Free Flight,
                // Hangar, Upgrades, Bounty Board, Pilot Record, Settings, Help.
                switch focusIndex {
                case 0: screen = .missions
                case 1: startDaily()
                case 2: startEndless()
                case 3: startFreeFlight()
                case 4: screen = .hangar
                case 5: screen = .upgrades
                case 6: screen = .bounties
                case 7: screen = .stats
                case 8: screen = .settings
                default: screen = .help
                }
                focusIndex = 0
            case .pause:
                // UI order: Resume / Objectives / Settings / Restart / Quit
                switch focusIndex {
                case 0: resume()
                case 1: screen = .objectives
                case 2: screen = .settings
                case 3: restart()
                default: quitToMenu()
                }
            case .summary:
                if canNextMission && focusIndex == 0 { nextMission() }
                else if focusIndex <= 1 { restart() }
                else { quitToMenu() }
            default: break
            }
        }
    }
}

// MARK: - FX / combat (JS spawnParticles/explode/damage/playerFire/updateLock)
extension Game {
    func spawnParticles(_ pos: SIMD3<Double>, _ color: Int, _ count: Int,
                        _ speed: Double, _ life: Double, _ size: Double,
                        _ grav: Double, _ mode: String = "spark") {
        let n = max(1, Int(Double(count) * governor.particleScale))
        for _ in 0..<n {
            if particles.count > 2600 { return }
            let a = Double.random(in: 0..<(Double.pi * 2))
            let e = Double.random(in: -1...1)
            let sp = speed * Double.random(in: 0.3...1)
            let vel = SIMD3(cos(a) * sp * sqrt(max(0, 1 - e * e)), e * sp,
                            sin(a) * sp * sqrt(max(0, 1 - e * e)))
            particles.append(Particle(pos: pos, vel: vel,
                life: life * Double.random(in: 0.5...1), maxLife: life,
                size: size, color: Core.hex(color), grav: grav, mode: mode))
        }
    }
    func explode(_ pos: SIMD3<Double>, _ big: Bool) {
        spawnParticles(pos, 0xff8c42, big ? 90 : 45, big ? 34 : 24,
                       1.1, big ? 7 : 5, -6, "fire")
        spawnParticles(pos, 0xffd98a, big ? 40 : 20, 42, 0.5, 3.4, -4)
        spawnParticles(pos, 0x555c64, big ? 36 : 18, 9, 2.4, 6, 4, "smoke")
        AudioEngine.shared.sfx("explosion", vol: big ? 1 : 0.7)
        Haptics.fire("explosion")
        shake = min(1.4, shake + (big ? 0.5 : 0.25))
        blastTreesAt(pos.x, pos.z, big ? 190 : 120, big ? 1.4 : 0.9)
    }
    func splashAt(_ pos: SIMD3<Double>, _ big: Bool) {
        spawnParticles(pos, 0xdff2ff, big ? 46 : 22, big ? 26 : 15,
                       0.9, 4.2, -30, "smoke")
        disturbWater(pos.x, pos.z, big ? 1.1 : 0.6, big ? 190 : 110)
    }
    @discardableResult
    func groundImpact(_ x: Double, _ z: Double, _ tier: String,
                      scale: Double = 1) -> Crater {
        let c = Core.addCrater(x, z, tier, scale: scale)
        let gy = Core.heightAt(x, z)
        spawnParticles(SIMD3(x, gy + 4, z), 0x8a6f4d, 30, 24, 1.2, 4.4, -26)
        spawnParticles(SIMD3(x, gy + 4, z), 0x555c64, 14, 8, 2, 5.5, 3, "smoke")
        spawnRubble(c)
        // crater fire probability by tier (JS: depot .92, plane .78)
        let fireP: [String: Double] = ["depot": 0.92, "plane": 0.78, "drone": 0.55,
                                       "ground": 0.6, "missile": 0.3, "bullet": 0]
        if Double.random(in: 0...1) < (fireP[tier] ?? 0),
           let idx = Core.craters.lastIndex(where: { $0.x == x && $0.z == z }) {
            Core.craters[idx].fireT = Double.random(in: 6...16)
        }
        blastTreesAt(x, z, c.r * 1.5, 1)
        checkCraterFlood(c)
        return c
    }
    func spawnRubble(_ c: Crater) {
        let count = Core.RUBBLE_COUNTS[c.tier] ?? 20
        for _ in 0..<count {
            if rubble.count > 2600 { rubble.removeFirst(rubble.count - 2600) }
            let a = Double.random(in: 0..<(Double.pi * 2))
            let rr = c.r * Double.random(in: 0.3...1.15)
            let x = c.x + cos(a) * rr, z = c.z + sin(a) * rr
            rubble.append(Rubble(
                pos: SIMD3(x, Core.heightAt(x, z) + 2, z),
                vel: SIMD3(cos(a) * Double.random(in: 6...30),
                           Double.random(in: 18...52),
                           sin(a) * Double.random(in: 6...30)),
                rot: Double.random(in: 0..<6.28),
                rotV: Double.random(in: -6...6),
                scale: Double.random(in: 1.6...5.2)))
        }
    }
    func blastTreesAt(_ bx: Double, _ bz: Double, _ radius: Double, _ power: Double) {
        var blasted = 0
        let cx = Int((bx / 800).rounded()), cz = Int((bz / 800).rounded())
        for gx in (cx - 1)...(cx + 1) {
            for gz in (cz - 1)...(cz + 1) {
                _ = ensureScatterChunk(gx, gz)
                for p in propsByChunk[Game.chunkKey(gx, gz)] ?? [] {
                    if blasted >= 14 || dynTrees.count >= 30 { return }
                    guard ["pine", "fir", "round", "cactus", "dead"].contains(p.kind),
                          !destroyedProps.contains(p.id) else { continue }
                    let d = hypot(p.x - bx, p.z - bz)
                    if d > radius { continue }
                    destroyedProps.insert(p.id)
                    let dirx = d > 1 ? (p.x - bx) / d : 1
                    let dirz = d > 1 ? (p.z - bz) / d : 0
                    let f = power * (1 - d / max(radius, 1) * 0.6)
                    dynTrees.append(DynTree(
                        pos: SIMD3(p.x, p.y + p.scale * 0.4, p.z),
                        vel: SIMD3(dirx * 34 * f, 26 * f, dirz * 34 * f),
                        angVel: SIMD3(Double.random(in: -2.4...2.4),
                                      Double.random(in: -1...1),
                                      Double.random(in: -2.4...2.4)),
                        scale: p.scale, kind: p.kind, color: p.color))
                    blasted += 1
                }
            }
        }
    }
    // Water: connected-crater flood capped at source level + wave patches.
    func checkCraterFlood(_ c: Crater) {
        let water = Core.biome().water
        let centerH = Core.heightAt(c.x, c.z)
        guard centerH < water else { return }
        // BFS over 60u cells below water+2 toward open water
        var visited: Set<String> = []
        var queue: [(Int, Int)] = [(0, 0)]
        visited.insert("0_0")
        var connected = false
        var steps = 0
        while !queue.isEmpty && steps < 900 {
            let (gx, gz) = queue.removeFirst(); steps += 1
            let x = c.x + Double(gx) * 60, z = c.z + Double(gz) * 60
            if Core.baseHeightAt(x, z) < water - 2 { connected = true; break }
            for (dx, dz) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                let nx = gx + dx, nz = gz + dz
                if abs(nx) > 16 || abs(nz) > 16 { continue }
                let key = "\(nx)_\(nz)"
                if visited.contains(key) { continue }
                visited.insert(key)
                if Core.heightAt(c.x + Double(nx) * 60, c.z + Double(nz) * 60) < water + 2 {
                    queue.append((nx, nz))
                }
            }
        }
        if connected,
           let idx = Core.craters.lastIndex(where: { $0.x == c.x && $0.z == c.z }) {
            if Core.craters[idx].waterLevel == nil {
                showToast("Water is flowing into the crater")
            }
            Core.craters[idx].waterLevel = water // hard cap: source level
            disturbWater(c.x, c.z, 0.8, c.r)
        }
    }
    var waterFillsExist: Bool { Core.craters.contains { $0.waterLevel != nil } }
    func disturbWater(_ x: Double, _ z: Double, _ amp: Double, _ radius: Double) {
        var patch = waterPatches.first {
            hypot($0.cx - x, $0.cz - z) < Double($0.cells) * $0.cell * 0.42
        }
        if patch == nil {
            if waterPatches.count >= 4 { waterPatches.removeFirst() }
            let p = WaterPatch(cx: x, cz: z)
            refreshPatchAlpha(p)
            waterPatches.append(p); patch = p
        }
        guard let p = patch else { return }
        refreshPatchAlpha(p)
        let size = Double(p.cells - 1) * p.cell
        for gz in 0..<p.cells {
            for gx in 0..<p.cells {
                let wx = p.cx - size / 2 + Double(gx) * p.cell
                let wz = p.cz - size / 2 + Double(gz) * p.cell
                let d = hypot(wx - x, wz - z)
                if d > radius { continue }
                let fall = 1 - d / radius
                let i = gz * p.cells + gx
                p.v[i] = max(-1.4, min(1.4, p.v[i] + amp * fall))
                p.h[i] = max(-0.9, min(0.9, p.h[i] + amp * 0.4 * fall))
            }
        }
        p.calmT = 0; p.energy = 1
    }
    func refreshPatchAlpha(_ p: WaterPatch) {
        let water = Core.biome().water
        let size = Double(p.cells - 1) * p.cell
        for gz in 0..<p.cells {
            for gx in 0..<p.cells {
                let x = p.cx - size / 2 + Double(gx) * p.cell
                let z = p.cz - size / 2 + Double(gz) * p.cell
                let th = Core.heightAt(x, z)
                var alpha = Core.smoothstep(-1.5, 2.5, water - th)
                for c in Core.craters where hypot(x - c.x, z - c.z) < c.r * 1.05 && th < water {
                    if let lvl = c.waterLevel {
                        alpha = Core.smoothstep(-1.5, 2.5, lvl - th)
                    } else { alpha = 0 } // sealed crater stays dry
                }
                let edge = min(gx, gz, p.cells - 1 - gx, p.cells - 1 - gz)
                alpha *= Core.smoothstep(0, 4.5, Double(edge))
                p.alpha[gz * p.cells + gx] = alpha
            }
        }
    }
    func updateWaterSim(_ dt: Double) {
        if waterPatches.isEmpty { return }
        waterSimAcc += dt
        let step = 1.0 / 30
        var steps = 0
        while waterSimAcc >= step && steps < 3 {
            waterSimAcc -= step; steps += 1
            for p in waterPatches {
                let cells = p.cells
                var energy = 0.0
                for gz in 0..<cells {
                    for gx in 0..<cells {
                        let i = gz * cells + gx
                        let avg = ((gx > 0 ? p.h[i - 1] : p.h[i])
                            + (gx < cells - 1 ? p.h[i + 1] : p.h[i])
                            + (gz > 0 ? p.h[i - cells] : p.h[i])
                            + (gz < cells - 1 ? p.h[i + cells] : p.h[i])) * 0.25
                        p.v[i] += (avg - p.h[i]) * 0.3
                        p.v[i] *= 0.986
                    }
                }
                var mean = 0.0, wet = 0
                for j in 0..<(cells * cells) {
                    p.h[j] = max(-0.9, min(0.9, p.h[j] + p.v[j]))
                    if p.alpha[j] > 0.05 { mean += p.h[j]; wet += 1 }
                    energy = max(energy, abs(p.v[j]))
                }
                if wet > 0 { // volume conservation: never accumulate above source
                    let relax = (mean / Double(wet)) * 0.35
                    for j in 0..<(cells * cells) {
                        p.h[j] = max(-0.9, min(0.9, p.h[j] - relax))
                    }
                }
                p.energy = energy
                p.calmT = energy < 0.0016 ? p.calmT + step : 0
            }
        }
        waterPatches.removeAll { $0.calmT > 2.5 }
    }
    // MARK: damage / kills
    func damagePlayer(_ dmg: Double, _ source: SIMD3<Double>) {
        if player.dead || player.invuln > 0 || screen != .flying { return }
        player.hull -= dmg; player.lastDamage = elapsed
        Haptics.fire("damage")
        if ms != nil && ms!.huntBountyId != nil { ms!.huntDamage += dmg }
        if !save.settings.hullRegen && !player.repairHintShown
            && player.hull < player.maxHull * 0.55 {
            player.repairHintShown = true
            showToast("Damage persists — green pickups or base tower repair you")
        }
        shake = min(1.2, shake + dmg * 0.03)
        AudioEngine.shared.sfx("hurt")
        if player.hull <= 0 {
            player.hull = 0; player.dead = true
            explode(player.pos, true); shake = 1.6
            groundImpact(player.pos.x, player.pos.z, "plane")
            deathTimer = 1.4
        }
    }
    func bountyConditionMet(_ b: BountyDef) -> Bool {
        guard let cond = b.condition, let st = ms,
              st.huntBountyId == b.id else { return false }
        switch cond.type {
        case "cannonOnly": return st.huntMissiles == 0
        case "noDamage": return st.huntDamage == 0
        case "time": return elapsed - st.huntStart <= (cond.seconds ?? 100)
        case "lowAlt":
            return player.pos.y - Core.heightAt(player.pos.x, player.pos.z) < 110
        default: return false
        }
    }
    func killEnemy(_ e: Enemy) {
        e.dead = true
        explode(e.pos, e.kind == "ace")
        if e.kind == "ace" { pickups.append(Pickup(pos: e.pos, amount: 40)) }
        else if Double.random(in: 0...1) < 0.22 {
            pickups.append(Pickup(pos: e.pos, amount: 20))
        }
        groundImpact(e.pos.x, e.pos.z, e.kind == "ace" ? "plane" : "drone")
        if ms != nil { ms!.kills += 1 }
        save.kills += 1
        earnXP(e.kind == "ace" ? 120 : 25)
        if ms?.type == "endless" { ms!.score += e.kind == "ace" ? 500 : 100 }
        if lockEnemy === e { lockEnemy = nil; lockProgress = 0 }
        if let b = e.bounty, save.bountiesClaimed[b.id] != true {
            save.bountiesClaimed[b.id] = true
            if save.trackedBounty == b.id { save.trackedBounty = nil }
            earnCash(b.payout, "Bounty claimed: \(b.name)")
            if bountyConditionMet(b), save.bountyConditions[b.id] != true {
                save.bountyConditions[b.id] = true
                earnCash((b.payout * 0.5).rounded(),
                         "Bonus condition: \(b.condition?.label ?? "")")
            }
            if let title = b.title, !save.eliteTitles.contains(title) {
                save.eliteTitles.append(title)
                showToast("Title earned: \(title)")
            }
            if b.skinId != nil { showToast("Paint unlocked — equip it in Pilot Record") }
        } else if e.kind == "ace" {
            earnCash(DataTables.killCash["aceRepeat"] ?? 400, "Ace down")
        } else {
            earnCash(DataTables.killCash["drone"] ?? 65, "Drone down")
        }
        checkMissionProgress()
    }
    func killGround(_ g: GroundTarget) {
        g.dead = true
        explode(g.pos, g.kind == "depot")
        groundImpact(g.pos.x, g.pos.z, g.kind == "depot" ? "depot" : "ground")
        if g.kind == "depot" { pickups.append(Pickup(pos: g.pos, amount: 35)) }
        else if Double.random(in: 0...1) < 0.4 {
            pickups.append(Pickup(pos: g.pos, amount: 25))
        }
        if ms != nil { ms!.groundKills += 1 }
        save.kills += 1; earnXP(30)
        if ms?.type == "endless" { ms!.score += 150 }
        if lockGround === g { lockGround = nil; lockProgress = 0 }
        earnCash(DataTables.killCash[g.kind] ?? 110, "\(g.name) destroyed")
        checkMissionProgress()
    }
    func damageEnemy(_ e: Enemy, _ dmg: Double, _ hit: SIMD3<Double>,
                     fromPlayer: Bool) {
        if e.dead { return }
        e.hp -= dmg
        spawnParticles(hit, 0xffd98a, 26, 20, 0.5, 3.2, -4)
        if fromPlayer { AudioEngine.shared.sfx("hit") }
        if e.hp <= 0 { killEnemy(e) }
    }
    func damageGround(_ g: GroundTarget, _ dmg: Double, _ hit: SIMD3<Double>,
                      fromPlayer: Bool) {
        if g.dead { return }
        g.hp -= dmg
        spawnParticles(hit, 0xffd98a, 26, 20, 0.5, 3.2, -4)
        if fromPlayer { AudioEngine.shared.sfx("hit") }
        if g.hp <= 0 { killGround(g) }
    }
    func checkMissionProgress() {
        guard !freeFlight, let m = mission, var st = ms, !st.finished else { return }
        let airLeft = enemies.filter { !$0.dead }.count
        let gndLeft = groundTargets.filter { !$0.dead }.count
        switch m.type {
        case "drones", "missile", "cannon":
            if airLeft == 0 {
                endMission(win: true,
                    reason: "Sky clear. Every drone is scrap on the \(m.biome) floor.")
            }
        case "strike":
            if gndLeft == 0 {
                endMission(win: true,
                    reason: "Every turret, SAM and depot is burning. Clean work.")
            }
        case "ace", "intercept":
            if airLeft == 0 {
                endMission(win: true,
                    reason: "The ace is down and the wingmen with them. The bounty board notices.")
            }
        case "bridge":
            if gndLeft == 0 && st.bridgeWinT == 0 {
                st.bridgeWinT = 0.0001; ms = st
            }
        case "breach":
            if gndLeft == 0 && waterFillsExist {
                endMission(win: true,
                    reason: "The levee is breached and the basin is flooding. Beautiful work.")
            }
        case "finale":
            if st.phase == 0 && airLeft == 0 && gndLeft == 0 {
                st.phase = 1; ms = st
                let ace = m.aceId.flatMap { id in
                    DataTables.BOUNTIES.first { $0.id == id } }
                    ?? DataTables.BOUNTIES[[0, 6, 7, 8, 4][min(m.chapter, 4)]]
                if ace.elite == true {
                    spawnBountyHunt(ace, 620, Core.safeAlt(620, -640, 280), -640)
                } else {
                    spawnAce(ace, 620, Core.safeAlt(620, -640, 280), -640, scale: m.scale)
                }
                setObjective("Phase 2: shoot down \(ace.name)",
                    ace.elite == true
                        ? "Elite ace with wingmen — bonus: \(ace.condition?.label ?? "")"
                        : "Faster and meaner than the rest — use missiles and terrain")
                showToast("\(ace.name.uppercased()) IS HERE")
                AudioEngine.shared.sfx("locked")
            } else if st.phase == 1 && airLeft == 0 {
                endMission(win: true,
                    reason: "Finale complete. \(DataTables.CHAPTERS[m.chapter].name) is yours.")
            }
        default: break
        }
    }
}

// MARK: - Weapons + lock (JS playerFire/fireMissile/updateLock/updateBullets)
extension Game {
    var weaponRestricted: String? { ms?.weapon }
    func updateWeapons(_ dt: Double, input: InputState) {
        if player.dead { return }
        player.fireCd -= dt; player.mslCd -= dt; player.flareCd -= dt
        player.invuln -= dt
        let st = stats()
        if save.settings.gunCooldown {
            if player.overheated {
                player.gunHeat -= dt * 0.55 * (st["coolRate"] ?? 1)
                if player.gunHeat <= 0.35 {
                    player.overheated = false; player.gunHeat = max(0, player.gunHeat)
                    showToast("Cannon ready")
                }
            } else {
                player.gunHeat -= dt * 0.8 * (st["coolRate"] ?? 1)
            }
            player.gunHeat = max(0, player.gunHeat)
        }
        // Cannon (RT / X / touch FIRE) — fires with or without LT.
        if input.fire && player.fireCd <= 0 && weaponRestricted != "missile"
            && !player.overheated {
            player.fireCd = 1 / (st["fireRate"] ?? 12)
            let r = Core.realism()
            let lead = leadPoint()
            var aim = player.fwd()
            if let lead {
                let toLead = lead - player.pos
                let d = simd_length(toLead)
                let w = max(0.25, 1 - d / 2200) * r.aimAssist
                aim = simd_normalize(aim * (1 - w) + (toLead / max(d, 1)) * w)
            }
            let spread = 0.0038 * (1 - r.aimAssist * 0.55)
            aim = simd_normalize(aim + SIMD3(Double.random(in: -spread...spread),
                                             Double.random(in: -spread...spread),
                                             Double.random(in: -spread...spread)))
            let span = player.span * 0.42
            player.gunSide = -player.gunSide
            let muzzle = player.pos + player.right() * (span * player.gunSide)
                + player.fwd() * 3.5
            let vel = aim * (player.speed + 560)
            bullets.append(Bullet(pos: muzzle, prev: muzzle, vel: vel,
                                  life: 2.1, friendly: true,
                                  dmg: st["cannonDmg"] ?? 12))
            spawnParticles(muzzle, 0xffd98a, 6, 9, 0.12, 2.6, 0)
            AudioEngine.shared.sfx("cannon", vol: 0.75)
            Haptics.fire("cannon")
            if save.settings.gunCooldown {
                player.gunHeat += (st["heatPerShot"] ?? 0.045)
                if player.gunHeat >= (st["heatCap"] ?? 1) {
                    player.overheated = true
                    showToast("Cannon overheated")
                    AudioEngine.shared.sfx("hurt")
                }
            }
        }
        // Missile (RB / F / touch MSL)
        if input.missilePressed && player.mslCd <= 0 && weaponRestricted != "cannon" {
            fireMissile()
        }
        // Flares (LB / C / touch FLR)
        if input.flarePressed && player.flareCd <= 0 && player.flares > 0 {
            player.flares -= 1; player.flareCd = 0.7
            spawnParticles(player.pos, 0xffd98a, 22, 18, 1.3, 3.4, -8)
            for m in missiles where !m.friendly {
                if simd_length(m.pos - player.pos) < 900 {
                    m.decoy = true
                }
            }
            AudioEngine.shared.sfx("flare")
            Haptics.fire("flare")
        }
    }
    func fireMissile() {
        guard weaponRestricted != "cannon" else {
            showToast("Missiles disabled — cannon only"); return
        }
        if player.missiles <= 0 { showToast("Missiles empty"); return }
        player.missiles -= 1; player.mslCd = 0.55
        if ms != nil && ms!.huntBountyId != nil { ms!.huntMissiles += 1 }
        let m = MissileEnt(pos: player.pos + player.fwd() * 4
                           + player.right() * (player.mslSide * 3.2),
                           vel: player.fwd() * (player.speed + 120), friendly: true)
        player.mslSide = -player.mslSide
        m.quat = player.quat
        if lockProgress >= 1 {
            m.targetEnemy = lockEnemy; m.targetGround = lockGround
        }
        missiles.append(m)
        spawnParticles(m.pos, 0xffffff, 14, 12, 0.6, 3, 2, "smoke")
        AudioEngine.shared.sfx("missile")
        Haptics.fire("missile")
    }
    func leadPoint() -> SIMD3<Double>? {
        guard lockProgress >= 1 else { return nil }
        if let e = lockEnemy, !e.dead {
            let dist = simd_length(e.pos - player.pos)
            let t = dist / (player.speed + 560)
            return e.pos + e.vel * t
        }
        if let g = lockGround, !g.dead { return g.pos }
        return nil
    }
    func updateLock(_ dt: Double, input: InputState) {
        let st = stats()
        if input.targetPressed { switchTarget() }
        let focus = input.focusAim
        let maxRange = (st["radar"] ?? 1200) * (focus ? 1.35 : 1)
        let cone = (st["lockCone"] ?? 0.9) * (focus ? 0.8 : 1)
        let fwd = player.fwd()
        // Validate current lock
        var valid = false
        if let e = lockEnemy, !e.dead {
            let to = e.pos - player.pos, d = simd_length(to)
            valid = d < maxRange * 1.15
                && simd_dot(fwd, to / max(d, 1)) > cone * 0.82
                && !Core.losBlocked(player.pos, e.pos)
        } else if let g = lockGround, !g.dead {
            let to = g.pos - player.pos, d = simd_length(to)
            valid = d < maxRange * 1.15
                && simd_dot(fwd, to / max(d, 1)) > cone * 0.82
        }
        if valid {
            lockGrace = 0.45
            let wasFull = lockProgress >= 1
            lockProgress = min(1, lockProgress
                + dt / max(0.05, (st["lockTime"] ?? 0.5) * (focus ? 0.65 : 1)))
            if !wasFull && lockProgress >= 1 {
                AudioEngine.shared.sfx("locked"); Haptics.fire("lock")
            }
            return
        }
        lockGrace -= dt
        if lockGrace <= 0 || lockProgress < 1 {
            // acquire best candidate
            var bestE: Enemy? = nil, bestG: GroundTarget? = nil, bestScore = -1.0
            for e in enemies where !e.dead {
                let to = e.pos - player.pos, d = simd_length(to)
                if d > maxRange { continue }
                let dot = simd_dot(fwd, to / max(d, 1))
                if dot < cone { continue }
                if Core.losBlocked(player.pos, e.pos) { continue }
                let score = dot - d / maxRange * 0.15
                if score > bestScore { bestScore = score; bestE = e; bestG = nil }
            }
            for g in groundTargets where !g.dead {
                let to = g.pos - player.pos, d = simd_length(to)
                if d > maxRange { continue }
                let dot = simd_dot(fwd, to / max(d, 1))
                if dot < cone { continue }
                let score = dot - d / maxRange * 0.15 - 0.02
                if score > bestScore { bestScore = score; bestG = g; bestE = nil }
            }
            if bestE !== lockEnemy || bestG !== lockGround {
                lockEnemy = bestE; lockGround = bestG; lockProgress = 0
            }
            if lockEnemy != nil || lockGround != nil {
                lockProgress = min(1, lockProgress
                    + dt / max(0.05, (st["lockTime"] ?? 0.5) * (focus ? 0.65 : 1)))
                if lockProgress >= 1 && lockGrace <= 0 {
                    AudioEngine.shared.sfx("locked")
                }
            } else { lockProgress = 0 }
        }
    }
    func switchTarget() {
        var cands: [(Double, Enemy?, GroundTarget?)] = []
        for e in enemies where !e.dead {
            cands.append((simd_length(e.pos - player.pos), e, nil))
        }
        for g in groundTargets where !g.dead {
            cands.append((simd_length(g.pos - player.pos), nil, g))
        }
        cands.sort { $0.0 < $1.0 }
        if cands.isEmpty { return }
        var idx = 0
        if let cur = cands.firstIndex(where: {
            ($0.1 != nil && $0.1 === lockEnemy) || ($0.2 != nil && $0.2 === lockGround)
        }) { idx = (cur + 1) % cands.count }
        lockEnemy = cands[idx].1; lockGround = cands[idx].2
        lockProgress = 0; lockGrace = 0
        AudioEngine.shared.sfx("lock")
    }
    func segmentHit(_ a: SIMD3<Double>, _ b: SIMD3<Double>, _ c: SIMD3<Double>,
                    _ radius: Double) -> Double? {
        let ab = b - a, ac = c - a
        let t = max(0, min(1, simd_dot(ac, ab) / max(simd_dot(ab, ab), 0.001)))
        let p = a + ab * t
        return simd_length(c - p) < radius ? t : nil
    }
    func updateBullets(_ dt: Double) {
        for b in bullets {
            b.prev = b.pos
            b.pos += b.vel * dt
            b.life -= dt
            if b.life <= 0 { b.dead = true; continue }
            let gy = Core.heightAt(b.pos.x, b.pos.z)
            let water = Core.biome().water
            if b.pos.y <= max(gy, water) {
                b.dead = true
                if gy >= water {
                    groundImpact(b.pos.x, b.pos.z, "bullet")
                } else {
                    splashAt(SIMD3(b.pos.x, water, b.pos.z), false)
                }
                continue
            }
            if b.friendly {
                for e in enemies where !e.dead {
                    if segmentHit(b.prev, b.pos, e.pos, e.radius + 2.2) != nil {
                        b.dead = true
                        damageEnemy(e, b.dmg, e.pos, fromPlayer: true)
                        break
                    }
                }
                if b.dead { continue }
                for g in groundTargets where !g.dead {
                    if segmentHit(b.prev, b.pos, g.pos, 11) != nil {
                        b.dead = true
                        damageGround(g, b.dmg, g.pos, fromPlayer: true)
                        break
                    }
                }
            } else if !player.dead {
                if segmentHit(b.prev, b.pos, player.pos, 5.2) != nil {
                    b.dead = true
                    damagePlayer(b.dmg, b.pos)
                }
            }
        }
        bullets.removeAll { $0.dead }
    }
    func updateMissiles(_ dt: Double) {
        for m in missiles {
            m.life -= dt
            if m.life <= 0 { m.dead = true; continue }
            var targetPos: SIMD3<Double>? = nil
            if m.friendly {
                if let e = m.targetEnemy, !e.dead { targetPos = e.pos }
                else if let g = m.targetGround, !g.dead { targetPos = g.pos }
            } else if !m.decoy && !player.dead {
                targetPos = player.pos
            }
            let speed = simd_length(m.vel)
            let newSpeed = min(520, speed + 620 * dt)
            var dir = simd_normalize(m.vel)
            if let tp = targetPos {
                let to = simd_normalize(tp + (m.targetEnemy?.vel ?? SIMD3<Double>(repeating: 0))
                    * min(1.2, simd_length(tp - m.pos) / max(newSpeed, 1)) - m.pos)
                let turn = m.friendly ? 2.6 : 1.7 + 0.9 * Core.aiT()
                dir = simd_normalize(dir + (to - dir) * min(1, turn * dt))
            }
            m.vel = dir * newSpeed
            m.pos += m.vel * dt
            m.quat = lookQuat(from: m.pos, to: m.pos + dir)
            m.trailT -= dt
            if m.trailT <= 0 {
                m.trailT = 0.03
                spawnParticles(m.pos, 0xe8f0fa, 2, 3, 0.7, 2.8, 1, "smoke")
            }
            // proximity fuse / impact
            var hit = false
            if m.friendly {
                if let e = m.targetEnemy, !e.dead,
                   simd_length(e.pos - m.pos) < e.radius + 9 {
                    damageEnemy(e, 85, e.pos, fromPlayer: true); hit = true
                } else if let g = m.targetGround, !g.dead,
                          simd_length(g.pos - m.pos) < 16 {
                    damageGround(g, 85, g.pos, fromPlayer: true); hit = true
                } else {
                    for e in enemies where !e.dead {
                        if simd_length(e.pos - m.pos) < e.radius + 6 {
                            damageEnemy(e, 85, e.pos, fromPlayer: true)
                            hit = true; break
                        }
                    }
                }
            } else if !player.dead && !m.decoy,
                      simd_length(player.pos - m.pos) < 12 {
                damagePlayer(26 * (Core.diff()["dmg"] ?? 1), m.pos); hit = true
            }
            let gy = Core.heightAt(m.pos.x, m.pos.z)
            let water = Core.biome().water
            if !hit && m.pos.y <= max(gy, water) {
                hit = true
                if gy >= water {
                    groundImpact(m.pos.x, m.pos.z, "missile")
                    explode(m.pos, false)
                } else { splashAt(SIMD3(m.pos.x, water, m.pos.z), true) }
            } else if hit {
                explode(m.pos, false)
            }
            if hit { m.dead = true }
        }
        missiles.removeAll { $0.dead }
    }
}

// MARK: - Enemy AI (JS updateEnemyAI: patrol/intercept/attack/flee/evade/
// regroup/retreat/objective, elite floor, director)
extension Game {
    func updateEnemies(_ dt: Double) {
        let diff = Core.diff()
        let baseT = Core.aiT()
        let realismCache = Core.realism()
        for e in enemies where !e.dead {
            let t = e.elite ? max(baseT, 0.82) : baseT
            let r = realismCache
            let toPlayer = player.pos - e.pos
            let dist = simd_length(toPlayer)
            e.stateT -= dt; e.fireCd -= dt; e.mslCd -= dt; e.burstT -= dt
            // Objective anchors
            var objectivePos: SIMD3<Double>? = nil
            if e.attackTower {
                let tp = towerXZ()
                objectivePos = SIMD3(tp.x, Core.heightAt(tp.x, tp.z) + 70, tp.z)
            } else if e.attackTransport, let tr = transport, !tr.dead {
                objectivePos = tr.pos
            }
            let objDist = objectivePos.map { simd_length($0 - e.pos) } ?? 1e9
            let hpFrac = e.hp / max(e.maxHp, 1)
            let aggroR = (700 + 900 * t) * (diff["aggro"] ?? 1)
            let pressed = dist < 520 && simd_dot(player.fwd(), simd_normalize(e.pos - player.pos)) > 0.82
            // State transitions
            if hpFrac < 0.3 && e.state != "retreat" && t > 0.3 {
                e.state = "retreat"; e.stateT = 4 + Double.random(in: 0..<2)
                e.rally = e.pos - simd_normalize(toPlayer) * 1400
                e.rally.y = Core.safeAlt(e.rally.x, e.rally.z, 320)
            } else if e.state == "retreat" && e.stateT <= 0 {
                e.state = hpFrac < 0.45 ? "regroup" : "intercept"
                e.stateT = 3
            } else if pressed && e.state != "evade" && t > 0.2 {
                e.state = "evade"; e.stateT = 0.9 + 0.8 * t
                e.evadeDir = Double.random(in: 0...1) < 0.5 ? -1 : 1
            } else if e.state == "evade" && e.stateT <= 0 {
                e.state = "attack"; e.stateT = 2
            } else if e.state == "patrol" && (dist < aggroR || objDist < 900) {
                e.state = "intercept"; e.stateT = 2
            } else if e.state == "intercept" && dist < 640 {
                e.state = "attack"; e.stateT = 2.4
            } else if e.state == "attack" && dist > 1050 {
                e.state = "intercept"; e.stateT = 2
            } else if e.state == "flee" && e.stateT <= 0 {
                e.state = "regroup"; e.stateT = 2.5
                e.rally = e.pos - simd_normalize(toPlayer) * 1100
                e.rally.y = Core.safeAlt(e.rally.x, e.rally.z, 300)
            } else if e.state == "regroup" && e.stateT <= 0 {
                e.state = "intercept"; e.stateT = 2
            } else if e.state == "intercept" && hpFrac < 0.55
                        && dist < 420 && t > 0.45 {
                e.state = "flee"; e.stateT = 1.6 + t
            }
            if objectivePos != nil && e.state == "patrol" { e.state = "objective" }
            // Desired point + speed factor
            var desired = e.pos + e.fwd() * 400
            var speedMul = 1.0
            switch e.state {
            case "patrol":
                e.patrolA += dt * 0.16
                let px = e.home.x + cos(e.patrolA) * 620
                let pz = e.home.z + sin(e.patrolA) * 520
                desired = SIMD3(px, Core.safeAlt(px, pz, 230), pz)
                speedMul = 0.72
            case "intercept":
                let lead = player.pos + player.vel * min(2.2, dist / max(e.speed, 1))
                desired = lead; speedMul = 1.08
            case "attack":
                let off = SIMD3(sin(elapsed * 0.9 + Double(e.id)) * 60,
                                26 + sin(elapsed * 1.3 + Double(e.id)) * 20,
                                cos(elapsed * 0.9 + Double(e.id)) * 60)
                desired = player.pos + off
                speedMul = dist < 240 ? 0.92 : 1.02
            case "flee", "retreat":
                desired = e.pos - simd_normalize(toPlayer) * 900
                desired.y = Core.safeAlt(desired.x, desired.z, 340)
                speedMul = 1.16
            case "evade":
                let side = simd_cross(SIMD3<Double>(0, 1, 0), e.fwd())
                desired = e.pos + e.fwd() * 300 + side * (e.evadeDir * 420)
                    + SIMD3(0, 90 * t, 0)
                speedMul = 1.12
            case "regroup":
                desired = e.rally; speedMul = 1.05
            case "objective":
                if let op = objectivePos {
                    desired = op + SIMD3(sin(elapsed * 0.7 + Double(e.id)) * 120, 30,
                                         cos(elapsed * 0.7 + Double(e.id)) * 120)
                }
                speedMul = 1.0
            default: break
            }
            // Terrain / ceiling / bounds avoidance
            let ahead = e.pos + e.fwd() * (e.speed * 2.2)
            let aheadGround = Core.heightAt(ahead.x, ahead.z)
            if e.pos.y < aheadGround + 70 || ahead.y < aheadGround + 40 {
                desired.y = max(desired.y, aheadGround + 150)
            }
            let groundHere = Core.heightAt(e.pos.x, e.pos.z)
            if e.pos.y < groundHere + 42 { desired.y = groundHere + 130 }
            if desired.y > 980 { desired.y = 980 }
            let rr = hypot(desired.x, desired.z)
            if rr > Core.BOUND_R - 400 {
                desired.x *= (Core.BOUND_R - 400) / rr
                desired.z *= (Core.BOUND_R - 400) / rr
            }
            // Steering: turn toward desired at agility rate, bank into turn
            var toDes = desired - e.pos
            if simd_length_squared(toDes) < 1 { toDes = e.fwd() }
            let desDir = simd_normalize(toDes)
            let curDir = e.fwd()
            let turnRate = (0.55 + 0.75 * t) * e.agility * r.turnAuthority
            let maxTurn = turnRate * dt
            let angle = acos(max(-1, min(1, simd_dot(curDir, desDir))))
            var newDir = desDir
            if angle > maxTurn && angle > 0.0001 {
                let frac = maxTurn / angle
                newDir = simd_normalize(curDir * (1 - frac) + desDir * frac)
            }
            // Bank from lateral turn component
            let side = simd_cross(SIMD3<Double>(0, 1, 0), curDir)
            let lat = simd_dot(side, desDir)
            let targetBank = max(-1.15, min(1.15, -lat * 1.7))
            e.bank += (targetBank - e.bank) * min(1, dt * 3.2)
            let baseQ = lookQuat(from: SIMD3<Double>(repeating: 0), to: newDir)
            let rollQ = simd_quatd(angle: e.bank, axis: SIMD3(0, 0, -1))
            e.quat = baseQ * rollQ
            let targetSpeed = e.speed * speedMul
            e.curSpeed += (targetSpeed - e.curSpeed) * min(1, dt * 1.4)
            e.vel = newDir * e.curSpeed
            e.pos += e.vel * dt
            if e.pos.y < groundHere + 12 { e.pos.y = groundHere + 12 }
            if e.pos.y > 1050 { e.pos.y = 1050 }
            // Smoke when hurt
            e.smokeT -= dt
            if hpFrac < 0.55 && e.smokeT <= 0 {
                e.smokeT = hpFrac < 0.3 ? 0.03 : 0.07
                spawnParticles(e.pos, 0x3a4048, 1, 2, 1.1, 3.6, 3, "smoke")
                if hpFrac < 0.3 {
                    spawnParticles(e.pos, 0xff8c42, 1, 4, 0.4, 3, -2, "fire")
                }
            }
            // Weapons (never while fleeing/retreating)
            let canShoot = e.state != "flee" && e.state != "retreat"
                && e.state != "patrol" && !player.dead
            if canShoot {
                let aimTarget: SIMD3<Double>
                let aimDist: Double
                if e.attackTransport, let tr = transport, !tr.dead,
                   simd_length(tr.pos - e.pos) < dist {
                    aimTarget = tr.pos; aimDist = simd_length(tr.pos - e.pos)
                } else if e.attackTower, let op = objectivePos, objDist < dist {
                    aimTarget = op; aimDist = objDist
                } else { aimTarget = player.pos; aimDist = dist }
                let toAim = aimTarget - e.pos
                let aimDot = simd_dot(e.fwd(), simd_normalize(toAim))
                if aimDist < 780 && aimDot > 0.86 && e.fireCd <= 0 {
                    e.burst += 1
                    e.fireCd = 0.14
                    if e.burst >= 4 + Int(t * 5) {
                        e.burst = 0
                        e.fireCd = (1.5 - 0.8 * t) * (diff["react"] ?? 1)
                    }
                    let spread = (diff["spread"] ?? 1.4) * 0.011
                    var dir = simd_normalize(toAim
                        + (aimTarget == player.pos ? player.vel : SIMD3<Double>(repeating: 0))
                        * min(0.7, aimDist / 620))
                    dir = simd_normalize(dir + SIMD3(
                        Double.random(in: -spread...spread),
                        Double.random(in: -spread...spread),
                        Double.random(in: -spread...spread)))
                    bullets.append(Bullet(
                        pos: e.pos + e.fwd() * 6, prev: e.pos + e.fwd() * 6,
                        vel: dir * 620, life: 2.0, friendly: false,
                        dmg: 4.2 * (diff["dmg"] ?? 1) * r.enemyDmg))
                    if aimDist < 900 { AudioEngine.shared.sfx("enemyCannon", vol: 0.4) }
                }
                // Ace missiles
                if e.kind == "ace" && aimDist < 1500 && aimDist > 380
                    && aimDot > 0.8 && e.mslCd <= 0 && aimTarget == player.pos {
                    e.mslCd = (5.5 - 2.4 * t) * (diff["msl"] ?? 1)
                    let m = MissileEnt(pos: e.pos + SIMD3(0, -2, 0),
                                       vel: e.fwd() * (e.curSpeed + 140),
                                       friendly: false)
                    m.quat = e.quat
                    missiles.append(m)
                    warnMissile = 2.2
                    AudioEngine.shared.sfx("warn")
                }
            }
            // Tower damage from attackers
            if e.attackTower, let op = objectivePos, objDist < 420 {
                towerHp -= dt * 1.6 * (diff["dmg"] ?? 1)
            }
            // Collision with player
            if !player.dead && dist < e.radius + 5 {
                damagePlayer(18, e.pos)
                damageEnemy(e, 60, e.pos, fromPlayer: false)
            }
        }
        enemies.removeAll { $0.dead }
        // Transport flight
        if let tr = transport, !tr.dead {
            let dest = transportDest
            let to = dest - tr.pos
            if simd_length(to) < 240 {
                // arrived — handled in mission update
            } else {
                let dir = simd_normalize(to)
                tr.vel = dir * tr.speed
                tr.pos += tr.vel * dt
                tr.quat = lookQuat(from: tr.pos, to: dest)
                tr.smokeT -= dt
                if tr.hp < tr.maxHp * 0.5 && tr.smokeT <= 0 {
                    tr.smokeT = 0.06
                    spawnParticles(tr.pos, 0x3a4048, 1, 2, 1.2, 4.5, 3, "smoke")
                }
            }
        }
        // Ground weapons
        for g in groundTargets where !g.dead {
            g.fireCd -= dt; g.mslCd -= dt; g.burstT -= dt
            let to = player.pos - g.pos
            let dist = simd_length(to)
            if player.dead || dist > 1050 { continue }
            if Core.losBlocked(g.pos, player.pos) { continue }
            if g.kind == "sam" {
                if dist > 420 && dist < 1550 && g.mslCd <= 0 {
                    g.mslCd = (6.5 - 2.6 * baseT) * (diff["msl"] ?? 1)
                    let m = MissileEnt(pos: g.pos + SIMD3(0, 8, 0),
                                       vel: SIMD3(0, 150, 0), friendly: false)
                    missiles.append(m)
                    warnMissile = 2.2
                    AudioEngine.shared.sfx("warn")
                }
            } else if g.kind == "turret" && dist < 820 && g.fireCd <= 0 {
                g.burst += 1; g.fireCd = 0.16
                if g.burst >= 5 {
                    g.burst = 0
                    g.fireCd = (1.7 - 0.8 * baseT) * (diff["react"] ?? 1)
                }
                let spread = (diff["spread"] ?? 1.4) * 0.013
                var dir = simd_normalize(to + player.vel * min(0.6, dist / 600))
                dir = simd_normalize(dir + SIMD3(
                    Double.random(in: -spread...spread),
                    Double.random(in: -spread...spread),
                    Double.random(in: -spread...spread)))
                bullets.append(Bullet(pos: g.pos + SIMD3(0, 6, 0),
                                      prev: g.pos + SIMD3(0, 6, 0),
                                      vel: dir * 600, life: 2.0, friendly: false,
                                      dmg: 3.6 * (diff["dmg"] ?? 1)))
                if dist < 900 { AudioEngine.shared.sfx("enemyCannon", vol: 0.35) }
            }
        }
        groundTargets.removeAll { $0.dead }
    }
    // Spawn director (free flight): recycle far, cap, intercept spawns.
    func updateDirector(_ dt: Double) {
        guard freeFlight, var st = ms, !save.settings.peacefulFree else { return }
        st.spawnT -= dt
        // recycle enemies that wandered far behind
        for e in enemies where !e.dead && e.bounty == nil {
            if simd_length(e.pos - player.pos) > 5200 {
                let p = interceptSpawnPos(2100, 70)
                e.pos = SIMD3(p.x, p.y, p.z); e.home = e.pos
                e.state = "intercept"
            }
        }
        if st.spawnT <= 0 {
            st.spawnT = Core.diff()["spawn"] ?? 14
            let alive = enemies.filter { !$0.dead && $0.bounty == nil }.count
            if alive < Core.freeCap() {
                let p = interceptSpawnPos(1750, 80)
                spawnDrone(p.x, p.y, p.z)
                if Core.aiT() > 0.6 && alive + 1 < Core.freeCap()
                    && Double.random(in: 0...1) < 0.5 {
                    let p2 = interceptSpawnPos(1950, 90)
                    spawnDrone(p2.x, p2.y, p2.z)
                }
            }
        }
        ms = st
    }
}

// MARK: - Mission update / events / pickups / HUD snapshot / main step
extension Game {
    func updateMission(_ dt: Double) {
        guard var st = ms, !st.finished else { return }
        if freeFlight {
            updateFreeEvents(dt)
            return
        }
        if st.type == "endless" {
            if enemies.filter({ !$0.dead }).isEmpty {
                spawnEndlessWave()
            }
            setObjective("Endless Bounty — wave \(ms!.wave)",
                         "Score \(ms!.score) · best wave \(save.bestWave) · survive")
            return
        }
        guard let m = mission else { return }
        switch m.type {
        case "rings", "lowalt":
            st.timer -= dt; ms = st
            if let ring = rings.first(where: { !$0.done }) {
                if simd_length(player.pos - ring.pos) < 34 {
                    ring.done = true
                    st.gatesDone += 1; ms = st
                    earnCash(60, "Gate \(st.gatesDone)/\(st.need)")
                    AudioEngine.shared.sfx("gate"); Haptics.fire("gate")
                    if st.gatesDone >= st.need {
                        endMission(win: true,
                            reason: m.type == "lowalt"
                                ? "Every low gate threaded. The valley keeps its secrets."
                                : "Every gate threaded with time to spare.")
                        return
                    }
                }
            }
            if st.timer <= 0 {
                endMission(win: false, reason: "Out of time — the course reset.")
                return
            }
            setObjective("\(m.type == "lowalt" ? "Low gates" : "Gates") \(st.gatesDone)/\(st.need) · \(Int(ceil(st.timer)))s",
                         "Follow the gold marker")
        case "defense":
            st.timer -= dt; ms = st
            if enemies.filter({ !$0.dead }).isEmpty && st.timer > 0 {
                spawnDefenseWave()
            }
            if towerHp <= 0 {
                endMission(win: false, reason: "The spire fell. The waves were too many.")
                return
            }
            if st.timer <= 0 {
                endMission(win: true,
                    reason: "The spire still stands and the waves broke. Well defended.")
                return
            }
            setObjective("Defend the spire · \(Int(ceil(st.timer)))s",
                         "Tower hull \(Int(max(0, towerHp)))% · wave \(st.wave)")
        case "escort":
            guard let tr = transport else { return }
            if tr.hp <= 0 && !tr.dead {
                tr.dead = true; explode(tr.pos, true)
                groundImpact(tr.pos.x, tr.pos.z, "plane")
                endMission(win: false, reason: "The transport went down.")
                return
            }
            // enemy bullets vs transport handled by proximity check
            for b in bullets where !b.friendly && !b.dead {
                if segmentHit(b.prev, b.pos, tr.pos, 14) != nil {
                    b.dead = true; tr.hp -= b.dmg
                }
            }
            let d = simd_length(transportDest - tr.pos)
            if d < 240 {
                endMission(win: true,
                    reason: "Transport delivered. The drop zone crew sends thanks.")
                return
            }
            setObjective("Escort the transport · \(Int(d)) to go",
                         "Transport hull \(Int(max(0, tr.hp / tr.maxHp * 100)))%")
        case "breach":
            let gndLeft = groundTargets.filter { !$0.dead }.count
            if gndLeft == 0 && !waterFillsExist {
                setObjective("Levee targets down — crater below water level",
                             "Missiles at the marker until the sea connects")
            } else {
                setObjective(m.brief, "Targets left: \(gndLeft)")
            }
            checkMissionProgress()
        case "flood":
            if waterFillsExist {
                endMission(win: true,
                    reason: "Water is pouring into your crater basin. Engineering by ordnance.")
                return
            }
            setObjective(m.brief, "Missile the shoreline at the marker")
        case "runway":
            var count = 0
            if let mp = st.markerPos {
                for c in Core.craters where c.tier != "bullet" {
                    if hypot(c.x - mp.x, c.z - mp.z) < 320 { count += 1 }
                }
            }
            st.runwayCraters = count; ms = st
            if count >= 4 {
                endMission(win: true,
                    reason: "Four craters on the strip. Nothing takes off from there.")
                return
            }
            setObjective("\(m.brief) · \(count)/4 craters",
                         "Missiles, downed drones and planes all count")
        case "bridge":
            var dropped = 0
            for i in st.bridgeSegs.indices {
                let seg = st.bridgeSegs[i]
                let alive = groundTargets.contains { $0.id == seg.depotId && !$0.dead }
                if !alive && st.bridgeSegs[i].dropT == 0 {
                    st.bridgeSegs[i].dropT = 0.0001
                }
                if st.bridgeSegs[i].dropT > 0 {
                    st.bridgeSegs[i].dropT += dt
                    if st.bridgeSegs[i].dropT > 1.2 { dropped += 1 }
                }
            }
            ms = st
            if st.bridgeWinT > 0 {
                st.bridgeWinT += dt; ms = st
                if st.bridgeWinT > 2.2 {
                    endMission(win: true,
                        reason: "The bridge is in the river. Supply line cut.")
                    return
                }
            }
            setObjective("\(m.brief) · \(dropped)/3 spans down",
                         "Drop the three deck depots")
        default:
            checkMissionProgress()
        }
    }
    func updateFreeEvents(_ dt: Double) {
        guard var st = ms else { return }
        st.eventT -= dt
        if st.eventT <= 0 {
            st.eventT = save.settings.peacefulFree ? 16 : 34
            ms = st
            spawnFreeEvent()
            return
        }
        // ring challenge progress
        if let ring = rings.first(where: { !$0.done }) {
            if simd_length(player.pos - ring.pos) < 34 {
                ring.done = true; st.gatesDone += 1; ms = st
                earnCash(75, "Gate \(st.gatesDone)/\(st.need)")
                AudioEngine.shared.sfx("gate")
                if st.gatesDone >= st.need {
                    earnCash(500, "Ring challenge complete")
                    rings = []
                }
            }
        }
        ms = st
    }
    func spawnFreeEvent() {
        let roll = Double.random(in: 0...1)
        if roll < 0.4 {
            // ring challenge ahead of the player
            rings = []
            var p = player.pos + player.fwd() * 900
            p.y = Core.safeAlt(p.x, p.z, 200)
            var heading = atan2(-player.fwd().x, -player.fwd().z)
            for i in 0..<6 {
                spawnRing(p.x, p.y, p.z, heading: heading)
                heading += Double.random(in: -0.5...0.5)
                p += SIMD3(-sin(heading), 0, -cos(heading)) * 780
                p.y = Core.safeAlt(p.x, p.z, 200)
            }
            if ms != nil { ms!.need = 6; ms!.gatesDone = 0 }
            showToast("Ring challenge — 6 gates, follow the gold markers")
        } else if roll < 0.7 && !save.settings.peacefulFree {
            let p = interceptSpawnPos(1500, 60)
            spawnDrone(p.x, p.y, p.z, hp: 62, speed: 42, agility: 1.1,
                       color: 0xffc456, name: "Bounty Drone")
            showToast("A gold bounty drone is nearby — worth extra cash")
        } else {
            pickups.append(Pickup(pos: player.pos + player.fwd() * 700
                                  + SIMD3(0, 40, 0), amount: 30))
            showToast("Supply drop ahead — fly through the green marker")
        }
    }
    func updatePickups(_ dt: Double) {
        for pk in pickups {
            pk.life -= dt
            if pk.life <= 0 { pk.dead = true; continue }
            if !player.dead && simd_length(pk.pos - player.pos) < 26 {
                pk.dead = true
                let before = player.hull
                player.hull = min(player.maxHull, player.hull + pk.amount)
                let st = stats()
                player.missiles = min(Int(st["maxMissiles"] ?? 6), player.missiles + 2)
                player.flares = min(Int(st["maxFlares"] ?? 9), player.flares + 1)
                showToast("Repaired +\(Int(player.hull - before)) hull · +2 missiles · +1 flare")
                AudioEngine.shared.sfx("pickup"); Haptics.fire("pickup")
            }
        }
        pickups.removeAll { $0.dead }
        // base tower repair zone
        let tp = towerXZ()
        let dTower = hypot(player.pos.x - tp.x, player.pos.z - tp.z)
        if dTower < 420 && !player.dead && player.hull < player.maxHull {
            player.hull = min(player.maxHull, player.hull + dt * 9)
            if player.hull >= player.maxHull { showToast("Hull fully repaired") }
        }
    }
    func updateParticles(_ dt: Double) {
        // Parallel across cores when the pool is large; each particle is
        // independent, removal happens serially after.
        if particles.count > 400 {
            let ps = particles
            DispatchQueue.concurrentPerform(iterations: ps.count) { i in
                let p = ps[i]
                p.life -= dt; p.vel.y += p.grav * dt; p.pos += p.vel * dt
                if p.mode == "smoke" { p.size += dt * 2.4 }
            }
        } else {
            for p in particles {
                p.life -= dt; p.vel.y += p.grav * dt; p.pos += p.vel * dt
                if p.mode == "smoke" { p.size += dt * 2.4 }
            }
        }
        particles.removeAll { $0.life <= 0 }
        for rb in rubble where !rb.settled {
            rb.vel.y -= 42 * dt
            rb.pos += rb.vel * dt
            rb.rot += rb.rotV * dt
            let gy = Core.heightAt(rb.pos.x, rb.pos.z) + rb.scale * 0.4
            if rb.pos.y <= gy { rb.pos.y = gy; rb.settled = true }
        }
        for t in dynTrees where !t.settled {
            t.vel.y -= 30 * dt
            t.pos += t.vel * dt
            t.ang += t.angVel * dt
            let gy = Core.heightAt(t.pos.x, t.pos.z) + t.scale * 0.35
            if t.pos.y <= gy {
                t.pos.y = gy
                if simd_length(t.vel) < 14 { t.settled = true }
                t.vel *= 0.35; t.angVel *= 0.4
            }
        }
        // crater fires
        for i in Core.craters.indices where Core.craters[i].fireT > 0 {
            Core.craters[i].fireT -= dt
            if Double.random(in: 0...1) < dt * 9 {
                let c = Core.craters[i]
                let a = Double.random(in: 0..<(Double.pi * 2))
                let rr = c.r * Double.random(in: 0.05...0.5)
                let x = c.x + cos(a) * rr, z = c.z + sin(a) * rr
                spawnParticles(SIMD3(x, Core.heightAt(x, z) + 3, z),
                               0xff8c42, 2, 5, 0.8, 4.6, 9, "fire")
                spawnParticles(SIMD3(x, Core.heightAt(x, z) + 8, z),
                               0x3a4048, 1, 3, 1.6, 4.2, 6, "smoke")
            }
        }
        // player contrails / damage smoke / vapor
        if screen == .flying && !player.dead {
            player.trailT -= dt
            let alt = player.pos.y - Core.heightAt(player.pos.x, player.pos.z)
            if player.trailT <= 0 {
                player.trailT = 0.045
                if alt > 330 || player.boosting {
                    for side in [-1.0, 1.0] {
                        let p = player.pos + player.right() * (player.span * 0.46 * side)
                        spawnParticles(p, 0xffffff, 1, 1.5, 1.5, 2.6, 0.6, "smoke")
                    }
                }
                if player.hull < player.maxHull * 0.5 {
                    spawnParticles(player.pos, 0x3a4048, 1, 2, 1.1, 3.4, 3, "smoke")
                    if player.hull < player.maxHull * 0.28 {
                        spawnParticles(player.pos, 0xff8c42, 1, 4, 0.4, 3, -2, "fire")
                    }
                }
            }
        }
    }
    func updateRegionToast() {
        let w = Core.regionWeights(player.pos.x, player.pos.z)
        guard let best = w.max(by: { $0.value < $1.value }),
              best.value > 0.55 else { return }
        let name = Core.REGIONS[best.key]?.name ?? best.key
        if name != lastRegion {
            lastRegion = name
            regionToast = name; regionToastT = 3.2
        }
    }
    func buildHud() {
        let st = stats()
        var h = hud
        h.speedKt = player.speed * 1.94
        h.altM = max(0, player.pos.y - Core.heightAt(player.pos.x, player.pos.z))
        h.hull = player.hull; h.maxHull = player.maxHull
        h.missiles = Double(player.missiles)
        h.flares = Double(player.flares)
        h.heat = save.settings.gunCooldown
            ? player.gunHeat / max(0.01, st["heatCap"] ?? 1) : 0
        h.overheated = player.overheated
        h.throttle = player.throttle
        h.lockProgress = lockProgress
        h.locked = lockProgress >= 1
        h.lockName = lockEnemy?.name ?? lockGround?.name ?? ""
        h.lockDist = lockEnemy.map { simd_length($0.pos - player.pos) }
            ?? lockGround.map { simd_length($0.pos - player.pos) } ?? 0
        h.focusAim = input.focusAim
        h.warning = warnMissile > 0 ? "MISSILE INBOUND"
            : player.hull < player.maxHull * 0.3 && !player.dead ? "HULL CRITICAL"
            : nil
        h.stallWarn = player.stall
        h.regionName = regionToastT > 0 ? regionToast : nil
        h.fps = governor.fps; h.frameMs = governor.frameMs
        h.onePercentLow = governor.low1; h.displayHz = governor.refresh
        h.capReason = governor.capReason; h.tier = governor.tierName
        h.governorState = governor.stateText
        h.cpuMs = perfCpuMs; h.gpuMs = perfGpuMs; h.simMs = perfSimMs
        h.drawCalls = perfDrawCalls; h.triangles = perfTriangles
        hud = h
        // world markers (projected in updateProjection)
        var mk: [Marker] = []
        let radar = st["radar"] ?? 1200
        for e in enemies where !e.dead {
            let d = simd_length(e.pos - player.pos)
            if d > radar * 1.6 && e.bounty == nil { continue }
            mk.append(Marker(kind: e.bounty != nil ? "bounty" : "enemy",
                label: e.bounty != nil ? "\(e.name) · \(Int(d))" : "\(Int(d))",
                locked: lockEnemy === e, pos: e.pos))
        }
        for gt in groundTargets where !gt.dead {
            let d = simd_length(gt.pos - player.pos)
            if d > radar * 1.6 { continue }
            mk.append(Marker(kind: "ground", label: "\(Int(d))",
                locked: lockGround === gt, pos: gt.pos))
        }
        if let ring = rings.first(where: { !$0.done }) {
            mk.append(Marker(kind: "ring",
                label: "\(Int(simd_length(ring.pos - player.pos)))",
                locked: false, pos: ring.pos))
        }
        if let mp = ms?.markerPos {
            mk.append(Marker(kind: "objective",
                label: "\(Int(simd_length(mp - player.pos)))",
                locked: false, pos: mp))
        }
        if let tr = transport, !tr.dead {
            mk.append(Marker(kind: "friendly",
                label: "TRANSPORT \(Int(simd_length(tr.pos - player.pos)))",
                locked: false, pos: tr.pos))
            mk.append(Marker(kind: "objective", label: "DROP ZONE",
                locked: false, pos: transportDest))
        }
        for pk in pickups {
            mk.append(Marker(kind: "pickup", label: "+",
                locked: false, pos: pk.pos))
        }
        markers = mk
        lead = leadPoint()
    }
    /// Renderer calls this with the frame view-projection matrix; markers
    /// behind the camera clamp to the screen edge (web behaviour).
    func updateProjection(vp: simd_double4x4) {
        func project(_ p: SIMD3<Double>) -> (Double, Double, Bool) {
            let c = vp * SIMD4<Double>(p.x, p.y, p.z, 1)
            if c.w <= 0.1 {
                // behind: clamp to edge by sign of x
                return (c.x >= 0 ? 1.02 : -1.02, -0.92, false)
            }
            return (c.x / c.w, c.y / c.w, true)
        }
        var out: [Marker] = []
        for var m in markers {
            let (x, y, front) = project(m.pos)
            m.x = max(-1.02, min(1.02, x))
            m.y = max(-0.96, min(0.96, y))
            if !front { m.label = "" }
            out.append(m)
        }
        hud.markers = out
        if let lead {
            let (x, y, front) = project(lead)
            hud.leadX = front ? x : nil
            hud.leadY = front ? y : nil
        } else { hud.leadX = nil; hud.leadY = nil }
    }
    // MARK: main fixed-step update (called by Renderer at 60Hz sim)
    func step(dt: Double, input: InputState) {
        elapsed += dt
        if toastT > 0 { toastT -= dt; if toastT <= 0 { toast = nil } }
        if regionToastT > 0 { regionToastT -= dt }
        warnMissile = max(0, warnMissile - dt)
        shake = max(0, shake - dt * 2.2)
        if screen == .flying {
            if input.pausePressed { pause(); return }
            if input.cameraPressed {
                cameraMode = (cameraMode + 1) % 3
                showToast(["Chase camera", "Cockpit camera", "Far camera"][cameraMode])
            }
            // input preprocessing (JS: strongest axis, sensitivity, invertY, 0.88)
            var inp = input
            let sens = input.padActive ? save.settings.padSens : save.settings.touchSens
            inp.pitch = max(-1, min(1, inp.pitch * sens * 0.88
                * (save.settings.invertY ? -1 : 1)))
            inp.roll = max(-1, min(1, inp.roll * sens * 0.88))
            player.throttle = input.throttle
            if !player.dead {
                let st = stats()
                let floorY = buildingFloorAt(player.pos.x, player.pos.z)
                let impact = player.update(dt: dt, input: inp,
                    maxSpeed: st["maxSpeed"] ?? 110, agility: st["agility"] ?? 1,
                    boostMul: st["boost"] ?? 2.15,
                    autoLevelOn: save.settings.autoLevel, buildingFloor: floorY)
                if impact > 0 {
                    damagePlayer(min(46, impact * 0.55), player.pos)
                    spawnParticles(player.pos, 0xffd98a, 20, 16, 0.5, 3, -6)
                    AudioEngine.shared.sfx("hurt")
                }
                // hull regen (explicit toggle only; off by default)
                if save.settings.hullRegen && elapsed - player.lastDamage > 6
                    && player.hull < player.maxHull {
                    player.hull = min(player.maxHull, player.hull + dt * 4.5)
                }
            } else {
                deathTimer -= dt
                player.pos += player.vel * dt
                player.pos.y -= 30 * dt * dt * 8
                if deathTimer <= 0 {
                    if freeFlight {
                        let st = stats()
                        player.hull = player.maxHull
                        player.missiles = Int(st["maxMissiles"] ?? 6)
                        player.flares = Int(st["maxFlares"] ?? 9)
                        player.dead = false; player.invuln = 2.5
                        player.gunHeat = 0; player.overheated = false
                        player.pos = SIMD3(-900, Core.safeAlt(-900, 900, 230), 900)
                        player.quat = simd_quatd(angle: -0.78, axis: SIMD3(0, 1, 0))
                        player.speed = (st["maxSpeed"] ?? 110) * 0.55
                        player.throttle = 0.62
                        showToast("Back in the air — craters remain")
                    } else {
                        endMission(win: false,
                            reason: ms?.type == "endless"
                                ? "The waves finally caught you."
                                : "Shot down over the \(mission?.biome ?? "frontier").")
                    }
                }
            }
            updateWeapons(dt, input: input)
            updateLock(dt, input: input)
            updateEnemies(dt)
            updateBullets(dt)
            updateMissiles(dt)
            updateMission(dt)
            updateDirector(dt)
            updatePickups(dt)
            updateRegionToast()
            AudioEngine.shared.engine(
                speedRatio: player.speed / max(1, stats()["maxSpeed"] ?? 110),
                boosting: player.boosting, active: !player.dead)
            autosaveT += dt
            if autosaveT > 12 { autosaveT = 0; autosaveNow() }
        }
        updateParticles(dt)
        updateWaterSim(dt)
        hudT += dt
        if hudT >= 0.05 { hudT = 0; buildHud() }  // 20Hz HUD publish
    }
}
