import Foundation
import simd

// 1:1 port of JS updatePlayer flight math + v2.9.4 adaptive quality.
struct InputState {
    var pitch: Double = 0
    var roll: Double = 0
    var lookX: Double = 0
    var lookY: Double = 0
    var boost = false
    var brake = false
    var fire = false
    var focusAim = false
    var lookBack = false
    var throttle: Double = 0.62
    var padActive = false
    var touchActive = false
    // Edge-triggered (set by ContentView coordinator, consumed by Game.step)
    var missilePressed = false
    var flarePressed = false
    var targetPressed = false
    var cameraPressed = false
    var pausePressed = false
}
final class Player {
    var pos = SIMD3<Double>(-900, 320, 900)
    var quat = simd_quatd(ix: 0, iy: 0, iz: 0, r: 1)
    var speed: Double = 80
    var throttle: Double = 0.8
    var hull: Double = 100, maxHull: Double = 100
    var missiles: Int = 4, flares: Int = 6
    var overheated = false, stall = false
    var gunSide: Double = 1, mslSide: Double = 1
    var fireCd: Double = 0, mslCd: Double = 0, flareCd: Double = 0
    var invuln: Double = 0, dead = false
    var sPitch: Double = 0, sPitchV: Double = 0, sRoll: Double = 0, sRollV: Double = 0
    var stallT: Double = 0, stallingNow = false, stallWarn = false
    var gunHeat: Double = 0, gunOverheated = false, gunCoolDelay: Double = 0
    var lastDamage: Double = -99, scrapeCd: Double = 0
    var gTime: Double = 0, glocT: Double = 0, gVig: Double = 0, redVig: Double = 0
    var trailT: Double = 0, smokeT: Double = 0
    var combinedPitch: Double = 0, combinedRoll: Double = 0
    var repairHintShown = false, baseRepairToastAt: Double = -99
    var span: Double = 5.15
    var boosting = false
    func fwd() -> SIMD3<Double> { quat.act(SIMD3(0, 0, -1)) }
    var vel: SIMD3<Double> { fwd() * speed }
    func right() -> SIMD3<Double> { quat.act(SIMD3(1, 0, 0)) }

    // Returns scrape impact speed if terrain contact this tick, else 0.
    @discardableResult
    func update(dt: Double, input: InputState, maxSpeed: Double,
                agility: Double, boostMul: Double, autoLevelOn: Bool,
                buildingFloor: Double = -1e9) -> Double {
        let rz = Core.realism()
        let dmgFrac = maxHull > 0 ? 1 - hull / maxHull : 0
        if invuln > 0 { invuln -= dt }
        var pitch = max(-1, min(1, input.pitch))
        var roll = max(-1, min(1, input.roll))
        combinedPitch = pitch; combinedRoll = roll
        pitch = (pitch < 0 ? -1 : 1) * pow(abs(pitch), 1.1)
        roll = (roll < 0 ? -1 : 1) * pow(abs(roll), 1.05)
        var authority = max(0.6, min(1.12, 0.6 + speed / maxSpeed * 0.55))
        authority *= 1 - rz.cornerK * abs(speed / maxSpeed - 0.62)
        authority *= 1 - rz.dmgModel * 0.42 * dmgFrac
        if glocT > 0 { glocT -= dt; pitch *= 0.22; roll *= 0.22 }
        let stallAbs = maxSpeed * rz.stallSpeed
        let stalling = speed < stallAbs
        stallWarn = rz.stallWarn && stalling && !dead
        stallingNow = false
        if stalling && !rz.stall {
            pitch = min(pitch, 0.12); authority *= 0.8; stallT = 0
        } else if stalling && rz.stall {
            authority *= 0.45
            if pitch > 0.18 { stallingNow = true; stallT += dt }
        }
        if speed > stallAbs * 1.18 { stallT = 0 }
        let sp = Core.smoothDamp(cur: sPitch, target: pitch, vel: sPitchV, lambda: 8.5, dt: dt)
        sPitch = sp.v; sPitchV = sp.vel
        let sr = Core.smoothDamp(cur: sRoll, target: roll, vel: sRollV, lambda: 7.5, dt: dt)
        sRoll = sr.v; sRollV = sr.vel
        let gCap = 1.75 - max(0, speed / maxSpeed - 1) * 0.45
        var pitchRate = max(-gCap, min(gCap, sPitch * 1.5 * agility * authority))
        if stallingNow { pitchRate -= 0.85 * (1 - speed / max(1, stallAbs)) }
        let gLoad = 1 + pitchRate * speed / 26
        if rz.gloc && !dead {
            if gLoad > 5.4 { gTime += dt } else { gTime = max(0, gTime - dt * 1.6) }
            gVig = max(0, min(1, (gTime - 0.55) / 1.7))
            if gTime > 2.7 { gTime = 0; glocT = 1.15; gVig = 1 }
        } else { gTime = 0; gVig = 0; redVig = 0 }
        quat = quat * simd_quatd(angle: pitchRate * dt, axis: SIMD3(1, 0, 0))
        let spin = (stallingNow && stallT > 1.25) ? 1.5 : 0.0
        quat = quat * simd_quatd(angle: (-sRoll * 2.35 * agility * authority + spin) * dt,
                                 axis: SIMD3(0, 0, 1))
        let r = right()
        let yawRate = r.y * 1.3 * agility * authority
        quat = simd_quatd(angle: yawRate * dt, axis: SIMD3(0, 1, 0)) * quat
        if autoLevelOn && abs(roll) < 0.09 && abs(sRoll) < 0.35 {
            quat = quat * simd_quatd(angle: -r.y * rz.autoLevel * dt, axis: SIMD3(0, 0, 1))
        }
        quat = simd_normalize(quat)
        if flareCd > 0 { flareCd -= dt }
        boosting = input.boost && !input.brake
        var targetSpeed = maxSpeed * throttle * (boosting ? boostMul : 1)
        targetSpeed *= 1 - rz.dmgModel * 0.34 * dmgFrac
        if input.brake { targetSpeed = maxSpeed * 0.34 }
        if throttle < 0.25 { targetSpeed = max(targetSpeed, maxSpeed * 0.26) }
        let accel = input.brake ? 65.0 : boosting ? 58.0 : 36.0
        speed += (targetSpeed - speed) * min(1, accel / max(30, speed) * dt * 2.6)
        let f = fwd()
        speed -= f.y * rz.climbBleed * dt
        speed -= rz.turnBleed * abs(sRoll) * abs(pitchRate) * (boosting ? 0.3 : 1) * dt
        speed = max(maxSpeed * 0.17, min(maxSpeed * boostMul * 1.12, speed))
        pos += f * speed * dt
        if pos.y > 1150 { pos.y = 1150 }
        let rr = hypot(pos.x, pos.z)
        if rr > Core.BOUND_R { pos.x *= Core.BOUND_R / rr; pos.z *= Core.BOUND_R / rr }
        let floorY = max(Core.heightAt(pos.x, pos.z) + 3.2, buildingFloor)
        if pos.y < floorY {
            let impact = speed
            pos.y = floorY
            if fwd().y < 0.25 {
                quat = simd_normalize(quat * simd_quatd(angle: 0.5, axis: SIMD3(1, 0, 0)))
            }
            speed = max(maxSpeed * 0.42, speed * 0.72)
            stall = stallWarn
            return impact
        }
        stall = stallWarn
        return 0
    }
}

// v2.9.4 device tiers + silent adaptive quality (web index.html ~4585-4845).
// Three tiers set budgets; SET.quality is a ceiling/floor modifier on top;
// autoScale (0.4..1) is the fast lever that sheds resolution first, then
// tree density and shadows, and recovers slowly with hysteresis. There is
// no performance pop-up any more — quality adapts silently.
final class Governor {
    var nativeHz: Double
    // Mirrored from Settings by Renderer each frame.
    var quality = "auto"
    var deviceTier = "auto"
    var fpsCap = "auto"
    private var frameTimes: [Double] = []
    private var sinceSort = 0
    var onePercentLow: Double = 0
    var fps: Double = 0
    var frameMs: Double = 0
    var frameMsEMA: Double = 16.7
    var autoScale: Double = 0.92
    private var fpsT: Double = 0, headroomT: Double = 0, demoteT: Double = 0
    private var tierDemotion = 0
    init(nativeHz: Double = 120) { self.nativeHz = max(30, nativeHz) }

    // Native app targets iPhone 11 / iOS 26 floor: 6-core A13+ hardware and
    // ProMotion displays map to "pro"; adaptive quality scales down live.
    var detectedTier: String {
        (nativeHz >= 100 || ProcessInfo.processInfo.processorCount >= 6)
            ? "pro" : "mid"
    }
    var tier: String {
        let base = deviceTier != "auto" ? deviceTier : detectedTier
        if deviceTier == "auto" && tierDemotion > 0 {
            let order = ["iphone7", "mid", "pro"]
            let i = max(0, (order.firstIndex(of: base) ?? 1) - tierDemotion)
            return order[i]
        }
        return base
    }
    var targetFps: Double {
        var t = nativeHz
        if tier == "iphone7" { t = min(t, 30) }
        if fpsCap != "auto", let cap = Double(fpsCap) { t = min(t, cap) }
        return max(24, t)
    }
    // Tier budgets (DEVICE_TIERS).
    var nearR: Double { tier == "pro" ? 2050 : tier == "iphone7" ? 1250 : 1700 }
    var midR: Double { tier == "pro" ? 3650 : tier == "iphone7" ? 2150 : 3000 }
    var nearSeg: Int { tier == "pro" ? 48 : tier == "iphone7" ? 32 : 40 }
    var midSeg: Int { tier == "pro" ? 14 : tier == "iphone7" ? 10 : 12 }
    var jobBudgetMs: Double { tier == "pro" ? 2.2 : tier == "iphone7" ? 1.0 : 1.6 }
    private var prCap: Double {
        var p = tier == "pro" ? 2.0 : tier == "iphone7" ? 1.0 : 1.6
        if quality == "high" { p = min(2.6, p * 1.3) }
        else if quality == "medium" { p *= 0.85 }
        else if quality == "low" { p *= 0.62 }
        return p
    }
    private var trees: Double {
        var t = tier == "pro" ? 0.85 : tier == "iphone7" ? 0.3 : 0.55
        if quality == "high" { t = min(1, t * 1.18) }
        else if quality == "medium" { t *= 0.8 }
        else if quality == "low" { t *= 0.55 }
        if autoScale < 0.8 { t *= 0.78 }
        if autoScale < 0.62 { t *= 0.7 }
        return t
    }
    private var shadowCap: Double {
        var s: Double = tier == "pro" ? 1536 : tier == "iphone7" ? 0 : 1024
        if quality == "high" { s = max(s, 1536) }
        else if quality == "low" { s = s > 1024 ? 1024 : 0 }
        if autoScale < 0.5 { s = 0 }
        return s
    }
    var shadowOn: Bool { shadowCap > 0 }
    var shadowBox: Double {
        tier == "pro" ? 760 : tier == "iphone7" ? 0 : 600
    }
    var treeScale: Double { trees }
    var cloudCount: Int {
        tier == "pro" ? 96 : tier == "iphone7" ? 36 : 64
    }
    var qualityReduced: Bool { autoScale < 0.62 || trees < 0.45 }
    // Resolution / particles / streaming derived from adaptive scale.
    var resScale: Double {
        let cap = min(1.0, max(0.5, prCap * autoScale / 2.0))
        return max(0.4, min(1.0, cap))
    }
    var particleScale: Double {
        autoScale >= 0.8 ? 1.0 : autoScale >= 0.62 ? 0.7 : 0.45
    }
    var low1: Double { onePercentLow }
    var refresh: Double { nativeHz }
    var capReason: String { "" }
    var tierName: String {
        tier == "pro" ? "Pro 120Hz" : tier == "iphone7" ? "iPhone 7 class" : "Mid"
    }
    var stateText: String { "auto \(Int((autoScale * 100).rounded()))%" }

    static func dynResStep(scale: Double, frameMs: Double,
                           targetFps: Double) -> Double {
        let targetMs = 1000 / max(1, targetFps)
        if frameMs > targetMs * 1.3 { return max(0.4, scale - 0.12) }
        if frameMs > targetMs * 1.08 { return max(0.4, scale - 0.06) }
        if frameMs < targetMs * 0.72 { return min(1, scale + 0.025) }
        return scale
    }
    func record(frameMs ms: Double, flying: Bool) {
        frameMs = frameMs == 0 ? ms : frameMs * 0.9 + ms * 0.1
        // 1% low sampling (diagnostic only — silent adaptive quality decides).
        guard flying else { return }
        frameTimes.append(ms)
        if frameTimes.count > 600 { frameTimes.removeFirst(frameTimes.count - 600) }
        if frameTimes.count >= 300 {
            sinceSort += 1
            if sinceSort >= 30 {
                sinceSort = 0
                let sorted = frameTimes.sorted()
                let p99 = sorted[min(sorted.count - 1,
                                     Int(Double(sorted.count) * 0.99))]
                onePercentLow = 1000 / max(p99, 0.01)
            }
        }
        // adaptiveQuality(dt, rawDt)
        let clamped = min(100, max(1, ms))
        frameMsEMA = frameMsEMA * 0.84 + clamped * 0.16
        fps = 1000 / max(1, frameMsEMA)
        fpsT += max(0.001, ms / 1000)
        if fpsT < 0.16 { return }
        fpsT = 0
        let target = targetFps
        let targetMs = 1000 / target
        var next = Governor.dynResStep(scale: autoScale, frameMs: frameMsEMA,
                                       targetFps: target)
        if next > autoScale {
            headroomT += 0.16
            if headroomT < 1.2 { next = autoScale }
        } else { headroomT = 0 }
        next = (next * 50).rounded() / 50
        if abs(next - autoScale) >= 0.02 { autoScale = next }
        if deviceTier == "auto" && autoScale <= 0.45
            && frameMsEMA > targetMs * 1.5 {
            demoteT += 0.16
            if demoteT > 8 && tierDemotion < 2 {
                demoteT = 0; tierDemotion += 1; autoScale = 0.85
            }
        } else { demoteT = 0 }
    }
}
