import MetalKit
import simd
import UIKit

// Sky Bounty native Metal renderer. Visual parity targets (web v2.9.1):
// sky gradient + sun + cirrus + haze, ACES tone mapping, hemisphere + sun
// + rim lighting, fog, region terrain colors, fresnel water, procedural
// jet/drone/building/tree models, render order sky -> opaque -> water ->
// transparent FX (water never draws over particles).
struct Uniforms {
    var vp: simd_float4x4
    var shadowVP: simd_float4x4
    var invVP: simd_float4x4
    var camPos: SIMD3<Float>; var time: Float
    var sunDir: SIMD3<Float>; var exposure: Float
    var sunColor: SIMD3<Float>; var fogNear: Float
    var fogColor: SIMD3<Float>; var fogFar: Float
    var hemiSky: SIMD3<Float>; var shadowOn: Float
    var hemiGround: SIMD3<Float>; var waterY: Float
    var skyTop: SIMD3<Float>; var skyMidA: Float
    var skyMid: SIMD3<Float>; var skyHorA: Float
    var skyHor: SIMD3<Float>; var haze: Float
    var deepCol: SIMD3<Float>; var shallowColA: Float
    var shallowCol: SIMD3<Float>; var pad: Float
}
struct Instance {
    var model: simd_float4x4
    var color: SIMD3<Float>
    var kind: Float  // 0 plain, 1 building windows, 2 water disc, 3 blob shadow
}
struct ParticleInst {
    var pos: SIMD3<Float>; var size: Float
    var color: SIMD4<Float>
}

let shaderSource = """
#include <metal_stdlib>
using namespace metal;
struct Uniforms {
    float4x4 vp; float4x4 shadowVP; float4x4 invVP;
    float3 camPos; float time;
    float3 sunDir; float exposure;
    float3 sunColor; float fogNear;
    float3 fogColor; float fogFar;
    float3 hemiSky; float shadowOn;
    float3 hemiGround; float waterY;
    float3 skyTop; float skyMidA;
    float3 skyMid; float skyHorA;
    float3 skyHor; float haze;
    float3 deepCol; float shallowColA;
    float3 shallowCol; float pad;
};
struct VIn { float3 pos [[attribute(0)]]; float3 nrm [[attribute(1)]];
             float3 col [[attribute(2)]]; };
struct VOut { float4 clip [[position]]; float3 world; float3 nrm;
              float3 col; float3 local; float kind; float4 shadowPos; };
struct Instance { float4x4 model; float3 color; float kind; };
float3 aces(float3 x) {
    return clamp((x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14),
                 0.0, 1.0);
}
float3 finish(float3 lin, float3 world, constant Uniforms &u) {
    float d = length(world - u.camPos);
    float f = smoothstep(u.fogNear, u.fogFar, d);
    float3 fogLin = pow(u.fogColor, float3(2.2));
    lin = mix(lin, fogLin * 1.15, f);
    return pow(aces(lin * u.exposure), float3(1.0 / 2.2));
}
vertex VOut v_main(VIn in [[stage_in]], constant Uniforms &u [[buffer(1)]]) {
    VOut o;
    o.world = in.pos; o.local = in.pos; o.nrm = in.nrm; o.col = in.col;
    o.kind = 0;
    o.clip = u.vp * float4(in.pos, 1);
    o.shadowPos = u.shadowVP * float4(in.pos, 1);
    return o;
}
vertex VOut v_inst(VIn in [[stage_in]], constant Uniforms &u [[buffer(1)]],
                   const device Instance *inst [[buffer(2)]],
                   uint iid [[instance_id]]) {
    Instance it = inst[iid];
    float4 w = it.model * float4(in.pos, 1);
    VOut o;
    o.world = w.xyz; o.local = in.pos;
    o.nrm = normalize((it.model * float4(in.nrm, 0)).xyz);
    o.col = in.col * it.color; o.kind = it.kind;
    o.clip = u.vp * w;
    o.shadowPos = u.shadowVP * w;
    return o;
}
float shadowFactor(VOut in, constant Uniforms &u, depth2d<float> smap,
                   sampler ss) {
    if (u.shadowOn < 0.5) return 1.0;
    float3 p = in.shadowPos.xyz / in.shadowPos.w;
    if (p.x < -1 || p.x > 1 || p.y < -1 || p.y > 1 || p.z > 1) return 1.0;
    float2 uv = float2(p.x * 0.5 + 0.5, 0.5 - p.y * 0.5);
    float bias = 0.0018;
    float2 o = 0.75 / 1536.0;
    float s = (smap.sample(ss, uv + float2(-o.x, -o.y)) < p.z - bias ? 0.45 : 1.0)
            + (smap.sample(ss, uv + float2( o.x, -o.y)) < p.z - bias ? 0.45 : 1.0)
            + (smap.sample(ss, uv + float2(-o.x,  o.y)) < p.z - bias ? 0.45 : 1.0)
            + (smap.sample(ss, uv + float2( o.x,  o.y)) < p.z - bias ? 0.45 : 1.0);
    return s * 0.25;
}
fragment float4 f_main(VOut in [[stage_in]], constant Uniforms &u [[buffer(1)]],
                       depth2d<float> smap [[texture(0)]],
                       sampler ss [[sampler(0)]]) {
    float3 albedo = pow(max(in.col, 0.0), float3(2.2));
    if (in.kind > 0.5 && in.kind < 1.5) {
        // building windows: grid on side faces, lit at dusk via sun height
        float3 an = abs(normalize(in.nrm));
        if (an.y < 0.5) {
            float2 g = float2((an.x > an.z ? in.local.z : in.local.x) * 2.6,
                              in.local.y * 2.2);
            float2 cell = fract(g);
            float win = step(0.25, cell.x) * step(cell.x, 0.75)
                      * step(0.3, cell.y) * step(cell.y, 0.8);
            float lit = step(0.55, fract(sin(dot(floor(g),
                        float2(12.9898, 78.233))) * 43758.5453));
            float dusk = clamp(1.2 - u.sunDir.y * 2.2, 0.0, 1.0);
            float3 winCol = mix(float3(0.10, 0.16, 0.24),
                                float3(1.0, 0.75, 0.42), lit * dusk);
            albedo = mix(albedo, pow(winCol, float3(2.2)), win * 0.9);
        } else {
            albedo *= 0.82;  // roof
        }
    }
    float3 n = normalize(in.nrm);
    float ndl = max(dot(n, u.sunDir), 0.0);
    float3 hemi = mix(u.hemiGround, u.hemiSky, n.y * 0.5 + 0.5);
    float3 view = normalize(u.camPos - in.world);
    float rim = pow(1.0 - max(dot(n, view), 0.0), 3.0) * 0.22;
    float sh = shadowFactor(in, u, smap, ss);
    float3 lin = albedo * (hemi + u.sunColor * ndl * sh + rim);
    return float4(finish(lin, in.world, u), 1);
}
fragment float4 f_trans(VOut in [[stage_in]], constant Uniforms &u [[buffer(1)]]) {
    if (in.kind > 2.5) {  // blob shadow
        return float4(0.02, 0.03, 0.05, 0.34);
    }
    // crater flood disc: water look, capped level set by CPU
    float3 view = normalize(u.camPos - in.world);
    float fres = pow(1.0 - max(view.y, 0.0), 2.0);
    float3 col = mix(u.deepCol, u.shallowCol, 0.35 + fres * 0.5);
    float spec = pow(max(dot(reflect(-u.sunDir, float3(0, 1, 0)), view), 0.0), 90.0);
    float3 lin = pow(col, float3(2.2)) * 1.1 + u.sunColor * spec;
    return float4(finish(lin, in.world, u), 0.88);
}
// Sky fullscreen
struct SOut { float4 clip [[position]]; float2 ndc; };
vertex SOut v_sky(uint vid [[vertex_id]]) {
    SOut o;
    o.ndc = float2((vid << 1) & 2, vid & 2) * 2.0 - 1.0;
    o.clip = float4(o.ndc, 1.0, 1.0);
    return o;
}
float hash21(float2 p) {
    return fract(sin(dot(p, float2(127.1, 311.7))) * 43758.5453);
}
float vnoise2(float2 p) {
    float2 i = floor(p), f = fract(p);
    f = f * f * (3 - 2 * f);
    return mix(mix(hash21(i), hash21(i + float2(1, 0)), f.x),
               mix(hash21(i + float2(0, 1)), hash21(i + float2(1, 1)), f.x), f.y);
}
fragment float4 f_sky(SOut in [[stage_in]], constant Uniforms &u [[buffer(1)]]) {
    float4 far4 = u.invVP * float4(in.ndc, 1, 1);
    float3 dir = normalize(far4.xyz / far4.w - u.camPos);
    float h = clamp(dir.y, -0.08, 1.0);
    float3 col = mix(u.skyHor, u.skyMid, smoothstep(0.0, 0.24, h));
    col = mix(col, u.skyTop, smoothstep(0.18, 0.72, h));
    float sd = max(dot(dir, u.sunDir), 0.0);
    col += u.sunColor * (pow(sd, 700.0) * 3.2 + pow(sd, 24.0) * 0.34
                         + pow(sd, 4.0) * 0.10);
    // cirrus bands
    if (dir.y > 0.02) {
        float2 cp = dir.xz / (dir.y + 0.18) * 1.6 + float2(u.time * 0.004, 0);
        float cir = vnoise2(cp * float2(1.0, 3.2)) * vnoise2(cp * 2.7);
        col = mix(col, float3(1.02), smoothstep(0.32, 0.62, cir)
                  * 0.20 * smoothstep(0.02, 0.22, dir.y));
    }
    col = mix(col, u.fogColor, (1.0 - smoothstep(-0.02, 0.16, dir.y)) * u.haze);
    float3 lin = pow(max(col, 0.0), float3(2.2));
    return float4(pow(aces(lin * u.exposure), float3(1.0 / 2.2)), 1);
}
// Water grid
vertex VOut v_water(VIn in [[stage_in]], constant Uniforms &u [[buffer(1)]]) {
    VOut o;
    float3 p = in.pos;
    p.y = u.waterY + sin(p.x * 0.045 + u.time * 1.7) * 0.32
          + cos(p.z * 0.038 + u.time * 1.3) * 0.32;
    o.world = p; o.local = in.pos; o.nrm = float3(0, 1, 0);
    o.col = in.col; o.kind = 0;
    o.clip = u.vp * float4(p, 1);
    o.shadowPos = float4(0, 0, 2, 1);
    return o;
}
fragment float4 f_water(VOut in [[stage_in]], constant Uniforms &u [[buffer(1)]]) {
    float2 p = in.world.xz;
    float n1 = vnoise2(p * 0.055 + u.time * 0.35);
    float n2 = vnoise2(p * 0.16 - u.time * 0.22);
    float3 n = normalize(float3((n1 - 0.5) * 0.55, 1, (n2 - 0.5) * 0.55));
    float3 view = normalize(u.camPos - in.world);
    float fres = pow(1.0 - max(dot(n, view), 0.0), 3.0);
    float3 col = mix(u.deepCol, u.shallowCol, 0.25 + fres * 0.65);
    col = mix(col, u.skyMid, fres * 0.35);
    float spec = pow(max(dot(reflect(-u.sunDir, n), view), 0.0), 140.0);
    float glitter = step(0.965, vnoise2(p * 0.9 + u.time * 1.4)) * spec * 2.2;
    float foam = smoothstep(0.78, 0.95, vnoise2(p * 0.11 + u.time * 0.12)) * 0.16;
    float3 lin = pow(col, float3(2.2)) * 1.12 + u.sunColor * (spec * 0.9 + glitter)
               + foam;
    return float4(finish(lin, in.world, u), 0.87);
}
// Particles: instanced billboards
struct PIn { float3 pos; float size; float4 color; };
struct POut { float4 clip [[position]]; float4 color; float2 uv; };
vertex POut v_part(uint vid [[vertex_id]], constant Uniforms &u [[buffer(1)]],
                   const device PIn *parts [[buffer(2)]],
                   uint iid [[instance_id]]) {
    PIn pt = parts[iid];
    float2 corner = float2((vid & 1) ? 1 : -1, (vid & 2) ? 1 : -1);
    float3 right = float3(u.invVP[0][0], u.invVP[0][1], u.invVP[0][2]);
    float3 up = float3(u.invVP[1][0], u.invVP[1][1], u.invVP[1][2]);
    right = normalize(right); up = normalize(up);
    float3 w = pt.pos + (right * corner.x + up * corner.y) * pt.size;
    POut o;
    o.clip = u.vp * float4(w, 1);
    o.color = pt.color;
    o.uv = corner;
    return o;
}
fragment float4 f_part(POut in [[stage_in]]) {
    float d = length(in.uv);
    float a = smoothstep(1.0, 0.15, d) * in.color.a;
    if (a < 0.004) discard_fragment();
    return float4(in.color.rgb, a);
}
// Shadow depth
vertex float4 v_shadow(VIn in [[stage_in]], constant Uniforms &u [[buffer(1)]]) {
    return u.shadowVP * float4(in.pos, 1);
}
vertex float4 v_shadow_inst(VIn in [[stage_in]],
                            constant Uniforms &u [[buffer(1)]],
                            const device Instance *inst [[buffer(2)]],
                            uint iid [[instance_id]]) {
    return u.shadowVP * (inst[iid].model * float4(in.pos, 1));
}
"""

// MARK: - Mesh building (procedural model builders ported from JS)
struct MeshBuilder {
    var verts: [Float] = []   // pos3 nrm3 col3
    mutating func tri(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>,
                      _ col: SIMD3<Float>) {
        let n = simd_normalize(simd_cross(b - a, c - a))
        for p in [a, b, c] {
            verts += [p.x, p.y, p.z, n.x, n.y, n.z, col.x, col.y, col.z]
        }
    }
    mutating func quad(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>,
                       _ d: SIMD3<Float>, _ col: SIMD3<Float>) {
        tri(a, b, c, col); tri(a, c, d, col)
    }
    mutating func box(cx: Float, cy: Float, cz: Float,
                      sx: Float, sy: Float, sz: Float, col: SIMD3<Float>,
                      yaw: Float = 0, pitch: Float = 0, roll: Float = 0) {
        let q = simd_quatf(angle: yaw, axis: SIMD3(0, 1, 0))
            * simd_quatf(angle: pitch, axis: SIMD3(1, 0, 0))
            * simd_quatf(angle: roll, axis: SIMD3(0, 0, 1))
        func P(_ x: Float, _ y: Float, _ z: Float) -> SIMD3<Float> {
            SIMD3(cx, cy, cz) + q.act(SIMD3(x * sx / 2, y * sy / 2, z * sz / 2))
        }
        let c: [SIMD3<Float>] = [P(-1,-1,-1), P(1,-1,-1), P(1,1,-1), P(-1,1,-1),
                                 P(-1,-1,1), P(1,-1,1), P(1,1,1), P(-1,1,1)]
        quad(c[0], c[1], c[2], c[3], col)   // back
        quad(c[5], c[4], c[7], c[6], col)   // front
        quad(c[4], c[0], c[3], c[7], col)   // left
        quad(c[1], c[5], c[6], c[2], col)   // right
        quad(c[3], c[2], c[6], c[7], col)   // top
        quad(c[4], c[5], c[1], c[0], col)   // bottom
    }
    mutating func cone(cx: Float, cy: Float, cz: Float, r: Float, h: Float,
                       col: SIMD3<Float>, seg: Int = 8) {
        let apex = SIMD3(cx, cy + h, cz)
        for i in 0..<seg {
            let a0 = Float(i) / Float(seg) * .pi * 2
            let a1 = Float(i + 1) / Float(seg) * .pi * 2
            tri(SIMD3(cx + cos(a0) * r, cy, cz + sin(a0) * r),
                SIMD3(cx + cos(a1) * r, cy, cz + sin(a1) * r), apex, col)
        }
    }
    mutating func cyl(cx: Float, cy: Float, cz: Float, r0: Float, r1: Float,
                      h: Float, col: SIMD3<Float>, seg: Int = 10,
                      axis: SIMD3<Float> = SIMD3(0, 1, 0)) {
        let up = simd_normalize(axis)
        let side = simd_normalize(simd_cross(up, SIMD3(0, 0, 1)) == SIMD3<Float>(repeating: 0)
            ? SIMD3(1, 0, 0) : simd_cross(up, SIMD3(0, 0, 1)))
        let side2 = simd_cross(up, side)
        let base = SIMD3(cx, cy, cz)
        for i in 0..<seg {
            let a0 = Float(i) / Float(seg) * .pi * 2
            let a1 = Float(i + 1) / Float(seg) * .pi * 2
            let d0 = side * cos(a0) + side2 * sin(a0)
            let d1 = side * cos(a1) + side2 * sin(a1)
            quad(base + d0 * r0, base + d1 * r0,
                 base + up * h + d1 * r1, base + up * h + d0 * r1, col)
            tri(base + up * h, base + up * h + d0 * r1,
                base + up * h + d1 * r1, col)
        }
    }
    mutating func sphere(cx: Float, cy: Float, cz: Float, r: Float,
                         col: SIMD3<Float>, sy: Float = 1) {
        let lat = 6, lon = 9
        func P(_ i: Int, _ j: Int) -> SIMD3<Float> {
            let th = Float(i) / Float(lat) * .pi
            let ph = Float(j) / Float(lon) * .pi * 2
            return SIMD3(cx + r * sin(th) * cos(ph), cy + r * sy * cos(th),
                         cz + r * sin(th) * sin(ph))
        }
        for i in 0..<lat {
            for j in 0..<lon {
                quad(P(i, j), P(i + 1, j), P(i + 1, j + 1), P(i, j + 1), col)
            }
        }
    }
    mutating func lathe(profile: [(Float, Float)], col: SIMD3<Float>,
                        seg: Int = 10, sx: Float = 1, sy: Float = 1) {
        // profile: (z, radius) nose -z to tail +z
        for s in 0..<(profile.count - 1) {
            let (z0, r0) = profile[s], (z1, r1) = profile[s + 1]
            for i in 0..<seg {
                let a0 = Float(i) / Float(seg) * .pi * 2
                let a1 = Float(i + 1) / Float(seg) * .pi * 2
                quad(SIMD3(cos(a0) * r0 * sx, sin(a0) * r0 * sy, z0),
                     SIMD3(cos(a1) * r0 * sx, sin(a1) * r0 * sy, z0),
                     SIMD3(cos(a1) * r1 * sx, sin(a1) * r1 * sy, z1),
                     SIMD3(cos(a0) * r1 * sx, sin(a0) * r1 * sy, z1), col)
            }
        }
    }
    mutating func wing(root: SIMD3<Float>, tip: SIMD3<Float>,
                       rootChord: Float, tipChord: Float, thick: Float,
                       col: SIMD3<Float>) {
        let rLE = root + SIMD3(0, 0, -rootChord / 2)
        let rTE = root + SIMD3(0, 0, rootChord / 2)
        let tLE = tip + SIMD3(0, 0, -tipChord / 2)
        let tTE = tip + SIMD3(0, 0, tipChord / 2)
        let up = SIMD3<Float>(0, thick, 0)
        quad(rLE + up, tLE + up, tTE + up, rTE + up, col)      // top
        quad(rTE - up, tTE - up, tLE - up, rLE - up, col)      // bottom
        quad(rLE - up, tLE - up, tLE + up, rLE + up, col)      // LE
        quad(tLE - up, tTE - up, tTE + up, tLE + up, col)      // tip
        quad(tTE - up, rTE - up, rTE + up, tTE + up, col)      // TE
    }
}

func col3(_ hex: Int) -> SIMD3<Float> { Core.hex(hex) }
func shade(_ c: SIMD3<Float>, _ f: Float) -> SIMD3<Float> { c * f }

// Jet model builder (JS buildJet: lathe fuselage, canopy, spine stripe,
// swept/delta wings, wingtip pods, canards, fins, tailplanes, intakes,
// engines, pitot, underwing missiles).
func buildJetMesh(body: Int, accent: Int, shape: JetDef.Shape) -> MeshBuilder {
    var m = MeshBuilder()
    let b = col3(body), a = col3(accent)
    let dark = col3(0x141c26), glass = col3(0x2a4a66)
    let s = Float(shape.scale)
    m.lathe(profile: [(-7.6, 0.02), (-6.4, 0.34), (-4.6, 0.62), (-2.6, 0.86),
                      (-0.6, 1.0), (1.6, 1.06), (3.6, 1.0), (5.4, 0.88),
                      (6.8, 0.72), (7.4, 0.6)],
            col: b, seg: 12, sx: 0.92, sy: 1.0)
    // canopy + frame
    m.sphere(cx: 0, cy: 0.78, cz: -3.1, r: 0.72, col: glass, sy: 0.72)
    m.box(cx: 0, cy: 0.95, cz: -3.9, sx: 0.1, sy: 0.5, sz: 1.4, col: dark)
    // spine stripe
    m.box(cx: 0, cy: 1.02, cz: 1.4, sx: 0.34, sy: 0.16, sz: 6.4, col: a)
    // pitot
    m.cyl(cx: 0, cy: 0, cz: -8.6, r0: 0.03, r1: 0.07, h: 1.1, col: dark,
          seg: 5, axis: SIMD3(0, 0, 1))
    let span = Float(shape.span) * 5.4
    let sweep = Float(shape.sweep)
    for side: Float in [-1, 1] {
        if shape.delta {
            m.wing(root: SIMD3(side * 0.7, -0.15, 2.6),
                   tip: SIMD3(side * span, 0.1, 4.6),
                   rootChord: 6.4, tipChord: 1.5, thick: 0.09, col: b)
        } else {
            m.wing(root: SIMD3(side * 0.8, -0.1, 0.9),
                   tip: SIMD3(side * span, 0.35, 0.9 + sweep * 2.6),
                   rootChord: 3.6, tipChord: 1.6, thick: 0.09, col: b)
        }
        // wingtip pod + nav light
        let tipZ = shape.delta ? 4.6 : 0.9 + sweep * 2.6
        m.cyl(cx: side * span, cy: 0.32, cz: tipZ - 0.9, r0: 0.17, r1: 0.13,
              h: 1.8, col: a, seg: 7, axis: SIMD3(0, 0, 1))
        m.sphere(cx: side * span, cy: 0.32, cz: tipZ - 1.0, r: 0.13,
                 col: side < 0 ? col3(0xff3b30) : col3(0x35e065))
        if shape.canard {
            m.wing(root: SIMD3(side * 0.6, 0.25, -3.6),
                   tip: SIMD3(side * 2.6, 0.45, -2.9),
                   rootChord: 1.7, tipChord: 0.8, thick: 0.06, col: a)
        }
        // vertical fin(s)
        let finX = shape.twin ? side * 0.95 : side * 0.12
        m.wing(root: SIMD3(finX, 0.7, 5.2), tip: SIMD3(finX + side * 0.3, 2.6, 6.1),
               rootChord: 2.6, tipChord: 1.2, thick: 0.07, col: a)
        // tailplane
        m.wing(root: SIMD3(side * 0.6, 0.15, 6.2),
               tip: SIMD3(side * 3.1, 0.3, 6.9),
               rootChord: 2.0, tipChord: 1.0, thick: 0.07, col: b)
        // intake
        m.box(cx: side * 1.05, cy: -0.35, cz: 0.6, sx: 0.75, sy: 0.95,
              sz: 3.4, col: shade(b, 0.82))
        m.box(cx: side * 1.05, cy: -0.35, cz: -1.12, sx: 0.62, sy: 0.8,
              sz: 0.08, col: dark)
        // underwing missile + pylon
        m.box(cx: side * span * 0.55, cy: -0.45, cz: 1.6, sx: 0.12, sy: 0.5,
              sz: 0.9, col: dark)
        m.cyl(cx: side * span * 0.55, cy: -0.78, cz: 0.7, r0: 0.02, r1: 0.16,
              h: 2.4, col: col3(0xdfe6ee), seg: 7, axis: SIMD3(0, 0, 1))
        m.box(cx: side * span * 0.55, cy: -0.78, cz: 2.9, sx: 0.7, sy: 0.08,
              sz: 0.5, col: a)
        m.box(cx: side * span * 0.55, cy: -0.78, cz: 2.9, sx: 0.08, sy: 0.7,
              sz: 0.5, col: a)
    }
    // engines
    if shape.twin {
        for side: Float in [-1, 1] {
            m.cyl(cx: side * 0.52, cy: 0, cz: 6.9, r0: 0.42, r1: 0.36, h: 0.9,
                  col: dark, seg: 9, axis: SIMD3(0, 0, 1))
        }
    } else {
        m.cyl(cx: 0, cy: 0, cz: 6.9, r0: 0.55, r1: 0.46, h: 0.9,
              col: dark, seg: 10, axis: SIMD3(0, 0, 1))
    }
    _ = s
    return m
}
func buildDroneMesh(color: Int) -> MeshBuilder {
    var m = MeshBuilder()
    let b = col3(0x39424e), a = col3(color)
    m.lathe(profile: [(-3.4, 0.05), (-2.2, 0.5), (-0.4, 0.78), (1.4, 0.72),
                      (2.8, 0.5), (3.6, 0.34)], col: b, seg: 10)
    m.sphere(cx: 0, cy: 0.45, cz: -1.6, r: 0.42, col: col3(0x1c2836), sy: 0.7)
    m.box(cx: 0, cy: 0.62, cz: 0.8, sx: 0.3, sy: 0.14, sz: 3.2, col: a)
    for side: Float in [-1, 1] {
        m.wing(root: SIMD3(side * 0.5, 0, 0.8), tip: SIMD3(side * 4.4, 0.3, 2.2),
               rootChord: 2.4, tipChord: 1.1, thick: 0.08, col: b)
        m.wing(root: SIMD3(side * 0.1, 0.4, 2.9),
               tip: SIMD3(side * 0.5, 1.7, 3.5),
               rootChord: 1.6, tipChord: 0.8, thick: 0.06, col: a)
        m.sphere(cx: side * 4.4, cy: 0.3, cz: 1.6, r: 0.14,
                 col: side < 0 ? col3(0xff3b30) : col3(0x35e065))
    }
    m.cyl(cx: 0, cy: 0, cz: 3.3, r0: 0.34, r1: 0.28, h: 0.6,
          col: col3(0x141c26), seg: 8, axis: SIMD3(0, 0, 1))
    return m
}
func buildGroundMesh(kind: String) -> MeshBuilder {
    var m = MeshBuilder()
    let hull = col3(0x4a5548), dark = col3(0x232a24), accent = col3(0xff5348)
    switch kind {
    case "turret":
        m.cyl(cx: 0, cy: 0, cz: 0, r0: 5.2, r1: 4.4, h: 3.2, col: col3(0x6b6257), seg: 10)
        m.sphere(cx: 0, cy: 4.2, cz: 0, r: 3.1, col: hull, sy: 0.72)
        for side: Float in [-1, 1] {
            m.cyl(cx: side * 1.1, cy: 5.2, cz: -2.4, r0: 0.22, r1: 0.18, h: 6.4,
                  col: dark, seg: 6, axis: SIMD3(0, 0.42, -1))
        }
        m.box(cx: 0, cy: 6.4, cz: 1.6, sx: 1.6, sy: 0.9, sz: 1.2, col: accent)
    case "sam":
        m.box(cx: 0, cy: 1.8, cz: 0, sx: 4.6, sy: 2.6, sz: 9.5, col: hull)
        m.box(cx: 0, cy: 3.6, cz: -3.4, sx: 4.2, sy: 1.8, sz: 2.6, col: shade(hull, 0.85))
        for sx: Float in [-1, 1] {
            for sz: Float in [-3.4, 0, 3.4] {
                m.cyl(cx: sx * 2.5, cy: 1.1, cz: sz, r0: 1.1, r1: 1.1, h: 0.7,
                      col: dark, seg: 9, axis: SIMD3(sx, 0, 0))
            }
        }
        m.box(cx: 0, cy: 5.4, cz: 1.8, sx: 3.6, sy: 1.1, sz: 4.6, col: dark, pitch: -0.5)
        for i in 0..<4 {
            let x = -1.35 + Float(i) * 0.9
            m.cyl(cx: x, cy: 6.2, cz: -0.6, r0: 0.05, r1: 0.34, h: 5.6,
                  col: col3(0xdfe6ee), seg: 7, axis: SIMD3(0, 0.75, -1))
        }
    default: // depot
        m.box(cx: 0, cy: 4.5, cz: 0, sx: 17, sy: 9, sz: 13, col: col3(0x7a6a52))
        m.box(cx: 0, cy: 9.6, cz: 0, sx: 18.4, sy: 1.4, sz: 14.4, col: col3(0x5c4f3c))
        m.box(cx: 0, cy: 3.4, cz: -6.6, sx: 7, sy: 6.8, sz: 0.3, col: dark)
        for i in 0..<4 {
            let x = -6.5 + Float(i) * 4.3
            m.box(cx: x, cy: 1.6, cz: 8.6, sx: 3.4, sy: 3.2, sz: 3.4,
                  col: col3(0x8a7a4a))
            m.box(cx: x, cy: 4.4, cz: 8.6, sx: 2.6, sy: 2.4, sz: 2.6,
                  col: col3(0x6e7d4a))
        }
        m.cyl(cx: 6.8, cy: 0, cz: -4, r0: 2.0, r1: 2.0, h: 8.6,
              col: col3(0x9aa4ae), seg: 10)
        m.box(cx: -6.8, cy: 11.4, cz: 0, sx: 0.3, sy: 3.6, sz: 0.3, col: dark)
        m.sphere(cx: -6.8, cy: 13.4, cz: 0, r: 0.42, col: accent)
    }
    return m
}
func buildPropMesh(kind: String) -> MeshBuilder {
    var m = MeshBuilder()
    let white = SIMD3<Float>(1, 1, 1)
    switch kind {
    case "pine":
        m.cyl(cx: 0, cy: 0, cz: 0, r0: 0.16, r1: 0.11, h: 0.34,
              col: col3(0x5a4230), seg: 6)
        m.cone(cx: 0, cy: 0.22, cz: 0, r: 0.42, h: 0.5, col: white, seg: 8)
        m.cone(cx: 0, cy: 0.48, cz: 0, r: 0.32, h: 0.44, col: white, seg: 8)
        m.cone(cx: 0, cy: 0.72, cz: 0, r: 0.2, h: 0.36, col: white, seg: 8)
    case "tree":
        m.cyl(cx: 0, cy: 0, cz: 0, r0: 0.14, r1: 0.09, h: 0.42,
              col: col3(0x5f4632), seg: 6)
        m.sphere(cx: 0, cy: 0.72, cz: 0, r: 0.46, col: white, sy: 0.9)
        m.sphere(cx: 0.3, cy: 0.55, cz: 0.15, r: 0.3, col: white, sy: 0.9)
        m.sphere(cx: -0.28, cy: 0.58, cz: -0.12, r: 0.28, col: white, sy: 0.9)
    case "cactus":
        m.cyl(cx: 0, cy: 0, cz: 0, r0: 0.17, r1: 0.15, h: 1.0, col: white, seg: 8)
        m.cyl(cx: 0.3, cy: 0.45, cz: 0, r0: 0.1, r1: 0.09, h: 0.42, col: white, seg: 7)
        m.cyl(cx: 0.16, cy: 0.42, cz: 0, r0: 0.09, r1: 0.09, h: 0.3, col: white,
              seg: 7, axis: SIMD3(1, 0, 0))
        m.cyl(cx: -0.28, cy: 0.6, cz: 0, r0: 0.09, r1: 0.08, h: 0.34, col: white, seg: 7)
        m.cyl(cx: -0.15, cy: 0.58, cz: 0, r0: 0.08, r1: 0.08, h: 0.26, col: white,
              seg: 7, axis: SIMD3(-1, 0, 0))
    case "snag":
        m.cyl(cx: 0, cy: 0, cz: 0, r0: 0.13, r1: 0.04, h: 1.0, col: white, seg: 6)
        m.cyl(cx: 0.05, cy: 0.62, cz: 0, r0: 0.05, r1: 0.02, h: 0.5, col: white,
              seg: 5, axis: SIMD3(0.8, 0.7, 0.2))
        m.cyl(cx: -0.04, cy: 0.78, cz: 0, r0: 0.04, r1: 0.015, h: 0.42, col: white,
              seg: 5, axis: SIMD3(-0.7, 0.8, -0.3))
    case "mesa":
        m.cyl(cx: 0, cy: 0, cz: 0, r0: 1.0, r1: 0.78, h: 0.62, col: white, seg: 9)
        m.cyl(cx: 0, cy: 0.58, cz: 0, r0: 0.8, r1: 0.74, h: 0.1,
              col: shade(white, 1.08), seg: 9)
    case "tower":
        m.cyl(cx: 0, cy: 0, cz: 0, r0: 15, r1: 8.5, h: 240,
              col: col3(0xd8dee6), seg: 10)
        m.cyl(cx: 0, cy: 240, cz: 0, r0: 11, r1: 9, h: 26,
              col: col3(0x2a4a66), seg: 10)
        m.cyl(cx: 0, cy: 266, cz: 0, r0: 2.2, r1: 0.4, h: 34,
              col: col3(0x39424e), seg: 7)
        m.sphere(cx: 0, cy: 302, cz: 0, r: 2.4, col: col3(0xff3b30))
        m.box(cx: 0, cy: 14, cz: 0, sx: 46, sy: 28, sz: 46, col: col3(0xb9c2cc))
    default: // rock
        m.sphere(cx: 0, cy: 0.32, cz: 0, r: 0.62, col: white, sy: 0.72)
        m.sphere(cx: 0.4, cy: 0.2, cz: 0.25, r: 0.4, col: shade(white, 0.9), sy: 0.7)
    }
    return m
}

// MARK: - Renderer
final class Renderer: NSObject, MTKViewDelegate {
    let game: Game
    let device: MTLDevice
    let queue: MTLCommandQueue
    var opaquePipe: MTLRenderPipelineState!
    var instPipe: MTLRenderPipelineState!
    var transPipe: MTLRenderPipelineState!
    var skyPipe: MTLRenderPipelineState!
    var waterPipe: MTLRenderPipelineState!
    var partPipe: MTLRenderPipelineState!
    var shadowPipe: MTLRenderPipelineState!
    var shadowInstPipe: MTLRenderPipelineState!
    var depthState: MTLDepthStencilState!
    var depthReadState: MTLDepthStencilState!
    var skyDepthState: MTLDepthStencilState!
    var shadowDepthState: MTLDepthStencilState!
    var sampler: MTLSamplerState!
    var shadowTex: MTLTexture!
    var meshCache: [String: (MTLBuffer, Int)] = [:]
    var terrainChunks: [String: (MTLBuffer, Int)] = [:]
    var farTerrain: (MTLBuffer, Int)?
    var waterMesh: (MTLBuffer, Int)?
    var worldKey = ""
    var craterCount = 0
    var lastTime: CFTimeInterval = 0
    var accumulator: Double = 0
    var camPos = SIMD3<Double>(-300, 500, 700)
    var camQuat = simd_quatd(ix: 0, iy: 0, iz: 0, r: 1)
    var fov: Double = 66
    var menuAngle: Double = 0
    var frameCount = 0
    var drawCalls = 0, triangles = 0
    var instBuffers: [[String: (MTLBuffer, Int)]] = [[:], [:], [:]]
    var frameGroups: [String: [Instance]] = [:]
    // Async chunk generation: verts built on a concurrent queue from a
    // crater snapshot; GPU buffers installed on main, <=2 per frame.
    let chunkQueue = DispatchQueue(label: "sky.chunkgen", qos: .userInitiated,
                                   attributes: .concurrent)
    var pendingChunks: Set<String> = []
    var readyChunks: [(String, [Float], String)] = []
    let readyLock = NSLock()
    func reusableBuffer(slot: Int, key: String, bytes: UnsafeRawPointer,
                        length: Int) -> MTLBuffer {
        if let (buf, cap) = instBuffers[slot][key], cap >= length {
            buf.contents().copyMemory(from: bytes, byteCount: length)
            return buf
        }
        let cap = max(length, 4096)
        let buf = device.makeBuffer(length: cap, options: .storageModeShared)!
        buf.contents().copyMemory(from: bytes, byteCount: length)
        instBuffers[slot][key] = (buf, cap)
        return buf
    }

    init(mtkView: MTKView, game: Game) {
        self.game = game
        device = MTLCreateSystemDefaultDevice()!
        queue = device.makeCommandQueue()!
        super.init()
        mtkView.device = device
        mtkView.colorPixelFormat = .bgra8Unorm
        mtkView.depthStencilPixelFormat = .depth32Float
        mtkView.clearColor = MTLClearColor(red: 0.55, green: 0.72, blue: 0.88, alpha: 1)
        let native = Double(UIScreen.main.maximumFramesPerSecond)
        game.governor.nativeHz = native
        mtkView.preferredFramesPerSecond = Int(native)
        mtkView.contentScaleFactor = UIScreen.main.nativeScale
        buildPipelines()
        buildShadowTexture()
    }
    func makePipe(vertex: String, fragment: String?, blend: Bool,
                  depthWrite: Bool = true) -> MTLRenderPipelineState {
        let lib = try! device.makeLibrary(source: shaderSource, options: nil)
        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = lib.makeFunction(name: vertex)
        if let fragment { desc.fragmentFunction = lib.makeFunction(name: fragment) }
        let vd = MTLVertexDescriptor()
        vd.attributes[0].format = .float3; vd.attributes[0].offset = 0
        vd.attributes[0].bufferIndex = 0
        vd.attributes[1].format = .float3; vd.attributes[1].offset = 12
        vd.attributes[1].bufferIndex = 0
        vd.attributes[2].format = .float3; vd.attributes[2].offset = 24
        vd.attributes[2].bufferIndex = 0
        vd.layouts[0].stride = 36
        desc.vertexDescriptor = vd
        if fragment != nil {
            let att = desc.colorAttachments[0]!
            att.pixelFormat = .bgra8Unorm
            if blend {
                att.isBlendingEnabled = true
                att.rgbBlendOperation = .add
                att.alphaBlendOperation = .add
                att.sourceRGBBlendFactor = .sourceAlpha
                att.destinationRGBBlendFactor = .oneMinusSourceAlpha
                att.sourceAlphaBlendFactor = .one
                att.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            }
            desc.depthAttachmentPixelFormat = .depth32Float
        } else {
            desc.depthAttachmentPixelFormat = .depth32Float
            desc.colorAttachments[0].pixelFormat = .invalid
        }
        return try! device.makeRenderPipelineState(descriptor: desc)
    }
    func buildPipelines() {
        opaquePipe = makePipe(vertex: "v_main", fragment: "f_main", blend: false)
        instPipe = makePipe(vertex: "v_inst", fragment: "f_main", blend: false)
        transPipe = makePipe(vertex: "v_inst", fragment: "f_trans", blend: true)
        skyPipe = makePipe(vertex: "v_sky", fragment: "f_sky", blend: false)
        waterPipe = makePipe(vertex: "v_water", fragment: "f_water", blend: true)
        partPipe = makePipe(vertex: "v_part", fragment: "f_part", blend: true)
        shadowPipe = makePipe(vertex: "v_shadow", fragment: nil, blend: false)
        shadowInstPipe = makePipe(vertex: "v_shadow_inst", fragment: nil, blend: false)
        func depth(_ cmp: MTLCompareFunction, _ write: Bool) -> MTLDepthStencilState {
            let d = MTLDepthStencilDescriptor()
            d.depthCompareFunction = cmp; d.isDepthWriteEnabled = write
            return device.makeDepthStencilState(descriptor: d)!
        }
        depthState = depth(.less, true)
        depthReadState = depth(.less, false)
        skyDepthState = depth(.lessEqual, false)
        shadowDepthState = depth(.less, true)
        let sd = MTLSamplerDescriptor()
        sd.minFilter = .linear; sd.magFilter = .linear
        sd.sAddressMode = .clampToEdge; sd.tAddressMode = .clampToEdge
        sampler = device.makeSamplerState(descriptor: sd)
    }
    func buildShadowTexture() {
        let d = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .depth32Float, width: 1536, height: 1536,
            mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .private
        shadowTex = device.makeTexture(descriptor: d)
    }
    func buffer(for builder: MeshBuilder) -> (MTLBuffer, Int) {
        let buf = device.makeBuffer(bytes: builder.verts,
            length: max(4, builder.verts.count * 4),
            options: .storageModeShared)!
        return (buf, builder.verts.count / 9)
    }
    func mesh(_ key: String, _ make: () -> MeshBuilder) -> (MTLBuffer, Int) {
        if let m = meshCache[key] { return m }
        let m = buffer(for: make())
        meshCache[key] = m
        return m
    }
    // Terrain chunk 1600u, 44x44 cells near; far mesh whole map.
    static func chunkVerts(cx: Int, cz: Int, craters: [Crater]) -> [Float] {
        let size = 1600.0, cells = 40
        let x0 = Double(cx) * size, z0 = Double(cz) * size
        let step = size / Double(cells)
        var hs = [Double](repeating: 0, count: (cells + 1) * (cells + 1))
        for i in 0...cells { for j in 0...cells {
            hs[i * (cells + 1) + j] = Core.heightAt(
                x0 + Double(i) * step, z0 + Double(j) * step, craters: craters)
        } }
        func H(_ i: Int, _ j: Int) -> Double {
            hs[max(0, min(cells, i)) * (cells + 1) + max(0, min(cells, j))]
        }
        var b = MeshBuilder()
        b.verts.reserveCapacity(cells * cells * 2 * 27)
        for i in 0..<cells {
            for j in 0..<cells {
                let x = x0 + Double(i) * step, z = z0 + Double(j) * step
                let slope = min(1, (abs(H(i + 1, j) - H(i - 1, j))
                    + abs(H(i, j + 1) - H(i, j - 1))) / (2 * step) * 1.4) * 40
                let c = Core.terrainColorAt(x + step / 2, z + step / 2,
                                            H(i, j), slope, craters: craters)
                func P(_ di: Int, _ dj: Int) -> SIMD3<Float> {
                    SIMD3(Float(x + Double(di) * step), Float(H(i + di, j + dj)),
                          Float(z + Double(dj) * step))
                }
                b.tri(P(0, 0), P(0, 1), P(1, 0), c)
                b.tri(P(1, 0), P(0, 1), P(1, 1), c)
            }
        }
        return b.verts
    }
    func installChunk(key: String, verts: [Float]) {
        let buf = device.makeBuffer(bytes: verts,
            length: max(4, verts.count * 4), options: .storageModeShared)!
        terrainChunks[key] = (buf, verts.count / 9)
        if terrainChunks.count > 96 {  // evict farthest, never nuke all
            let ccx = Int(floor(camPos.x / 1600)), ccz = Int(floor(camPos.z / 1600))
            let sorted = terrainChunks.keys.sorted { a, b2 in
                func d(_ k: String) -> Int {
                    let q = k.split(separator: "_")
                    let dx = (Int(q[0]) ?? 0) - ccx, dz = (Int(q[1]) ?? 0) - ccz
                    return dx * dx + dz * dz
                }
                return d(a) > d(b2)
            }
            for k in sorted.prefix(terrainChunks.count - 80) {
                terrainChunks.removeValue(forKey: k)
            }
        }
    }
    func buildFarTerrain() {
        var b = MeshBuilder()
        let size = 16800.0, cells = 110
        let step = size / Double(cells)
        for i in 0..<cells {
            for j in 0..<cells {
                let x = -size / 2 + Double(i) * step
                let z = -size / 2 + Double(j) * step
                func P(_ dx: Double, _ dz: Double) -> SIMD3<Float> {
                    SIMD3(Float(x + dx), Float(Core.baseHeightAt(x + dx, z + dz) - 2.5),
                          Float(z + dz))
                }
                let c = Core.terrainColorAt(x, z, Core.baseHeightAt(x, z), 0.3)
                b.tri(P(0, 0), P(0, step), P(step, 0), c)
                b.tri(P(step, 0), P(0, step), P(step, step), c)
            }
        }
        farTerrain = buffer(for: b)
        // water grid
        var w = MeshBuilder()
        let wcells = 48, wstep = size / Double(wcells)
        for i in 0..<wcells {
            for j in 0..<wcells {
                let x = -size / 2 + Double(i) * wstep
                let z = -size / 2 + Double(j) * wstep
                let c = SIMD3<Float>(1, 1, 1)
                w.tri(SIMD3(Float(x), 0, Float(z)), SIMD3(Float(x), 0, Float(z + wstep)),
                      SIMD3(Float(x + wstep), 0, Float(z)), c)
                w.tri(SIMD3(Float(x + wstep), 0, Float(z)),
                      SIMD3(Float(x), 0, Float(z + wstep)),
                      SIMD3(Float(x + wstep), 0, Float(z + wstep)), c)
            }
        }
        waterMesh = buffer(for: w)
    }
    func checkWorld() {
        let cfg = Core.worldCfg
        let key = "\(cfg.biome)_\(cfg.seed)_\(cfg.time)_\(cfg.weather)"
        if key != worldKey {
            worldKey = key
            terrainChunks = [:]
            buildFarTerrain()
            craterCount = Core.craters.count
        }
        if Core.craters.count != craterCount {
            // rebuild chunks touched by new craters
            let fresh = Core.craters.suffix(max(0, Core.craters.count - craterCount))
            for c in fresh {
                let cx = Int(floor(c.x / 1600)), cz = Int(floor(c.z / 1600))
                for dx in -1...1 { for dz in -1...1 {
                    terrainChunks.removeValue(forKey: "\(cx + dx)_\(cz + dz)")
                } }
            }
            craterCount = Core.craters.count
        }
    }
    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}
    func draw(in view: MTKView) {
        let now = CACurrentMediaTime()
        var frameDt = lastTime == 0 ? 1.0 / 60 : now - lastTime
        lastTime = now
        frameDt = min(frameDt, 0.1)
        frameCount += 1
        drawCalls = 0; triangles = 0
        let cpuT0 = CACurrentMediaTime()
        checkWorld()
        // fixed-step sim 60Hz
        accumulator += frameDt
        let simT0 = CACurrentMediaTime()
        var steps = 0
        while accumulator >= 1.0 / 60 && steps < 4 {
            game.step(dt: 1.0 / 60, input: game.input)
            game.input.missilePressed = false
            game.input.flarePressed = false
            game.input.targetPressed = false
            game.input.cameraPressed = false
            game.input.pausePressed = false
            accumulator -= 1.0 / 60
            steps += 1
        }
        if steps == 4 { accumulator = 0 }
        game.perfSimMs = game.perfSimMs * 0.85
            + (CACurrentMediaTime() - simT0) * 1000 * 0.15
        game.governor.record(frameMs: frameDt * 1000,
                             flying: game.screen == .flying)
        if game.governor.needsMenu && game.screen == .flying {
            game.governor.needsMenu = false
            game.perfMenu = true
            game.screen = .perf
        }
        // fps cap setting
        let cap = game.save.settings.fpsCap
        let native = Int(game.governor.nativeHz)
        let want = cap == "60" ? 60 : cap == "90" ? min(90, native)
            : cap == "120" ? native : native
        if view.preferredFramesPerSecond != want {
            view.preferredFramesPerSecond = want
        }
        let scale = UIScreen.main.nativeScale * game.governor.resScale
        if abs(view.contentScaleFactor - scale) > 0.01 {
            view.contentScaleFactor = scale
        }
        guard let drawable = view.currentDrawable,
              let rpd = view.currentRenderPassDescriptor else { return }
        updateCamera(dt: frameDt)
        budgetTerrainBuilds()
        frameGroups = collectInstances()  // once per frame, both passes
        let aspect = Float(view.drawableSize.width / max(1, view.drawableSize.height))
        let vp = makeVP(aspect: aspect)
        if frameCount % 4 == 0 {  // markers at 30Hz, not 120Hz publish
            game.updateProjection(vp: simd_double4x4(columns: (
                SIMD4<Double>(vp.columns.0), SIMD4<Double>(vp.columns.1),
                SIMD4<Double>(vp.columns.2), SIMD4<Double>(vp.columns.3))))
        }
        var u = makeUniforms(vp: vp)
        guard let cmd = queue.makeCommandBuffer() else { return }
        // shadow pass
        if u.shadowOn > 0.5 {
            let sp = MTLRenderPassDescriptor()
            sp.depthAttachment.texture = shadowTex
            sp.depthAttachment.loadAction = .clear
            sp.depthAttachment.clearDepth = 1
            sp.depthAttachment.storeAction = .store
            if let enc = cmd.makeRenderCommandEncoder(descriptor: sp) {
                enc.setRenderPipelineState(shadowPipe)
                enc.setDepthStencilState(shadowDepthState)
                enc.setVertexBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 1)
                drawTerrain(enc, shadow: true)
                enc.setRenderPipelineState(shadowInstPipe)
                drawInstances(enc, uniforms: &u, shadow: true)
                enc.endEncoding()
            }
        }
        // main pass
        rpd.colorAttachments[0].loadAction = .clear
        rpd.depthAttachment.loadAction = .clear
        rpd.depthAttachment.clearDepth = 1
        guard let enc = cmd.makeRenderCommandEncoder(descriptor: rpd) else { return }
        // opaque terrain + far (sky drawn after: depth rejects covered px)
        enc.setRenderPipelineState(opaquePipe)
        enc.setVertexBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 1)
        enc.setFragmentBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 1)
        enc.setDepthStencilState(depthState)
        enc.setFragmentTexture(shadowTex, index: 0)
        enc.setFragmentSamplerState(sampler, index: 0)
        drawTerrain(enc, shadow: false)
        // opaque instances (props/buildings/jets/enemies/ground)
        enc.setRenderPipelineState(instPipe)
        drawInstances(enc, uniforms: &u, shadow: false)
        // sky last among opaque: far-plane depth, only uncovered pixels shade
        enc.setRenderPipelineState(skyPipe)
        enc.setDepthStencilState(skyDepthState)
        enc.setVertexBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 1)
        enc.setFragmentBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 1)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        drawCalls += 1
        // water (after opaque, before FX: never over particles)
        if let wm = waterMesh {
            enc.setRenderPipelineState(waterPipe)
            enc.setDepthStencilState(depthReadState)
            enc.setVertexBuffer(wm.0, offset: 0, index: 0)
            enc.setVertexBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 1)
            enc.setFragmentBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 1)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: wm.1)
            drawCalls += 1; triangles += wm.1 / 3
        }
        // transparent instances: crater discs, blob shadows, clouds
        enc.setRenderPipelineState(transPipe)
        enc.setDepthStencilState(depthReadState)
        drawTransparent(enc, uniforms: &u)
        // particles last
        drawParticles(enc, uniforms: &u)
        enc.endEncoding()
        game.perfDrawCalls = drawCalls; game.perfTriangles = triangles
        game.perfCpuMs = game.perfCpuMs * 0.85
            + (CACurrentMediaTime() - cpuT0) * 1000 * 0.15
        let g = game
        cmd.addCompletedHandler { cb in
            let ms = (cb.gpuEndTime - cb.gpuStartTime) * 1000
            if ms > 0 { g.perfGpuMs = g.perfGpuMs * 0.85 + ms * 0.15 }
        }
        cmd.present(drawable)
        cmd.commit()
    }
}

// MARK: - Camera / uniforms / instancing
func mat4(_ q: simd_quatd, _ p: SIMD3<Double>, _ s: Double = 1) -> simd_float4x4 {
    let r = simd_float3x3(simd_quatf(ix: Float(q.imag.x), iy: Float(q.imag.y),
                                     iz: Float(q.imag.z), r: Float(q.real)))
    let sc = Float(s)
    return simd_float4x4(columns: (
        SIMD4(r.columns.0 * sc, 0), SIMD4(r.columns.1 * sc, 0),
        SIMD4(r.columns.2 * sc, 0),
        SIMD4(Float(p.x), Float(p.y), Float(p.z), 1)))
}
func mat4Yaw(_ yaw: Double, _ p: SIMD3<Double>, _ sx: Double, _ sy: Double,
             _ sz: Double) -> simd_float4x4 {
    let c = Float(cos(yaw)), s = Float(sin(yaw))
    return simd_float4x4(columns: (
        SIMD4(c * Float(sx), 0, -s * Float(sx), 0),
        SIMD4(0, Float(sy), 0, 0),
        SIMD4(s * Float(sz), 0, c * Float(sz), 0),
        SIMD4(Float(p.x), Float(p.y), Float(p.z), 1)))
}
func perspective(fovY: Float, aspect: Float, near: Float,
                 far: Float) -> simd_float4x4 {
    let t = 1 / tan(fovY / 2)
    return simd_float4x4(columns: (
        SIMD4(t / aspect, 0, 0, 0),
        SIMD4(0, t, 0, 0),
        SIMD4(0, 0, far / (near - far), -1),
        SIMD4(0, 0, near * far / (near - far), 0)))
}
func lookAt(eye: SIMD3<Double>, target: SIMD3<Double>,
            up: SIMD3<Double>) -> simd_float4x4 {
    let f = simd_normalize(target - eye)
    let r = simd_normalize(simd_cross(f, up))
    let u = simd_cross(r, f)
    return simd_float4x4(columns: (
        SIMD4(Float(r.x), Float(u.x), Float(-f.x), 0),
        SIMD4(Float(r.y), Float(u.y), Float(-f.y), 0),
        SIMD4(Float(r.z), Float(u.z), Float(-f.z), 0),
        SIMD4(Float(-simd_dot(r, eye)), Float(-simd_dot(u, eye)),
              Float(simd_dot(f, eye)), 1)))
}

extension Renderer {
    func updateCamera(dt: Double) {
        let p = game.player
        if game.screen != .flying && game.screen != .pause
            && game.screen != .perf && game.screen != .summary {
            menuAngle += dt * 0.05
            let cx = -300.0, cz = 320.0
            let gy = Core.heightAt(cx, cz)
            camPos = SIMD3(cx + cos(menuAngle) * 520, gy + 300,
                           cz + sin(menuAngle) * 520)
            let target = SIMD3(cx, gy + 130, cz)
            camQuat = game.lookQuat(from: camPos, to: target)
            fov = 58
            return
        }
        let mode = game.cameraMode
        let focus = game.input.focusAim && game.screen == .flying
        let speedFov = min(8, max(0, (p.speed - 90) / 28))
        let targetFov: Double = mode == 1 ? (p.boosting ? 79 : 69)
            : mode == 2 ? 58 : focus ? 55 : (p.boosting ? 76 : 66) + speedFov
        fov += (targetFov - fov) * min(1, dt * 6)
        if mode == 1 { // cockpit
            camPos = p.pos + p.quat.act(SIMD3(0, 1.15, -2.6))
            camQuat = p.quat
        } else {
            let back = mode == 2 ? 23.0 : (p.boosting ? 14.0 : 11.0)
            let up = mode == 2 ? 6.5 : 3.4
            var desired = p.pos - p.fwd() * back + SIMD3(0, up, 0)
            // right-stick look offset (camera only, never steering)
            let lx = game.input.lookX, ly = game.input.lookY
            if game.input.lookBack {
                desired = p.pos + p.fwd() * back + SIMD3(0, up, 0)
            } else if abs(lx) > 0.05 || abs(ly) > 0.05 {
                let yawQ = simd_quatd(angle: -lx * 1.9, axis: SIMD3(0, 1, 0))
                let off = yawQ.act(desired - p.pos)
                desired = p.pos + off + SIMD3(0, ly * 6, 0)
            }
            let ground = Core.heightAt(desired.x, desired.z) + 4
            if desired.y < ground { desired.y = ground }
            let k = 1 - exp(-dt * 7.5)
            camPos += (desired - camPos) * k
            let lookTarget = game.input.lookBack
                ? p.pos - p.fwd() * 120
                : p.pos + p.fwd() * 60 + SIMD3(0, 1.5, 0)
            camQuat = game.lookQuat(from: camPos, to: lookTarget)
        }
        if game.shake > 0.01 {
            camPos += SIMD3(Double.random(in: -1...1), Double.random(in: -1...1),
                            Double.random(in: -1...1)) * game.shake * 0.55
        }
    }
    func makeVP(aspect: Float) -> simd_float4x4 {
        let proj = perspective(fovY: Float(fov * .pi / 180), aspect: aspect,
                               near: 0.5, far: 21000)
        let fwd = camQuat.act(SIMD3<Double>(0, 0, -1))
        let up = camQuat.act(SIMD3<Double>(0, 1, 0))
        return proj * lookAt(eye: camPos, target: camPos + fwd * 100, up: up)
    }
    func makeUniforms(vp: simd_float4x4) -> Uniforms {
        let tod = Core.timeOfDay()
        let sun = Core.sunDirection()
        let haze = Core.worldCfg.weather == "haze"
        let fogNear = haze ? 520.0 : 1250.0
        let fogFar = haze ? 4200.0 : 8200.0
        let region = Core.REGIONS[Core.homeRegion()] ?? Core.REGIONS["forest"]!
        // shadow camera follows player, snapped
        let focus = game.player.pos
        let shadowR = 950.0
        let sunPos = focus + sun * 2600
        let shadowView = lookAt(eye: sunPos, target: focus, up: SIMD3(0, 1, 0))
        let shadowProj = simd_float4x4(columns: (
            SIMD4(Float(1 / shadowR), 0, 0, 0),
            SIMD4(0, Float(1 / shadowR), 0, 0),
            SIMD4(0, 0, Float(-1 / 5200), 0),
            SIMD4(0, 0, Float(-0.5), 1)))
        let tune = game.governor.tuneStep
        return Uniforms(
            vp: vp, shadowVP: shadowProj * shadowView, invVP: simd_inverse(vp),
            camPos: SIMD3<Float>(Float(camPos.x), Float(camPos.y), Float(camPos.z)),
            time: Float(game.elapsed),
            sunDir: SIMD3<Float>(Float(sun.x), Float(sun.y), Float(sun.z)),
            exposure: Float(tod.exp),
            sunColor: col3(tod.sun) * Float(tod.sunI),
            fogNear: Float(fogNear),
            fogColor: col3(tod.fog), fogFar: Float(fogFar),
            hemiSky: col3(tod.mid) * Float(tod.hemi),
            shadowOn: tune >= 3 ? 0 : 1,
            hemiGround: col3(0x4a5a42) * Float(tod.hemi * 0.7),
            waterY: Float(Core.biome().water),
            skyTop: col3(tod.top), skyMidA: 0,
            skyMid: col3(tod.mid), skyHorA: 0,
            skyHor: col3(tod.hor), haze: haze ? 0.85 : 0.45,
            deepCol: col3(region.deep), shallowColA: 0,
            shallowCol: col3(region.shallow), pad: 0)
    }
    /// Install <=2 finished chunks/frame; dispatch missing chunks to the
    /// concurrent queue (far terrain covers gaps). Generation never blocks
    /// the render thread.
    func budgetTerrainBuilds() {
        readyLock.lock()
        let ready = readyChunks; readyChunks = []
        readyLock.unlock()
        var installed = 0
        for (key, verts, wk) in ready {
            pendingChunks.remove(key)
            if wk == worldKey && installed < 4 {
                installChunk(key: key, verts: verts); installed += 1
            }
        }
        let cx = Int(floor(camPos.x / 1600)), cz = Int(floor(camPos.z / 1600))
        let radius = game.governor.tuneStep >= 2 ? 2 : 3
        var missing: [(Int, Int, Int)] = []
        for dx in -radius...radius { for dz in -radius...radius {
            let key = "\(cx + dx)_\(cz + dz)"
            if terrainChunks[key] == nil && !pendingChunks.contains(key) {
                missing.append((dx * dx + dz * dz, cx + dx, cz + dz))
            }
        } }
        for m in missing.sorted(by: { $0.0 < $1.0 }).prefix(6) {
            let key = "\(m.1)_\(m.2)"
            pendingChunks.insert(key)
            let craters = Core.craters, wk = worldKey
            let (mx, mz) = (m.1, m.2)
            chunkQueue.async { [weak self] in
                let verts = Renderer.chunkVerts(cx: mx, cz: mz, craters: craters)
                guard let self else { return }
                self.readyLock.lock()
                self.readyChunks.append((key, verts, wk))
                self.readyLock.unlock()
            }
        }
    }
    func drawTerrain(_ enc: MTLRenderCommandEncoder, shadow: Bool) {
        let cx = Int(floor(camPos.x / 1600)), cz = Int(floor(camPos.z / 1600))
        let radius = shadow ? 1 : (game.governor.tuneStep >= 2 ? 2 : 3)
        if !shadow, let far = farTerrain {
            enc.setVertexBuffer(far.0, offset: 0, index: 0)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: far.1)
            drawCalls += 1; triangles += far.1 / 3
        }
        for dx in -radius...radius {
            for dz in -radius...radius {
                guard let chunk = terrainChunks["\(cx + dx)_\(cz + dz)"]
                else { continue }
                enc.setVertexBuffer(chunk.0, offset: 0, index: 0)
                enc.drawPrimitives(type: .triangle, vertexStart: 0,
                                   vertexCount: chunk.1)
                drawCalls += 1; triangles += chunk.1 / 3
            }
        }
    }
    func collectInstances() -> [String: [Instance]] {
        var out: [String: [Instance]] = [:]
        func add(_ key: String, _ inst: Instance) { out[key, default: []].append(inst) }
        let viewR = game.governor.tuneStep >= 2 ? 2400.0 : 3400.0
        // props near camera (chunked 800u, frustum-ish distance cull)
        let ccx = Int(floor(camPos.x / 800)), ccz = Int(floor(camPos.z / 800))
        let cr = Int(viewR / 800) + 1
        for gx in (ccx - cr)...(ccx + cr) {
            for gz in (ccz - cr)...(ccz + cr) {
                for p in game.propsByChunk[Game.chunkKey(gx, gz)] ?? [] {
                    if game.destroyedProps.contains(p.id) { continue }
                    let dx = p.x - camPos.x, dz = p.z - camPos.z
                    if dx * dx + dz * dz > viewR * viewR { continue }
                    if p.kind == "building" {
                        add("building", Instance(
                            model: mat4Yaw(p.rotY, SIMD3(p.x, p.y, p.z),
                                           p.w, p.top - p.y, p.w * 0.85),
                            color: col3(p.color), kind: 1))
                    } else if p.kind == "tower" {
                        add("tower", Instance(
                            model: mat4Yaw(0, SIMD3(p.x, p.y, p.z), 1, 1, 1),
                            color: SIMD3(1, 1, 1), kind: 0))
                    } else {
                        add(p.kind, Instance(
                            model: mat4Yaw(p.rotY, SIMD3(p.x, p.y - 1, p.z),
                                           p.scale, p.scale, p.scale),
                            color: col3(p.color), kind: 0))
                    }
                }
            }
        }
        // dynamic trees (rigid-body blasts)
        for t in game.dynTrees {
            let q = simd_quatd(angle: t.ang.x, axis: SIMD3(1, 0, 0))
                * simd_quatd(angle: t.ang.z, axis: SIMD3(0, 0, 1))
            add(t.kind, Instance(model: mat4(q, t.pos, t.scale),
                                 color: col3(t.color), kind: 0))
        }
        // player jet (hidden in cockpit)
        if game.cameraMode != 1 || game.screen != .flying {
            let jet = game.jetDef, skin = game.skinDef
            let key = "jet_\(jet.id)_\(skin.id)"
            _ = key
            add("playerJet", Instance(
                model: mat4(game.player.quat, game.player.pos,
                            jet.shape.scale),
                color: SIMD3(1, 1, 1), kind: 0))
        }
        // enemies
        for e in game.enemies where !e.dead {
            if e.kind == "ace", let b = e.bounty {
                add("aceJet", Instance(
                    model: mat4(e.quat, e.pos, 1.06),
                    color: SIMD3(1, 1, 1), kind: 0))
                _ = b
            } else {
                add("drone_\(e.color)", Instance(
                    model: mat4(e.quat, e.pos, 1), color: SIMD3(1, 1, 1),
                    kind: 0))
            }
        }
        if let tr = game.transport, !tr.dead {
            add("transport", Instance(model: mat4(tr.quat, tr.pos, 1.9),
                                      color: SIMD3(1, 1, 1), kind: 0))
        }
        for g in game.groundTargets where !g.dead {
            add("ground_\(g.kind)", Instance(
                model: mat4Yaw(g.rotY, SIMD3(g.pos.x, g.baseY, g.pos.z), 1, 1, 1),
                color: SIMD3(1, 1, 1), kind: 0))
        }
        for ring in game.rings where !ring.done {
            add("ring", Instance(
                model: mat4Yaw(ring.heading, ring.pos, 1, 1, 1),
                color: col3(0xffc456), kind: 0))
        }
        for pk in game.pickups {
            let q = simd_quatd(angle: game.elapsed * 2.4, axis: SIMD3(0, 1, 0))
            add("pickup", Instance(model: mat4(q, pk.pos, 1),
                                   color: col3(0x35e065), kind: 0))
        }
        for b in game.bullets {
            let dir = simd_normalize(b.vel)
            let q = game.lookQuat(from: SIMD3<Double>(repeating: 0), to: dir)
            add("bullet", Instance(
                model: mat4(q, b.pos, 1),
                color: b.friendly ? col3(0xffd98a) : col3(0xff7a5c), kind: 0))
        }
        for m in game.missiles {
            add("missile", Instance(model: mat4(m.quat, m.pos, 1),
                                    color: SIMD3(1, 1, 1), kind: 0))
        }
        for rb in game.rubble {
            if hypot(rb.pos.x - camPos.x, rb.pos.z - camPos.z) > 2200 { continue }
            let q = simd_quatd(angle: rb.rot, axis: SIMD3(0.4, 0.8, 0.2))
            add("rubble", Instance(model: mat4(q, rb.pos, rb.scale),
                                   color: col3(0x6e5a44), kind: 0))
        }
        // clouds
        for c in game.clouds {
            if hypot(c.pos.x - camPos.x, c.pos.z - camPos.z) > 6500 { continue }
            add("cloud", Instance(
                model: mat4Yaw(0, c.pos, c.scale, c.scale * 0.32, c.scale),
                color: SIMD3(1, 1, 1), kind: 0))
        }
        return out
    }
    func meshForKey(_ key: String) -> (MTLBuffer, Int) {
        switch key {
        case "building":
            return mesh(key) { var m = MeshBuilder()
                m.box(cx: 0, cy: 0.5, cz: 0, sx: 1, sy: 1, sz: 1,
                      col: SIMD3(1, 1, 1)); return m }
        case "playerJet":
            let jet = game.jetDef, skin = game.skinDef
            return mesh("jet_\(jet.id)_\(skin.id)") {
                buildJetMesh(body: skin.body ?? jet.color,
                             accent: skin.accent ?? jet.accent,
                             shape: jet.shape)
            }
        case "aceJet":
            let ace = game.enemies.first { $0.kind == "ace" && !$0.dead }
            let b = ace?.bounty
            return mesh("ace_\(b?.id ?? "x")") {
                buildJetMesh(body: 0x2c3440, accent: b?.color ?? 0xff5348,
                             shape: JetDef.Shape(sweep: 0.7, span: 1.05,
                                 twin: true, delta: false, canard: true,
                                 scale: 1))
            }
        case "transport":
            return mesh(key) {
                buildJetMesh(body: 0x8a97a5, accent: 0x35e065,
                             shape: JetDef.Shape(sweep: 0.3, span: 1.5,
                                 twin: true, delta: false, canard: false,
                                 scale: 1))
            }
        case "ring":
            return mesh(key) { var m = MeshBuilder()
                let seg = 26
                for i in 0..<seg {
                    let a0 = Float(i) / Float(seg) * .pi * 2
                    let a1 = Float(i + 1) / Float(seg) * .pi * 2
                    let r: Float = 30
                    m.quad(SIMD3(cos(a0) * (r - 1.6), sin(a0) * (r - 1.6), 0),
                           SIMD3(cos(a1) * (r - 1.6), sin(a1) * (r - 1.6), 0),
                           SIMD3(cos(a1) * (r + 1.6), sin(a1) * (r + 1.6), 0),
                           SIMD3(cos(a0) * (r + 1.6), sin(a0) * (r + 1.6), 0),
                           SIMD3(1, 1, 1))
                }
                return m }
        case "pickup":
            return mesh(key) { var m = MeshBuilder()
                m.cone(cx: 0, cy: 0, cz: 0, r: 3.4, h: 5,
                       col: SIMD3(1, 1, 1), seg: 6)
                m.cone(cx: 0, cy: 0, cz: 0, r: 3.4, h: -5,
                       col: SIMD3(1, 1, 1), seg: 6)
                return m }
        case "bullet":
            return mesh(key) { var m = MeshBuilder()
                m.box(cx: 0, cy: 0, cz: 0, sx: 0.32, sy: 0.32, sz: 5.5,
                      col: SIMD3(1, 1, 1)); return m }
        case "missile":
            return mesh(key) { var m = MeshBuilder()
                m.cyl(cx: 0, cy: 0, cz: -2.6, r0: 0.02, r1: 0.34, h: 5.2,
                      col: col3(0xdfe6ee), seg: 8, axis: SIMD3(0, 0, 1))
                m.box(cx: 0, cy: 0, cz: 2.2, sx: 1.7, sy: 0.09, sz: 0.8,
                      col: col3(0xff5348))
                m.box(cx: 0, cy: 0, cz: 2.2, sx: 0.09, sy: 1.7, sz: 0.8,
                      col: col3(0xff5348))
                return m }
        case "rubble":
            return mesh(key) { var m = MeshBuilder()
                m.sphere(cx: 0, cy: 0, cz: 0, r: 0.62, col: SIMD3(1, 1, 1),
                         sy: 0.7); return m }
        case "cloud":
            return mesh(key) { var m = MeshBuilder()
                m.sphere(cx: 0, cy: 0, cz: 0, r: 1, col: SIMD3(1, 1, 1), sy: 0.5)
                m.sphere(cx: 0.7, cy: 0.1, cz: 0.2, r: 0.7, col: SIMD3(1, 1, 1), sy: 0.5)
                m.sphere(cx: -0.7, cy: 0.05, cz: -0.15, r: 0.75,
                         col: SIMD3(1, 1, 1), sy: 0.5)
                return m }
        default:
            if key.hasPrefix("drone_") {
                let color = Int(key.dropFirst(6)) ?? 0xff5348
                return mesh(key) { buildDroneMesh(color: color) }
            }
            if key.hasPrefix("ground_") {
                return mesh(key) { buildGroundMesh(kind: String(key.dropFirst(7))) }
            }
            return mesh(key) { buildPropMesh(kind: key) }
        }
    }
    func drawInstances(_ enc: MTLRenderCommandEncoder,
                       uniforms u: inout Uniforms, shadow: Bool) {
        enc.setVertexBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 1)
        if !shadow {
            enc.setFragmentBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 1)
        }
        let slot = frameCount % 3
        for (key, all) in frameGroups {
            if key == "cloud" && shadow { continue }
            var insts = all
            if shadow {  // shadow camera radius 950: only near instances
                let fx = game.player.pos.x, fz = game.player.pos.z
                insts = all.filter {
                    let t = $0.model.columns.3
                    let dx = Double(t.x) - fx, dz = Double(t.z) - fz
                    return dx * dx + dz * dz < 1250 * 1250
                }
                if insts.isEmpty { continue }
            }
            let m = meshForKey(key)
            let buf = insts.withUnsafeBytes {
                reusableBuffer(slot: slot, key: key + (shadow ? "_s" : ""),
                               bytes: $0.baseAddress!, length: $0.count)
            }
            enc.setVertexBuffer(m.0, offset: 0, index: 0)
            enc.setVertexBuffer(buf, offset: 0, index: 2)
            enc.drawPrimitives(type: .triangle, vertexStart: 0,
                               vertexCount: m.1, instanceCount: insts.count)
            drawCalls += 1; triangles += m.1 / 3 * insts.count
        }
    }
    func drawTransparent(_ enc: MTLRenderCommandEncoder,
                         uniforms u: inout Uniforms) {
        var discs: [Instance] = []
        // crater flood discs at capped source level
        for c in Core.craters {
            guard let lvl = c.waterLevel else { continue }
            discs.append(Instance(
                model: mat4Yaw(0, SIMD3(c.x, lvl + 0.4, c.z),
                               c.r * 0.96, 1, c.r * 0.96),
                color: SIMD3(1, 1, 1), kind: 2))
        }
        // blob shadows under flyers
        func blob(_ p: SIMD3<Double>, _ r: Double) {
            let gy = max(Core.heightAt(p.x, p.z), Core.biome().water) + 1.2
            if p.y - gy > 420 { return }
            discs.append(Instance(
                model: mat4Yaw(0, SIMD3(p.x, gy, p.z), r, 1, r),
                color: SIMD3(1, 1, 1), kind: 3))
        }
        if !game.player.dead { blob(game.player.pos, 15) }
        for e in game.enemies where !e.dead { blob(e.pos, 13) }
        if discs.isEmpty { return }
        let disc = mesh("disc") { var m = MeshBuilder()
            let seg = 22
            for i in 0..<seg {
                let a0 = Float(i) / Float(seg) * .pi * 2
                let a1 = Float(i + 1) / Float(seg) * .pi * 2
                m.tri(SIMD3(0, 0, 0), SIMD3(cos(a1), 0, sin(a1)),
                      SIMD3(cos(a0), 0, sin(a0)), SIMD3(1, 1, 1))
            }
            return m }
        let buf = discs.withUnsafeBytes {
            reusableBuffer(slot: frameCount % 3, key: "discs",
                           bytes: $0.baseAddress!, length: $0.count)
        }
        enc.setVertexBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 1)
        enc.setFragmentBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 1)
        enc.setVertexBuffer(disc.0, offset: 0, index: 0)
        enc.setVertexBuffer(buf, offset: 0, index: 2)
        enc.drawPrimitives(type: .triangle, vertexStart: 0,
                           vertexCount: disc.1, instanceCount: discs.count)
        drawCalls += 1; triangles += disc.1 / 3 * discs.count
    }
    func drawParticles(_ enc: MTLRenderCommandEncoder,
                       uniforms u: inout Uniforms) {
        var parts: [ParticleInst] = []
        parts.reserveCapacity(game.particles.count + 64)
        for p in game.particles {
            let frac = max(0, p.life / max(p.maxLife, 0.01))
            var alpha: Float = Float(frac)
            var col = p.color
            switch p.mode {
            case "smoke": alpha *= 0.42
            case "fire":
                col = SIMD3(1, 0.45 + 0.4 * Float(frac), 0.12)
                alpha *= 0.9
            default: alpha *= 0.95
            }
            // screen-size cap: shrink far particles' world size growth
            let d = simd_length(p.pos - camPos)
            let size = Float(min(p.size, 2 + d * 0.012))
            parts.append(ParticleInst(
                pos: SIMD3<Float>(Float(p.pos.x), Float(p.pos.y), Float(p.pos.z)),
                size: size,
                color: SIMD4(col.x, col.y, col.z, alpha)))
        }
        // afterburner flame
        let pl = game.player
        if game.screen == .flying && !pl.dead {
            let tail = pl.pos - pl.fwd() * 7.6
            let flame = pl.boosting ? 5.2 : 2.6
            parts.append(ParticleInst(
                pos: SIMD3<Float>(Float(tail.x), Float(tail.y), Float(tail.z)),
                size: Float(flame * (0.9 + Double.random(in: 0...0.25))),
                color: SIMD4(1, pl.boosting ? 0.62 : 0.5, 0.18, 0.85)))
            parts.append(ParticleInst(
                pos: SIMD3<Float>(Float(tail.x), Float(tail.y), Float(tail.z)),
                size: Float(flame * 0.55),
                color: SIMD4(1, 0.85, 0.5, 0.9)))
        }
        if parts.isEmpty { return }
        let buf = parts.withUnsafeBytes {
            reusableBuffer(slot: frameCount % 3, key: "parts",
                           bytes: $0.baseAddress!, length: $0.count)
        }
        enc.setRenderPipelineState(partPipe)
        enc.setDepthStencilState(depthReadState)
        enc.setVertexBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 1)
        enc.setVertexBuffer(buf, offset: 0, index: 2)
        enc.drawPrimitives(type: .triangleStrip, vertexStart: 0,
                           vertexCount: 4, instanceCount: parts.count)
        drawCalls += 1; triangles += 2 * parts.count
    }
}
