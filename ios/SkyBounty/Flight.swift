import Foundation
import simd

// 1:1 port of JS updatePlayer flight math + governor 70% rule.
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

// Performance governor: 70% 1%-low rule (70% rule), auto-tune ladder.
final class Governor {
    var nativeHz: Double
    private var frameTimes: [Double] = []
    var dismissed = false
    var needsMenu = false
    var tuneStep = 0
    private var sinceSort = 0
    var onePercentLow: Double = 0
    var fps: Double = 0
    var frameMs: Double = 0
    init(nativeHz: Double = 120) { self.nativeHz = max(30, nativeHz) }
    func record(frameMs ms: Double, flying: Bool) {
        frameMs = frameMs == 0 ? ms : frameMs * 0.9 + ms * 0.1
        fps = 1000 / max(frameMs, 0.01)
        guard flying, !dismissed else { return }
        frameTimes.append(ms)
        if frameTimes.count > 600 { frameTimes.removeFirst(frameTimes.count - 600) }
        guard frameTimes.count >= 300 else { return }
        sinceSort += 1
        guard sinceSort >= 30 else { return }  // 1% low at 4Hz, not per frame
        sinceSort = 0
        let sorted = frameTimes.sorted()
        let p99 = sorted[min(sorted.count - 1, Int(Double(sorted.count) * 0.99))]
        onePercentLow = 1000 / max(p99, 0.01)
        if onePercentLow <= nativeHz * 0.70 { needsMenu = true }
    }
    func autoTune() {
        tuneStep = min(3, tuneStep + 1); needsMenu = false; frameTimes.removeAll()
    }
    func dismiss() { dismissed = true; needsMenu = false }
    // Quality scale from tune step: resolution/particles/streaming.
    var resScale: Double { [0.85, 0.75, 0.62, 0.5][tuneStep] }
    var particleScale: Double { [1.0, 0.7, 0.45, 0.3][tuneStep] }
    var low1: Double { onePercentLow }
    var refresh: Double { nativeHz }
    var capReason: String {
        tuneStep > 0 ? "auto-tuned step \(tuneStep) · res \(Int(resScale * 100))%" : ""
    }
    var tierName: String {
        nativeHz >= 100 ? "flagship 120" : nativeHz >= 80 ? "pro 90" : "standard 60"
    }
    var stateText: String {
        dismissed ? "dismissed" : needsMenu ? "below 70% — menu pending"
            : tuneStep > 0 ? "step \(tuneStep)" : "watching"
    }
}
