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

    struct WorldCfg { var biome = "forest"; var seed: Double = 42 }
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
    static func heightAt(_ x: Double, _ z: Double) -> Double { baseHeightAt(x, z) } // +deformAt stage 2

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
