import Foundation
import simd

// Stage-1 native core: 1:1 ports of v2.9 JS pure logic (see PORT_LEDGER.md).
// Golden-verified against goldens/goldens.json (tools/make_goldens.js).

enum Core {
    static let WORLD: Double = 8000
    static let BOUND_R: Double = 7200

    // JS: function rand(seed){var n=Math.imul(Math.floor(seed*8192)|0,2654435761);
    //   n^=n>>>15;n=Math.imul(n,2246822519);n^=n>>>13;return (n>>>0)/4294967296;}
    static func rand(_ seed: Double) -> Double {
        var n = Int32(truncatingIfNeeded: Int64(floor(seed * 8192)))
        n = n &* Int32(bitPattern: 2654435761)
        n ^= Int32(bitPattern: UInt32(bitPattern: n) >> 15)
        n = n &* Int32(bitPattern: 2246822519)
        n ^= Int32(bitPattern: UInt32(bitPattern: n) >> 13)
        return Double(UInt32(bitPattern: n)) / 4294967296.0
    }
    static func smoothstep(_ a: Double, _ b: Double, _ x: Double) -> Double {
        let t = max(0, min(1, (x - a) / (b - a))); return t * t * (3 - 2 * t)
    }
    static func vnoise(_ x: Double, _ z: Double) -> Double {
        let xi = floor(x), zi = floor(z), xf = x - xi, zf = z - zi
        let u = xf * xf * (3 - 2 * xf), v = zf * zf * (3 - 2 * zf)
        let a = rand(xi * 57.3 + zi * 131.7), b = rand((xi + 1) * 57.3 + zi * 131.7)
        let c = rand(xi * 57.3 + (zi + 1) * 131.7), d = rand((xi + 1) * 57.3 + (zi + 1) * 131.7)
        return a * (1 - u) * (1 - v) + b * u * (1 - v) + c * (1 - u) * v + d * u * v
    }
    static func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }

    struct Biome { let amp, water, tree, snow: Double }
    static let BIOMES: [String: Biome] = [
        "coast": .init(amp: 215, water: 13, tree: 3600, snow: 330),
        "forest": .init(amp: 305, water: 16, tree: 7800, snow: 340),
        "desert": .init(amp: 250, water: 3, tree: 950, snow: 9999),
        "frozen": .init(amp: 440, water: 18, tree: 4200, snow: 150),
        "city": .init(amp: 200, water: 12, tree: 1500, snow: 360),
    ]
    static let REGION_ORDER = ["forest", "desert", "swamp", "snow", "plains", "coast"]
    static let CITY = (x: 650.0, z: -100.0, r: 430.0)
    static let towerPos = (x: 520.0, z: -320.0)

    struct WorldCfg { var biome = "forest"; var seed: Double = 42; var time = "golden"; var weather = "clear" }
    static var worldCfg = WorldCfg()
    static func biome() -> Biome { BIOMES[worldCfg.biome] ?? BIOMES["forest"]! }
    static func homeRegion() -> String {
        ["coast": "coast", "forest": "forest", "desert": "desert",
         "frozen": "snow", "city": "city"][worldCfg.biome] ?? "forest"
    }
    static func regionWeights(_ x: Double, _ z: Double) -> [String: Double] {
        var w: [String: Double] = ["forest": 0, "desert": 0, "swamp": 0,
                                   "snow": 0, "plains": 0, "coast": 0, "city": 0]
        let hx = worldCfg.biome == "city" ? CITY.x : 0
        let hz = worldCfg.biome == "city" ? CITY.z : 0
        let d = hypot(x - hx, z - hz)
        let radial = smoothstep(1500, 2950, d)
        w[homeRegion(), default: 0] += 1 - radial
        if radial > 0 {
            let warp = (vnoise(x * 0.00034 + worldCfg.seed * 0.71,
                               z * 0.00034 + worldCfg.seed * 1.13) - 0.5) * 1.15
            let ang = atan2(z - hz, x - hx) + warp + worldCfg.seed * 0.37
            let sec = ((ang / (Double.pi * 2)).truncatingRemainder(dividingBy: 1) + 1)
                .truncatingRemainder(dividingBy: 1) * 6
            let i = Int(floor(sec)) % 6, f = sec - floor(sec)
            let a = REGION_ORDER[i], b2 = REGION_ORDER[(i + 1) % 6]
            let bt = f > 0.8 ? smoothstep(0.8, 1, f) : 0
            w[a, default: 0] += radial * (1 - bt)
            w[b2, default: 0] += radial * bt
        }
        w["radial"] = radial
        return w
    }
    static func regionAt(_ x: Double, _ z: Double) -> String {
        let w = regionWeights(x, z); var best = homeRegion(); var bw = -1.0
        for k in REGION_ORDER + ["city"] where (w[k] ?? 0) > bw { bw = w[k] ?? 0; best = k }
        return best
    }
    // 1:1 port of JS baseHeightAt (see ledger); constants unchanged.
    static func baseHeightAt(_ x: Double, _ z: Double) -> Double {
        let b = biome(), ox = worldCfg.seed * 0.173, oz = worldCfg.seed * 0.291
        let ridge = 1 - abs(2 * vnoise(x * 0.00105 + ox, z * 0.00105 + oz) - 1)
        var h = pow(ridge, 2.3) * b.amp
        h += vnoise(x * 0.0038 + ox * 2, z * 0.0038 + oz * 2) * 64
           + vnoise(x * 0.015 + ox, z * 0.015 + oz) * 13
        h += (vnoise(x * 0.00045 + oz, z * 0.00045 + ox) - 0.35) * 130
        h += (vnoise(x * 0.00016 + oz * 3, z * 0.00016 + ox * 3) - 0.48) * 210
        let riverX = sin(z * 0.00062 + worldCfg.seed) * 1500 - 500
        let rd = abs(x - riverX)
        h *= 0.14 + 0.86 * smoothstep(55, 540, rd)
        if worldCfg.biome == "coast" {
            h = h * (0.16 + 0.84 * smoothstep(-5200, -1100, x)) - 34 * smoothstep(-1100, -4600, x)
            h -= 30 * smoothstep(1800, 5600, z) * smoothstep(900, -2600, x)
        }
        if worldCfg.biome == "desert" {
            let step = 46.0, q = (h / step).rounded() * step
            h = h * 0.45 + q * 0.55
            h *= 0.1 + 0.9 * smoothstep(38, 300, rd)
        }
        if worldCfg.biome == "frozen" { h += pow(ridge, 3.2) * 170 }
        let rw = regionWeights(x, z)
        if (rw["desert"] ?? 0) > 0.01 {
            let w = rw["desert"]!, step2 = 54.0, q2 = (h / step2).rounded() * step2
            h = h * (1 - w * 0.82) + (h * 0.32 + q2 * 0.68) * (w * 0.82)
        }
        if (rw["swamp"] ?? 0) > 0.01 {
            let w = rw["swamp"]!
            let pool = b.water + 2.5 + vnoise(x * 0.0021 + 9.7, z * 0.0021 + 3.1) * 8
            h = h * (1 - w * 0.8) + pool * (w * 0.8)
        }
        if (rw["plains"] ?? 0) > 0.01 {
            let w = rw["plains"]!
            let farm = 36 + vnoise(x * 0.0015 + 4.2, z * 0.0015 + 8.8) * 38
            h = h * (1 - w * 0.74) + farm * (w * 0.74)
        }
        if (rw["snow"] ?? 0) > 0.01 { h += rw["snow"]! * (pow(ridge, 2.6) * 205 + 36) }
        if (rw["coast"] ?? 0) > 0.01 {
            let w = rw["coast"]!; h = h * (1 - w * 0.5) + (h * 0.52 - 18) * (w * 0.5)
        }
        if (rw["forest"] ?? 0) > 0.01 && worldCfg.biome != "forest" {
            h += rw["forest"]! * vnoise(x * 0.0022 + 1.3, z * 0.0022 + 6.4) * 42
        }
        let d = sqrt(x * x + z * z)
        h += smoothstep(5600, 7700, d) * 640
        if worldCfg.biome == "city" {
            let cd = hypot(x - CITY.x, z - CITY.z)
            let flat = 1 - smoothstep(CITY.r * 0.74, CITY.r * 1.3, cd)
            h = h * (1 - flat) + 27 * flat
        }
        let td = hypot(x - towerPos.x, z - towerPos.z)
        let tf = 1 - smoothstep(90, 300, td)
        h = h * (1 - tf) + max(b.water + 14, 30) * tf
        let od = hypot(x + 900, z - 900)
        let of = 1 - smoothstep(200, 560, od)
        h = h * (1 - of) + max(b.water + 10, 26) * of
        return h
    }
    static func heightAt(_ x: Double, _ z: Double) -> Double {
        heightAt(x, z, craters: craters)
    }
    /// Snapshot variant: safe on background chunk-generation queues.
    static func heightAt(_ x: Double, _ z: Double, craters cs: [Crater]) -> Double {
        var h = baseHeightAt(x, z)
        if !cs.isEmpty { h += deformAt(x, z, craters: cs) }
        return h
    }

    // Difficulty / realism (1:1 constants, golden-checked)
    static var aiScale: Double = 50
    static func aiT() -> Double { max(0, min(100, aiScale)) / 100 }
    static func diff() -> [String: Double] {
        let t = aiT()
        return ["hp": 0.5 + 0.9 * t, "dmg": 0.3 + 1.1 * t, "spread": 2.3 - 1.7 * t,
                "aggro": 0.5 + 0.9 * t, "reward": 0.6 + 0.9 * t, "react": 1.7 - 1.1 * t,
                "msl": 1.9 - 1.3 * t, "spawnInt": 26 - 18 * t]
    }
    static func freeCap() -> Int {
        let t = aiT(); let pts: [(Double, Double)] = [(0,0),(0.25,2),(0.5,4),(0.75,7),(1,10)]
        for i in 1..<pts.count where t <= pts[i].0 {
            let a = pts[i-1], b = pts[i]
            return Int((a.1 + (b.1 - a.1) * (t - a.0) / (b.0 - a.0)).rounded())
        }
        return 10
    }
    // Jet stats (1:1; golden-checked for all 6 jets)
    struct Jet { let id: String; let price, speed, agility, armor, cannon, missiles, radar: Double }
    static let JETS: [Jet] = [
        .init(id: "kestrel", price: 0, speed: 62, agility: 1.0, armor: 100, cannon: 10, missiles: 4, radar: 900),
        .init(id: "viper", price: 4200, speed: 72, agility: 1.35, armor: 75, cannon: 9, missiles: 4, radar: 950),
        .init(id: "hammer", price: 8000, speed: 56, agility: 0.78, armor: 170, cannon: 17, missiles: 6, radar: 850),
        .init(id: "spectre", price: 14000, speed: 68, agility: 1.1, armor: 95, cannon: 11, missiles: 10, radar: 1500),
        .init(id: "titan", price: 23000, speed: 66, agility: 0.85, armor: 210, cannon: 15, missiles: 12, radar: 1200),
        .init(id: "aurora", price: 38000, speed: 92, agility: 1.45, armor: 85, cannon: 13, missiles: 8, radar: 1300),
    ]
    static func stats(jet: Jet, upgrades u: [String: Int] = [:]) -> [String: Double] {
        func lv(_ k: String) -> Double { Double(max(0, min(5, u[k] ?? 0))) }
        let eng = lv("engine"), arm = lv("armor"), msl = lv("missiles")
        let can = lv("cannon"), rad = lv("radar"), fla = lv("flares")
        let t = aiT() // realism() lock/radar multipliers at auto
        let lockTimeMult = lerp(0.5, 1.55, t), radarMult = lerp(1.3, 0.72, t)
        let lockConeMult = lerp(1.5, 0.78, t)
        return ["maxSpeed": jet.speed * 1.7 * (1 + 0.08 * eng), "agility": jet.agility,
                "maxHull": (jet.armor * (1 + 0.18 * arm)).rounded(),
                "cannonDmg": jet.cannon * 1.15 * (1 + 0.22 * can), "fireRate": 12 + can * 1.4,
                "maxMissiles": jet.missiles + 2 * msl,
                "lockTime": max(0.12, 0.5 - 0.06 * msl) * lockTimeMult,
                "radar": jet.radar * 1.15 * (1 + 0.25 * rad) * radarMult,
                "lockCone": (0.85 + 0.07 * rad) * lockConeMult,
                "flares": 6 + 3 * fla, "heatCap": 1 + 0.12 * can,
                "coolRate": 1 + 0.1 * can, "boost": 2.15 + 0.08 * eng]
    }
    static func smoothDamp(cur: Double, target: Double, vel: Double,
                           lambda: Double, dt: Double) -> (v: Double, vel: Double) {
        let omega = lambda, x = omega * dt
        let exp = 1 / (1 + x + 0.48 * x * x + 0.235 * x * x * x)
        let change = cur - target
        let temp = (vel + omega * change) * dt
        return (target + (change + temp) * exp, (vel - omega * temp) * exp)
    }
}

// MARK: - Craters / deformation (1:1 JS tiers + deformAt/scorchAt)
struct Crater {
    var x: Double; var z: Double; var tier: String
    var r: Double; var depth: Double; var rim: Double; var scorch: Double
    var waterLevel: Double? = nil // set when connected flood fills it
    var fireT: Double = 0
}
extension Core {
    static var craters: [Crater] = []
    static let CRATER_TIERS: [String: (r: Double, depth: Double, rim: Double, scorch: Double)] = [
        "bullet": (24, 3.2, 0.8, 0.96), "missile": (88, 24, 7, 1),
        "drone": (132, 34, 10, 1), "plane": (185, 48, 14, 1),
        "ground": (105, 28, 8, 1), "depot": (145, 38, 11, 1),
    ]
    static let RUBBLE_COUNTS = ["bullet": 4, "missile": 30, "drone": 44,
                                "plane": 62, "ground": 34, "depot": 48]
    static func deformAt(_ x: Double, _ z: Double, craters cs: [Crater]? = nil) -> Double {
        var sum = 0.0
        for c in cs ?? craters {
            let dx = x - c.x, dz = z - c.z, d2 = dx * dx + dz * dz
            let ext = c.r * 1.75
            if d2 > ext * ext { continue }
            let t = sqrt(d2) / c.r
            if t < 1 {
                let bowl = 0.5 + 0.5 * cos(Double.pi * t)
                sum -= c.depth * pow(bowl, 0.75)
            }
            let rt = (t - 1.1) / 0.24
            sum += c.rim * exp(-rt * rt)
        }
        return sum
    }
    static func scorchAt(_ x: Double, _ z: Double, craters cs: [Crater]? = nil) -> Double {
        var m = 0.0
        for c in cs ?? craters {
            let t = hypot(x - c.x, z - c.z) / c.r
            if t < 1.45 { m = max(m, c.scorch * max(0, 1 - t / 1.45)) }
        }
        return m
    }
    @discardableResult
    static func addCrater(_ x: Double, _ z: Double, _ tier: String,
                          scale: Double = 1) -> Crater {
        let t = CRATER_TIERS[tier] ?? CRATER_TIERS["missile"]!
        let c = Crater(x: x, z: z, tier: tier, r: t.r * scale,
                       depth: t.depth * scale, rim: t.rim * scale, scorch: t.scorch)
        craters.append(c)
        if craters.count > 260 { craters.removeFirst(craters.count - 260) }
        return c
    }
    static func losBlocked(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Bool {
        for i in 1..<6 {
            let f = Double(i) / 6
            let x = a.x + (b.x - a.x) * f, y = a.y + (b.y - a.y) * f
            let z = a.z + (b.z - a.z) * f
            if heightAt(x, z) > y + 2 { return true }
        }
        return false
    }
    static func footprintGround(_ x: Double, _ z: Double, _ hw: Double,
                                _ hd: Double, _ rot: Double)
        -> (min: Double, max: Double, center: Double, slope: Double) {
        let c = cos(rot), sn = sin(rot)
        var mn = 1e9, mx = -1e9
        let pts: [(Double, Double)] = [(0,0),(hw,hd),(-hw,hd),(hw,-hd),(-hw,-hd),
                                       (hw,0),(-hw,0),(0,hd),(0,-hd)]
        for p in pts {
            let h = heightAt(x + p.0 * c - p.1 * sn, z + p.0 * sn + p.1 * c)
            mn = min(mn, h); mx = max(mx, h)
        }
        return (mn, mx, heightAt(x, z), mx - mn)
    }
    static func safeAlt(_ x: Double, _ z: Double, _ above: Double = 170) -> Double {
        max(heightAt(x, z) + above, biome().water + 150)
    }
    // Realism interpolation (1:1 JS realism(), auto settings)
    struct Realism {
        var assist, lockConeMult, lockTimeMult, radarMult, autoLevel: Double
        var stall, stallWarn, gloc: Bool
        var stallSpeed, climbBleed, turnBleed, cornerK, regen: Double
        var enemyMslSpeed, enemyMslTurn, friendlyMslTurn: Double
        var flareBreak, enemyFlare, notch, masking: Double
        var bulletDrop, spread, dmgModel, collision, wind: Double
        var mslBonus, flareBonus: Int
        var aimAssist: Double { min(1, assist) }
        var turnAuthority: Double { 1 }
        var enemyDmg: Double { 1 }
    }
    static var hullRegenSetting = false
    static func realism() -> Realism {
        let t = aiT()
        return Realism(
            assist: lerp(1.3, 0.06, t), lockConeMult: lerp(1.5, 0.78, t),
            lockTimeMult: lerp(0.5, 1.55, t), radarMult: lerp(1.3, 0.72, t),
            autoLevel: lerp(2.0, 0.3, t), stall: t > 0.55, stallWarn: t > 0.3,
            gloc: t > 0.55, stallSpeed: lerp(0.17, 0.31, t),
            climbBleed: lerp(3, 27, t), turnBleed: lerp(0, 16, t),
            cornerK: lerp(0, 0.55, t),
            regen: !hullRegenSetting ? 0 : (t >= 0.75 ? 0 : lerp(5.2, 0.7, min(1, t / 0.75))),
            enemyMslSpeed: lerp(205, 325, t), enemyMslTurn: lerp(1.15, 2.7, t),
            friendlyMslTurn: lerp(3.9, 2.9, t), flareBreak: lerp(0.98, 0.55, t),
            enemyFlare: lerp(0, 0.85, t), notch: lerp(0, 1, t), masking: t,
            bulletDrop: lerp(0, 30, t), spread: lerp(0.0012, 0.006, t),
            dmgModel: t, collision: lerp(0.22, 1.7, t), wind: lerp(0, 7, t),
            mslBonus: Int(lerp(4, 0, t).rounded()),
            flareBonus: Int(lerp(6, 0, t).rounded()))
    }
    // Palette (exact JS hex)
    static func hex(_ v: Int) -> SIMD3<Float> {
        SIMD3(Float((v >> 16) & 255) / 255, Float((v >> 8) & 255) / 255,
              Float(v & 255) / 255)
    }
    struct RegionCol { var name: String; var grass, dry, rock, sand, fog: Int
        var deep, shallow: Int; var density: Double; var treeCol: [Int] }
    static let REGIONS: [String: RegionCol] = [
        "forest": .init(name: "Pine Forest", grass: 0x3f7d38, dry: 0x7d9a52, rock: 0x6e6257, sand: 0xa99a72, fog: 0xc4d6c2, deep: 0x174f66, shallow: 0x3f8fae, density: 1.7, treeCol: [0x1f5529, 0x2f6b32, 0x47803c]),
        "desert": .init(name: "Red Desert", grass: 0xc49a5e, dry: 0xdcb274, rock: 0xa5633f, sand: 0xe6c184, fog: 0xe3cda4, deep: 0x1a6a7a, shallow: 0x4fb3a8, density: 0.22, treeCol: [0x5f7d3a, 0x74904a, 0x4c6b34]),
        "swamp": .init(name: "Murkwater Swamp", grass: 0x4a6b3a, dry: 0x6b7d44, rock: 0x5c5648, sand: 0x8a7d5c, fog: 0xaebfa0, deep: 0x2c4a34, shallow: 0x5d7d52, density: 0.85, treeCol: [0x3d5c34, 0x556b3a, 0x6b7d4a]),
        "snow": .init(name: "Snow Peaks", grass: 0x8fa8a0, dry: 0xc2d2cc, rock: 0x646c76, sand: 0xe4edf2, fog: 0xd6e2ec, deep: 0x2a5a78, shallow: 0x9fc8dc, density: 0.55, treeCol: [0x2c5548, 0x3d6b58, 0x7fa393]),
        "plains": .init(name: "Farmland Plains", grass: 0x6fa344, dry: 0xc2b264, rock: 0x7d7264, sand: 0xcbb27e, fog: 0xd2dcbc, deep: 0x1a5a74, shallow: 0x4598b4, density: 0.42, treeCol: [0x3d7d34, 0x5c9440, 0x86b354]),
        "coast": .init(name: "Coast & Lakes", grass: 0x5f9a4a, dry: 0xa8b06a, rock: 0x7d7268, sand: 0xdcc48e, fog: 0xc7d8ea, deep: 0x14506e, shallow: 0x3d93b8, density: 0.9, treeCol: [0x2f6b35, 0x4a8a3d, 0x6aa84f]),
        "city": .init(name: "Meridian City", grass: 0x5d8f4c, dry: 0x9aa75e, rock: 0x7d7166, sand: 0xb8a678, fog: 0xc9d2dc, deep: 0x1a5474, shallow: 0x4390b4, density: 0.5, treeCol: [0x356b35, 0x4a8a3d, 0x6aa84f]),
    ]
    struct TimeOfDay { var elev, azim: Double; var sun: Int; var sunI, hemi: Double
        var top, mid, hor, fog: Int; var exp: Double }
    static let TIMES_OF_DAY: [String: TimeOfDay] = [
        "dawn": .init(elev: 0.16, azim: -2.25, sun: 0xffb37a, sunI: 2.2, hemi: 0.95, top: 0x35507e, mid: 0x8fa8c8, hor: 0xffc08a, fog: 0xd9c2ae, exp: 1.05),
        "day": .init(elev: 0.72, azim: -0.9, sun: 0xfff1d6, sunI: 3.0, hemi: 1.35, top: 0x2a63b0, mid: 0x7fb0dd, hor: 0xdcecf5, fog: 0xc7d8ea, exp: 1.1),
        "golden": .init(elev: 0.34, azim: -2.45, sun: 0xffdfae, sunI: 2.8, hemi: 1.2, top: 0x33548c, mid: 0x93b4d8, hor: 0xffd9a0, fog: 0xd8cdb4, exp: 1.14),
        "dusk": .init(elev: 0.1, azim: 2.5, sun: 0xff9d6e, sunI: 1.9, hemi: 0.8, top: 0x1e2c52, mid: 0x5a6a96, hor: 0xffab7a, fog: 0x9a8aa4, exp: 1.02),
    ]
    static func timeOfDay() -> TimeOfDay { TIMES_OF_DAY[worldCfg.time] ?? TIMES_OF_DAY["day"]! }
    static func sunDirection() -> SIMD3<Double> {
        let t = timeOfDay()
        return simd_normalize(SIMD3(cos(t.elev) * sin(t.azim), sin(t.elev),
                                    cos(t.elev) * cos(t.azim)))
    }
}
extension Core {
    struct BiomeCol { var grass, dry, rock, sand, deep, shallow: Int; var treeCol: [Int] }
    static let BIOME_COLS: [String: BiomeCol] = [
        "coast": .init(grass: 0x5f9a4a, dry: 0xa8b06a, rock: 0x7d7268, sand: 0xd6c28e, deep: 0x14506e, shallow: 0x3d93b8, treeCol: [0x2f6b35, 0x4a8a3d, 0x6aa84f]),
        "forest": .init(grass: 0x4c8440, dry: 0x8fa75c, rock: 0x74685c, sand: 0xb8a678, deep: 0x174f66, shallow: 0x3f8fae, treeCol: [0x245c2e, 0x356b35, 0x4d7d3a]),
        "desert": .init(grass: 0xb59a5e, dry: 0xd0aa6a, rock: 0xa06a48, sand: 0xe0bc82, deep: 0x1a6a7a, shallow: 0x4fb3a8, treeCol: [0x6a7d3a, 0x7d8a42, 0x5c7038]),
        "frozen": .init(grass: 0x7d968a, dry: 0xaebfb4, rock: 0x6a7078, sand: 0xdfe8ec, deep: 0x2a5a78, shallow: 0x9fc8dc, treeCol: [0x2c5548, 0x3d6b58, 0x8fb3a4]),
        "city": .init(grass: 0x5d8f4c, dry: 0x9aa75e, rock: 0x7d7166, sand: 0xb8a678, deep: 0x1a5474, shallow: 0x4390b4, treeCol: [0x356b35, 0x4a8a3d, 0x6aa84f]),
    ]
    static func biomeCol() -> BiomeCol { BIOME_COLS[worldCfg.biome] ?? BIOME_COLS["forest"]! }
    static func mix(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ t: Double) -> SIMD3<Float> {
        a + (b - a) * Float(max(0, min(1, t)))
    }
    // 1:1 port of JS terrainColorAt (fields palette approximated from region)
    static func terrainColorAt(_ x: Double, _ z: Double, _ h: Double,
                               _ slope: Double, craters cs: [Crater]? = nil) -> SIMD3<Float> {
        let b = biome(), bc = biomeCol()
        let moist = vnoise(x * 0.0016 + worldCfg.seed, z * 0.0016 + worldCfg.seed * 2)
        var c = mix(hex(bc.grass), hex(bc.dry), max(0, min(1, 1 - moist * 1.5)))
        if worldCfg.biome == "desert" { c = mix(hex(bc.sand), hex(bc.rock), moist * 0.55) }
        let rw = regionWeights(x, z), home = homeRegion()
        for (k, rc) in REGIONS {
            let w = rw[k] ?? 0
            if w < 0.02 || k == home { continue }
            var t2 = mix(hex(rc.grass), hex(rc.dry), max(0, min(1, 1 - moist * 1.5)))
            if k == "desert" { t2 = mix(hex(rc.sand), hex(rc.rock), moist * 0.6) }
            if k == "swamp" { t2 = mix(t2, hex(rc.sand), smoothstep(b.water + 16, b.water + 2, h) * 0.55) }
            if k == "plains" && slope < 16 && h > b.water + 6 {
                let cell = rand(floor(x / 300) * 17.3 + floor(z / 300) * 29.7 + worldCfg.seed)
                let fields = [0x7fae4a, 0xc2b264, 0x5c9440, 0xa8b06a, 0x8a6f4d, 0x6fa344]
                t2 = mix(hex(fields[Int(cell * 6) % 6]), hex(rc.grass), 0.3)
            }
            c = mix(c, t2, min(0.94, w * 1.05))
        }
        if h < b.water + 7 { c = mix(c, hex(bc.sand), smoothstep(b.water + 7, b.water + 2, h) * 0.8) }
        if h < b.water - 1 { c = mix(c, hex(0x3d4a3a), smoothstep(b.water - 1, b.water - 18, h) * 0.88) }
        let rockAmt = smoothstep(13, 40, slope)
        c = mix(c, hex(bc.rock), rockAmt)
        c = mix(c, hex(bc.rock), smoothstep(b.amp * 0.62, b.amp * 1.05, h) * 0.7)
        if rockAmt > 0.25 { c *= Float(0.9 + 0.1 * sin(h * 0.3 + moist * 5)) }
        let snowLine = b.snow - (rw["snow"] ?? 0) * 200
        c = mix(c, hex(0xf4f7fa),
                smoothstep(snowLine, snowLine + 110, h) * (1 - smoothstep(26, 54, slope)))
        let sc = scorchAt(x, z, craters: cs)
        if sc > 0 { c = mix(c, hex(0x3a2c20), sc * 0.85) }
        c *= Float(0.92 + vnoise(x * 0.05, z * 0.05) * 0.16)
        return c
    }
}
