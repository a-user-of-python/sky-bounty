import Foundation
import simd

// 1:1 port of JS updatePlayer flight math (stage-1 subset: input shaping,
// authority, stall, pitch/roll/yaw, speed/energy, bounds, ground floor).
// Combat hooks (playerFire, damage, trails) land stage 2 per ledger.
struct InputState {
    var pitch: Double = 0, roll: Double = 0
    var boost = false, brake = false
    var throttle: Double = 0.72
}
final class Player {
    var pos = SIMD3<Double>(-900, 320, 900)
    var quat = simd_quatd(ix: 0, iy: 0, iz: 0, r: 1)
    var speed: Double = 80
    var sPitch: Double = 0, sPitchV: Double = 0, sRoll: Double = 0, sRollV: Double = 0
    var stallT: Double = 0
    func update(dt: Double, input: InputState) {
        let st = Core.stats(jet: Core.JETS[0])
        let maxSpeed = st["maxSpeed"]!, agility = st["agility"]!, boostMul = st["boost"]!
        let t = Core.aiT()
        // realism() subset, auto settings (constants 1:1)
        let autoLevel = Core.lerp(2.0, 0.3, t)
        let stall = t > 0.55, stallSpeed = Core.lerp(0.17, 0.31, t)
        let climbBleed = Core.lerp(3, 27, t), turnBleed = Core.lerp(0, 16, t)
        let cornerK = Core.lerp(0, 0.55, t)

        var pitch = max(-1, min(1, input.pitch * 0.88))
        var roll = max(-1, min(1, input.roll * 0.88))
        pitch = (pitch < 0 ? -1 : 1) * pow(abs(pitch), 1.1)
        roll = (roll < 0 ? -1 : 1) * pow(abs(roll), 1.05)
        var authority = max(0.6, min(1.12, 0.6 + speed / maxSpeed * 0.55))
        authority *= 1 - cornerK * abs(speed / maxSpeed - 0.62)
        let stallAbs = maxSpeed * stallSpeed
        let stalling = speed < stallAbs
        var stallingNow = false
        if stalling && !stall { pitch = min(pitch, 0.12); authority *= 0.8; stallT = 0 }
        else if stalling && stall {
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
        quat = quat * simd_quatd(angle: pitchRate * dt, axis: SIMD3(1, 0, 0))
        let spin = (stallingNow && stallT > 1.25) ? 1.5 : 0.0
        quat = quat * simd_quatd(angle: (-sRoll * 2.35 * agility * authority + spin) * dt,
                                 axis: SIMD3(0, 0, 1))
        let right = quat.act(SIMD3<Double>(1, 0, 0))
        let yawRate = right.y * 1.3 * agility * authority
        quat = simd_quatd(angle: yawRate * dt, axis: SIMD3(0, 1, 0)) * quat
        if abs(roll) < 0.09 && abs(sRoll) < 0.35 {
            quat = quat * simd_quatd(angle: -right.y * autoLevel * dt, axis: SIMD3(0, 0, 1))
        }
        quat = simd_normalize(quat)
        let boosting = input.boost && !input.brake
        var targetSpeed = maxSpeed * input.throttle * (boosting ? boostMul : 1)
        if input.brake { targetSpeed = maxSpeed * 0.34 }
        if input.throttle < 0.25 { targetSpeed = max(targetSpeed, maxSpeed * 0.26) }
        let accel = input.brake ? 65.0 : boosting ? 58.0 : 36.0
        speed += (targetSpeed - speed) * min(1, accel / max(30, speed) * dt * 2.6)
        let fwd = quat.act(SIMD3<Double>(0, 0, -1))
        speed -= fwd.y * climbBleed * dt
        speed -= turnBleed * abs(sRoll) * abs(pitchRate) * (boosting ? 0.3 : 1) * dt
        speed = max(maxSpeed * 0.17, min(maxSpeed * boostMul * 1.12, speed))
        pos += fwd * speed * dt
        if pos.y > 1150 { pos.y = 1150 }
        let rr = hypot(pos.x, pos.z)
        if rr > Core.BOUND_R { pos.x *= Core.BOUND_R / rr; pos.z *= Core.BOUND_R / rr }
        let floorY = Core.heightAt(pos.x, pos.z) + 3.2
        if pos.y < floorY {
            pos.y = floorY
            if fwd.y < 0.25 {
                quat = simd_normalize(quat * simd_quatd(angle: 0.5, axis: SIMD3(1, 0, 0)))
            }
            speed = max(maxSpeed * 0.42, speed * 0.72)
        }
    }
}

// Performance governor: the 70% 1%-low rule, carried from v2.9 web.
final class Governor {
    let nativeHz: Double
    private var frameTimes: [Double] = []
    var dismissed = false
    var needsMenu = false
    init(nativeHz: Double) { self.nativeHz = nativeHz }
    func record(frameMs: Double, flying: Bool) {
        guard flying, !dismissed else { return }
        frameTimes.append(frameMs)
        if frameTimes.count > 600 { frameTimes.removeFirst(frameTimes.count - 600) }
        guard frameTimes.count >= 300 else { return }
        let sorted = frameTimes.sorted()
        let p99ms = sorted[Int(Double(sorted.count) * 0.99)]
        let onePercentLowFps = 1000.0 / max(p99ms, 0.01)
        if onePercentLowFps <= nativeHz * 0.70 { needsMenu = true }
    }
    // Auto-tune steps (device profile applied by renderer): resolution,
    // shadows, particles, streaming radius, water cells, vegetation.
    var tuneStep = 0
    func autoTune() { tuneStep = min(3, tuneStep + 1); needsMenu = false; frameTimes.removeAll() }
}
