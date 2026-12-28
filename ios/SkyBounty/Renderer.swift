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
    var skySun: SIMD3<Float>; var pad2: Float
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
    float3 skySun; float pad2;
};
struct VIn { float3 pos [[attribute(0)]]; float3 nrm [[attribute(1)]];
             float3 col [[attribute(2)]]; };
struct VOut { float4 clip [[position]]; float3 world; float3 nrm;
              float3 col; float3 local; float kind; float4 shadowPos; };
struct Instance { float4x4 model; float3 color; float kind; };
// Three.js ACESFilmicToneMapping (tonemapping_pars_fragment) port.
float3 rrtFit(float3 v) {
    float3 a = v * (v + 0.0245786) - 0.000090537;
    float3 b = v * (0.983729 * v + 0.4329510) + 0.238081;
    return a / b;
}
float3 acesFilmic(float3 color, float exposure) {
    const float3x3 inMat = float3x3(
        float3(0.59719, 0.07600, 0.02840),
        float3(0.35458, 0.90834, 0.13383),
        float3(0.04823, 0.01566, 0.83777));
    const float3x3 outMat = float3x3(
        float3( 1.60475, -0.10208, -0.00327),
        float3(-0.53108,  1.10813, -0.07276),
        float3(-0.07367, -0.00605,  1.07602));
    color *= exposure / 0.6;
    color = inMat * color;
    color = rrtFit(color);
    color = outMat * color;
    return saturate(color);
}
float3 finish(float3 lin, float3 world, constant Uniforms &u) {
    float d = length(world - u.camPos);
    float f = smoothstep(u.fogNear, u.fogFar, d);
    lin = mix(lin, u.fogColor, f);
    return pow(acesFilmic(lin, u.exposure), float3(1.0 / 2.2));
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
float hash21(float2 p) {
    return fract(sin(dot(p, float2(127.1, 311.7))) * 43758.5453);
}
float vnoise2(float2 p) {
    float2 i = floor(p), f = fract(p);
    f = f * f * (3 - 2 * f);
    return mix(mix(hash21(i), hash21(i + float2(1, 0)), f.x),
               mix(hash21(i + float2(0, 1)), hash21(i + float2(1, 1)), f.x), f.y);
}
fragment float4 f_main(VOut in [[stage_in]], constant Uniforms &u [[buffer(1)]],
                       depth2d<float> smap [[texture(0)]],
                       sampler ss [[sampler(0)]]) {
    float3 albedo = pow(max(in.col, 0.0), float3(2.2));
    // procedural stand-in for web detailTex (terrain, rocks) / barkTex
    // (trees, mesas): multiplies albedo in linear space.
    if (in.kind < 0.5) {
        float2 dp = in.world.xz;
        float d = 0.80 + (vnoise2(dp * 0.045) - 0.5) * 0.20
                       + (vnoise2(dp * 0.33) - 0.5) * 0.16
                       + (hash21(floor(dp * 1.7)) - 0.5) * 0.05;
        albedo *= pow(clamp(d, 0.25, 1.0), 2.2);
    } else if (in.kind > 3.5) {
        float d = 0.74 + (vnoise2(in.local.xz * 0.5 + in.local.y * 0.7) - 0.5) * 0.34;
        albedo *= pow(clamp(d, 0.25, 1.0), 2.2);
    }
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
    // rim directional light 0x9fc4ff @ 0.5 from (1200,500,1400) (linear)
    float3 rimCol = pow(float3(0.6235, 0.7686, 1.0), float3(2.2)) * 0.5;
    float ndr = max(dot(n, normalize(float3(1200.0, 500.0, 1400.0))), 0.0);
    float sh = shadowFactor(in, u, smap, ss);
    const float INV_PI = 0.318309886;
    float3 lin = albedo * (hemi + u.sunColor * ndl * sh + rimCol * ndr) * INV_PI;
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
    float3 lin = col * 1.1 + u.sunColor * spec;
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
fragment float4 f_sky(SOut in [[stage_in]], constant Uniforms &u [[buffer(1)]]) {
    float4 far4 = u.invVP * float4(in.ndc, 1, 1);
    float3 dir = normalize(far4.xyz / far4.w - u.camPos);
    // Web skyMat shader (v2.9.4): inputs are linear Color values and the
    // raw ShaderMaterial output is written without tone mapping.
    float h = dir.y;
    float3 c = h > 0.16 ? mix(u.skyMid, u.skyTop, smoothstep(0.16, 0.72, h))
                        : mix(u.skyHor, u.skyMid, smoothstep(-0.05, 0.16, h));
    float s = max(dot(dir, normalize(u.sunDir)), 0.0);
    c += u.skySun * (pow(s, 600.0) * 2.4 + pow(s, 24.0) * 0.45
                     + pow(s, 4.0) * 0.14);
    float2 cp = dir.xz / (abs(h) + 0.28);
    float cir = vnoise2(cp * 2.6 + float2(3.7, 1.3)) * 0.6
              + vnoise2(cp * 6.1) * 0.4;
    c = mix(c, float3(1.0), smoothstep(0.58, 0.92, cir)
            * smoothstep(0.14, 0.5, h) * 0.32);
    c = mix(c, u.skyHor, (1.0 - smoothstep(-0.04, 0.14, h)) * 0.55);
    return float4(c, 1.0);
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
    float3 lin = col * 1.12 + u.sunColor * (spec * 0.9 + glitter)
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
                         col: SIMD3<Float>, sy: Float = 1,
                         lat: Int = 6, lon: Int = 9) {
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
func lin3(_ hex: Int) -> SIMD3<Float> {
    let c = Core.hex(hex)
    return SIMD3(pow(c.x, 2.2), pow(c.y, 2.2), pow(c.z, 2.2))
}
func lin3(_ c: SIMD3<Float>) -> SIMD3<Float> {
    SIMD3(pow(c.x, 2.2), pow(c.y, 2.2), pow(c.z, 2.2))
}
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
    // Tree meshes match the JS treeGeometry(kind) dimensions (world units,
    // instanced at 0.75..2.05 scale) so silhouettes and heights match web.
    case "pine", "fir":
        let trunkH: Float = 4.6
        m.cyl(cx: 0, cy: 0, cz: 0, r0: 0.78, r1: 0.34, h: trunkH,
              col: col3(0x5a4230), seg: 6)
        m.cone(cx: 0, cy: -0.15, cz: 0, r: 1.35, h: 1.9,
               col: col3(0x4a3826), seg: 6)
        let layers: [(Float, Float, Float)] = kind == "pine"
            ? [(6.6, 8.5, 7.6), (5.4, 7.6, 11.4), (4.0, 6.6, 15.0), (2.5, 5.4, 18.2)]
            : [(4.6, 12, 9.6), (3.5, 10, 14.6), (2.2, 7.6, 19.0)]
        let shades: [Float] = [0.87, 1.0, 0.93, 0.97]
        for (li, l) in layers.enumerated() {
            m.cone(cx: 0, cy: l.2 - l.1 / 2, cz: 0, r: l.0, h: l.1,
                   col: white * shades[li % 4], seg: 8)
        }
        let topY = layers.last?.2 ?? 19
        m.cone(cx: 0, cy: topY + 2.1, cz: 0, r: 0.8, h: 2.6,
               col: white, seg: 6)
    case "round":
        m.cyl(cx: 0, cy: 0, cz: 0, r0: 0.78, r1: 0.34, h: 5.6,
              col: col3(0x5a4230), seg: 6)
        m.cone(cx: 0, cy: -0.15, cz: 0, r: 1.35, h: 1.9,
               col: col3(0x4a3826), seg: 6)
        let blobs: [(Float, Float, Float, Float, Float)] = [
            (0, 10.4, 0, 6.4, 1.0), (3.8, 8.6, 1.8, 4.3, 0.89),
            (-3.6, 8.9, -1.4, 4.0, 0.95), (0.8, 12.6, -2.6, 3.7, 0.85),
            (-1.8, 7.8, 3.4, 3.3, 0.93)]
        for bl in blobs {
            m.sphere(cx: bl.0, cy: bl.1, cz: bl.2, r: bl.3,
                     col: white * bl.4, sy: 0.84, lat: 4, lon: 6)
        }
    case "cactus":
        m.cyl(cx: 0, cy: 0, cz: 0, r0: 1.05, r1: 0.85, h: 9.5,
              col: white, seg: 8)
        m.sphere(cx: 0, cy: 9.5, cz: 0, r: 0.85, col: shade(white, 0.95),
                 sy: 0.75, lat: 5, lon: 8)
        for (sx, by, bh) in [(Float(1), Float(5.6), Float(2.6)),
                             (Float(-1), Float(6.8), Float(2.1))] {
            m.cyl(cx: sx * 0.6, cy: by, cz: 0, r0: 0.42, r1: 0.42, h: 1.7,
                  col: shade(white, 0.91), seg: 7, axis: SIMD3(sx, 0, 0))
            m.cyl(cx: sx * 2.25, cy: by - 0.3, cz: 0, r0: 0.48, r1: 0.42,
                  h: bh, col: white, seg: 7)
            m.sphere(cx: sx * 2.25, cy: by + bh - 0.3, cz: 0, r: 0.42,
                     col: shade(white, 0.95), sy: 0.9)
        }
    case "dead":
        m.cyl(cx: 0, cy: 0, cz: 0, r0: 0.72, r1: 0.22, h: 10.5,
              col: col3(0x8a7d6e), seg: 6)
        m.cone(cx: 0, cy: -0.15, cz: 0, r: 1.25, h: 1.7,
               col: col3(0x6e6052), seg: 7)
        for db in 0..<5 {
            let by = Float(5.4 + Double(db) * 0.95)
            let len = Float(4.6 - Double(db) * 0.5) * 0.62
            let ang = Float(db) * 2.35 + 0.6
            m.cyl(cx: 0, cy: by, cz: 0, r0: 0.17, r1: 0.05, h: len,
                  col: col3(0x7d6f60), seg: 5,
                  axis: SIMD3(cos(ang), 0.85, sin(ang)))
        }
        m.cyl(cx: 0, cy: 9.6, cz: 0, r0: 0.13, r1: 0.03, h: 0.35,
              col: col3(0x8a7d6e), seg: 5, axis: SIMD3(0.7, 1, 0.2))
    case "mesa":
        m.cyl(cx: 0, cy: 0, cz: 0, r0: 1.0, r1: 0.68, h: 1.0,
              col: white, seg: 8)
        m.cyl(cx: 0, cy: 0.97, cz: 0, r0: 0.68, r1: 0.7, h: 0.1,
              col: shade(white, 0.93), seg: 8)
    case "tower":
        m.cyl(cx: 0, cy: 0, cz: 0, r0: 15, r1: 8.5, h: 240,
              col: col3(0xd8dee6), seg: 10)
        m.cyl(cx: 0, cy: 240, cz: 0, r0: 11, r1: 9, h: 26,
              col: col3(0x2a4a66), seg: 10)
        m.cyl(cx: 0, cy: 266, cz: 0, r0: 2.2, r1: 0.4, h: 34,
              col: col3(0x39424e), seg: 7)
        m.sphere(cx: 0, cy: 302, cz: 0, r: 2.4, col: col3(0xff3b30))
        m.box(cx: 0, cy: 14, cz: 0, sx: 46, sy: 28, sz: 46, col: col3(0xb9c2cc))
    default: // rock: normalized DodecahedronGeometry(7) jittered (r=0.5)
        m.sphere(cx: 0, cy: 0, cz: 0, r: 0.5, col: white, sy: 0.72,
                 lat: 4, lon: 6)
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
    struct TerrainChunk {
        var buf: MTLBuffer; var count: Int; var seg: Int; var isNear: Bool
        var cx: Double; var cz: Double
    }
    var terrainChunks: [String: TerrainChunk] = [:]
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
    struct ReadyChunk {
        var key: String; var verts: [Float]; var wk: String; var gen: Int
        var seg: Int; var isNear: Bool; var cx: Double; var cz: Double
    }
    var pendingChunks: Set<String> = []
    var readyChunks: [ReadyChunk] = []
    var terrainGen = 0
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
    // Terrain chunk 800u centered on multiples of 800 (web CHUNK grid),
    // near/mid segment counts per device tier; far mesh whole map.
    static func chunkVerts(gcx: Int, gcz: Int, seg: Int,
                           craters: [Crater]) -> [Float] {
        let size = 800.0
        let x0 = Double(gcx) * size - size / 2
        let z0 = Double(gcz) * size - size / 2
        let step = size / Double(seg)
        var hs = [Double](repeating: 0, count: (seg + 1) * (seg + 1))
        for i in 0...seg { for j in 0...seg {
            hs[i * (seg + 1) + j] = Core.heightAt(
                x0 + Double(i) * step, z0 + Double(j) * step, craters: craters)
        } }
        func H(_ i: Int, _ j: Int) -> Double {
            hs[max(0, min(seg, i)) * (seg + 1) + max(0, min(seg, j))]
        }
        // Per-vertex colors + smoothed normals (web colorChunkRow: slope
        // from forward height deltas * 16/step, colors interpolated).
        let nv = (seg + 1) * (seg + 1)
        var cols = [SIMD3<Float>](repeating: .zero, count: nv)
        var nrms = [SIMD3<Float>](repeating: .zero, count: nv)
        for i in 0...seg {
            for j in 0...seg {
                let h = H(i, j)
                let slope = (abs(H(min(seg, i + 1), j) - h)
                    + abs(H(i, min(seg, j + 1)) - h)) * (16.0 / step)
                cols[i * (seg + 1) + j] = Core.terrainColorAt(
                    x0 + Double(i) * step, z0 + Double(j) * step, h, slope,
                    craters: craters)
                let hl = H(max(0, i - 1), j), hr = H(min(seg, i + 1), j)
                let hd = H(i, max(0, j - 1)), hu = H(i, min(seg, j + 1))
                let dx = Double(max(1, min(seg, i + 1)) - max(0, i - 1)) * step
                let dz = Double(max(1, min(seg, j + 1)) - max(0, j - 1)) * step
                let nx = (hl - hr) / dx, nz = (hd - hu) / dz
                let il = 1.0 / sqrt(nx * nx + 1 + nz * nz)
                nrms[i * (seg + 1) + j] = SIMD3(Float(nx * il), Float(il), Float(nz * il))
            }
        }
        var verts: [Float] = []
        verts.reserveCapacity(seg * seg * 2 * 27)
        func put(_ i: Int, _ j: Int) {
            let idx = i * (seg + 1) + j
            let n = nrms[idx], c = cols[idx]
            verts.append(contentsOf: [
                Float(x0 + Double(i) * step), Float(H(i, j)),
                Float(z0 + Double(j) * step),
                n.x, n.y, n.z, c.x, c.y, c.z])
        }
        for i in 0..<seg {
            for j in 0..<seg {
                put(i, j); put(i, j + 1); put(i + 1, j)
                put(i + 1, j); put(i, j + 1); put(i + 1, j + 1)
            }
        }
        return verts
    }
    func installChunk(_ r: ReadyChunk) {
        let buf = device.makeBuffer(bytes: r.verts,
            length: max(4, r.verts.count * 4), options: .storageModeShared)!
        terrainChunks[r.key] = TerrainChunk(
            buf: buf, count: r.verts.count / 9, seg: r.seg, isNear: r.isNear,
            cx: r.cx, cz: r.cz)
        if terrainChunks.count > 160 {  // evict farthest, never nuke all
            let sorted = terrainChunks.sorted { a, b2 in
                let da = hypot(a.value.cx - camPos.x, a.value.cz - camPos.z)
                let db = hypot(b2.value.cx - camPos.x, b2.value.cz - camPos.z)
                return da > db
            }
            for kv in sorted.prefix(terrainChunks.count - 140) {
                terrainChunks.removeValue(forKey: kv.key)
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
    func bumpTerrainGen() {
        terrainGen += 1
        pendingChunks.removeAll()
        readyLock.lock(); readyChunks.removeAll(); readyLock.unlock()
    }
    func checkWorld() {
        let cfg = Core.worldCfg
        let key = "\(cfg.biome)_\(cfg.seed)_\(cfg.time)_\(cfg.weather)"
        if key != worldKey {
            worldKey = key
            terrainChunks = [:]
            bumpTerrainGen()
            buildFarTerrain()
            craterCount = Core.craters.count
        }
        if Core.craters.count != craterCount {
            // rebuild chunks touched by new craters
            let fresh = Core.craters.suffix(max(0, Core.craters.count - craterCount))
            for c in fresh {
                let ext = c.r * 1.75 + 400
                let g0x = Int(((c.x - ext) / 800).rounded(.down))
                let g1x = Int(((c.x + ext) / 800).rounded(.up))
                let g0z = Int(((c.z - ext) / 800).rounded(.down))
                let g1z = Int(((c.z + ext) / 800).rounded(.up))
                for gx in g0x...g1x { for gz in g0z...g1z {
                    let cx = Double(gx) * 800, cz = Double(gz) * 800
                    if hypot(cx - c.x, cz - c.z) <= ext + 570 {
                        terrainChunks.removeValue(forKey: "\(gx)_\(gz)")
                    }
                } }
            }
            bumpTerrainGen()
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
        game.governor.quality = game.save.settings.quality
        game.governor.deviceTier = game.save.settings.deviceTier
        game.governor.fpsCap = game.save.settings.fpsCap
        game.governor.record(frameMs: frameDt * 1000,
                             flying: game.screen == .flying)
        // Frame rate cap setting (web targetFps: Auto follows display rate;
        // Low Power-style adaptive quality is silent, no pop-up).
        let want = Int(game.governor.targetFps.rounded())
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
        let sf = streamFocus()
        let scatterBudget = (game.screen == .menu || game.screen == .summary)
            ? 4.0 : game.governor.jobBudgetMs
        game.pumpScatter(focusX: sf.0, focusZ: sf.1,
                         radius: game.governor.midR + 320,
                         budgetMs: scatterBudget)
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
        // Web v2.9.4 cinematic menu camera (~8083): jet orbits (-300,320)
        // radius 300 at menuY = max(360, h+250) with bob; camera orbits 27u
        // from the jet, fov 55. Summary orbits the last jet position.
        if game.screen == .menu {
            let t = game.elapsed * 0.11
            let cx = -300.0, cz = 320.0
            let menuY = max(360, Core.heightAt(cx, cz) + 250)
            let jp = SIMD3(cx + cos(t * 0.7) * 300,
                           menuY + sin(game.elapsed * 0.23) * 30,
                           cz + sin(t * 0.7) * 300)
            p.pos = jp
            let ahead = SIMD3(cx + cos(t * 0.7 + 0.4) * 300, menuY,
                              cz + sin(t * 0.7 + 0.4) * 300)
            var f = ahead - jp
            let len = max(0.001, simd_length(f))
            f /= len
            let q = simd_quatd(from: SIMD3(0, 0, -1), to: f)
            p.quat = simd_normalize(q * simd_quatd(angle: 0.42,
                                                   axis: SIMD3(0, 0, 1)))
            camPos = jp + SIMD3(cos(t) * 27,
                                8 + sin(game.elapsed * 0.17) * 4,
                                sin(t) * 27)
            camQuat = game.lookQuat(from: camPos, to: jp + SIMD3(0, 1, 0))
            fov += (55 - fov) * min(1, dt * 3)
            return
        }
        if game.screen == .summary {
            let t = game.elapsed * 0.11
            camPos = p.pos + SIMD3(cos(t) * 27,
                                   8 + sin(game.elapsed * 0.17) * 4,
                                   sin(t) * 27)
            camQuat = game.lookQuat(from: camPos, to: p.pos + SIMD3(0, 1, 0))
            fov += (55 - fov) * min(1, dt * 3)
            return
        }
        if game.screen != .flying && game.screen != .pause {
            // Objectives / pause / menus other than .menu keep flight camera.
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
        let gov = game.governor
        let midR = gov.midR
        let fogNear = midR * (haze ? 0.2 : 0.48)
        let fogFar = midR * (haze ? 0.78 : 1.16)
        // region fog / water tint blend (web updateRegionFx)
        let px = game.player.pos.x, pz = game.player.pos.z
        let reg = Core.regionAt(px, pz)
        let radial = Core.regionWeights(px, pz)["radial"] ?? 0
        let b = Core.biome(), bc = Core.biomeCol()
        let rc = Core.REGIONS[reg] ?? Core.REGIONS["forest"]!
        let fogLin = simd_mix(
            simd_mix(lin3(tod.fog), lin3(rc.fog),
                     SIMD3(repeating: Float(min(1, radial * 0.6)))),
            lin3(tod.hor), SIMD3(repeating: 0.42))
        let deepLin = simd_mix(lin3(bc.deep), lin3(rc.deep),
                               SIMD3(repeating: Float(min(1, radial * 0.75))))
        let shallowLin = simd_mix(lin3(bc.shallow), lin3(rc.shallow),
                                  SIMD3(repeating: Float(min(1, radial * 0.75))))
        // shadow camera follows player, sun-direction offset, texel-snapped
        let focus = game.player.pos
        let shadowR = max(1.0, gov.shadowBox)
        let sx = (focus.x / 8).rounded() * 8, sz = (focus.z / 8).rounded() * 8
        let fc = SIMD3(sx, focus.y, sz)
        let sunPos = fc + sun * 2800
        let shadowView = lookAt(eye: sunPos, target: fc, up: SIMD3(0, 1, 0))
        let shadowProj = simd_float4x4(columns: (
            SIMD4(Float(1 / shadowR), 0, 0, 0),
            SIMD4(0, Float(1 / shadowR), 0, 0),
            SIMD4(0, 0, Float(-2.0 / 5500.0), 0),
            SIMD4(0, 0, Float(-(5600 + 100) / (5600 - 100)), 1)))
        return Uniforms(
            vp: vp, shadowVP: shadowProj * shadowView, invVP: simd_inverse(vp),
            camPos: SIMD3<Float>(Float(camPos.x), Float(camPos.y), Float(camPos.z)),
            time: Float(game.elapsed),
            sunDir: SIMD3<Float>(Float(sun.x), Float(sun.y), Float(sun.z)),
            exposure: Float(tod.exp),
            sunColor: lin3(tod.sun) * Float(tod.sunI),
            fogNear: Float(fogNear),
            fogColor: fogLin, fogFar: Float(fogFar),
            hemiSky: lin3(0xcfe4fa) * Float(tod.hemi),
            shadowOn: gov.shadowOn ? 1 : 0,
            hemiGround: lin3(0x5a6a4e) * Float(tod.hemi),
            waterY: Float(b.water),
            skyTop: lin3(tod.top), skyMidA: 0,
            skyMid: lin3(tod.mid), skyHorA: 0,
            skyHor: lin3(tod.hor), haze: haze ? 0.85 : 0.45,
            deepCol: deepLin, shallowColA: 0,
            shallowCol: shallowLin, pad: 0,
            skySun: lin3(tod.sun), pad2: 0)
    }
    /// Streaming focus (web streamTerrain): menu looks at the menu valley
    /// centre; flight preloads up to 1000u ahead of heading/velocity.
    func streamFocus() -> (Double, Double) {
        if game.screen == .menu { return (-300, 320) }
        let p = game.player.pos
        var fx = p.x, fz = p.z
        if game.screen == .flying || game.screen == .pause {
            let f = game.player.fwd()
            let speed = max(0, game.player.speed)
            let look = min(1000.0, speed * 2.2)
            fx += f.x * look; fz += f.z * look
        }
        return (fx, fz)
    }
    /// Install <=2 finished chunks/frame; dispatch missing chunks to the
    /// concurrent queue (far terrain covers gaps). Generation never blocks
    /// the render thread. Mirrors web v2.9.4 streamTerrain LOD/hysteresis.
    func budgetTerrainBuilds() {
        readyLock.lock()
        let ready = readyChunks; readyChunks = []
        readyLock.unlock()
        var installed = 0
        for r in ready {
            pendingChunks.remove("\(r.key):\(r.seg)")
            if r.wk == worldKey && r.gen == terrainGen && installed < 3 {
                installChunk(r); installed += 1
            }
        }
        let gov = game.governor
        let nearR = gov.nearR, midR = gov.midR
        let nearSeg = gov.nearSeg, midSeg = gov.midSeg
        let (fx, fz) = streamFocus()
        let ccx = Int((fx / 800).rounded()), ccz = Int((fz / 800).rounded())
        let reach = Int(ceil(midR / 800))
        var wanted = Set<String>()
        var requests: [(Double, Int, Int, Int, Bool)] = []
        for i in -reach...reach {
            for j in -reach...reach {
                let gx = ccx + i, gz = ccz + j
                let cx = Double(gx) * 800, cz = Double(gz) * 800
                if abs(cx) > Core.WORLD || abs(cz) > Core.WORLD { continue }
                let d = hypot(cx - fx, cz - fz)
                if d > midR + 320 { continue }
                let key = "\(gx)_\(gz)"
                wanted.insert(key)
                let cur = terrainChunks[key]
                let isNear: Bool
                if let cur, cur.isNear { isNear = d <= nearR * 1.22 }
                else { isNear = d <= nearR * 0.92 }
                let seg = isNear ? nearSeg : midSeg
                if let cur {
                    if cur.seg == seg {
                        if cur.isNear != isNear {
                            terrainChunks[key]!.isNear = isNear
                        }
                        continue
                    }
                }
                let pkey = "\(key):\(seg)"
                if !pendingChunks.contains(pkey) {
                    requests.append((d, gx, gz, seg, isNear))
                }
            }
        }
        // retention hysteresis: keep built chunks around the player
        let px = game.player.pos.x, pz = game.player.pos.z
        let retainR = midR + 800 * 1.15
        for (k, ch) in terrainChunks where !wanted.contains(k) {
            if hypot(ch.cx - px, ch.cz - pz) > retainR {
                terrainChunks.removeValue(forKey: k)
            }
        }
        let slots = min(3, max(0, 9 - pendingChunks.count))
        if slots > 0 {
            requests.sort { $0.0 < $1.0 }
            for m in requests.prefix(slots) {
                pendingChunks.insert("\(m.1)_\(m.2):\(m.3)")
                let craters = Core.craters, wk = worldKey, gen = terrainGen
                let (mx, mz, mseg, mnear) = (m.1, m.2, m.3, m.4)
                chunkQueue.async { [weak self] in
                    let verts = Renderer.chunkVerts(gcx: mx, gcz: mz, seg: mseg,
                                                    craters: craters)
                    guard let self else { return }
                    let r = ReadyChunk(
                        key: "\(mx)_\(mz)", verts: verts, wk: wk, gen: gen,
                        seg: mseg, isNear: mnear,
                        cx: Double(mx) * 800, cz: Double(mz) * 800)
                    self.readyLock.lock()
                    self.readyChunks.append(r)
                    self.readyLock.unlock()
                }
            }
        }
    }
    func drawTerrain(_ enc: MTLRenderCommandEncoder, shadow: Bool) {
        if !shadow, let far = farTerrain {
            enc.setVertexBuffer(far.0, offset: 0, index: 0)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: far.1)
            drawCalls += 1; triangles += far.1 / 3
        }
        let gov = game.governor
        if shadow {
            let fx = game.player.pos.x, fz = game.player.pos.z
            let sr = gov.shadowBox + 900
            for (_, ch) in terrainChunks {
                if hypot(ch.cx - fx, ch.cz - fz) > sr { continue }
                enc.setVertexBuffer(ch.buf, offset: 0, index: 0)
                enc.drawPrimitives(type: .triangle, vertexStart: 0,
                                   vertexCount: ch.count)
                drawCalls += 1; triangles += ch.count / 3
            }
            return
        }
        for (_, ch) in terrainChunks {
            enc.setVertexBuffer(ch.buf, offset: 0, index: 0)
            enc.drawPrimitives(type: .triangle, vertexStart: 0,
                               vertexCount: ch.count)
            drawCalls += 1; triangles += ch.count / 3
        }
    }
    func collectInstances() -> [String: [Instance]] {
        var out: [String: [Instance]] = [:]
        func add(_ key: String, _ inst: Instance) { out[key, default: []].append(inst) }
        let gov = game.governor
        let treeScale = gov.treeScale
        // buildings / tower are always resident (web buildingMeshes)
        for p in game.buildings {
            if game.destroyedProps.contains(p.id) { continue }
            if p.kind == "building" {
                add("building", Instance(
                    model: mat4Yaw(p.rotY, SIMD3(p.x, p.y, p.z),
                                   p.w, p.top - p.y, p.w * 0.85),
                    color: col3(p.color), kind: 1))
            } else if p.kind == "tower" {
                add("tower", Instance(
                    model: mat4Yaw(0, SIMD3(p.x, p.y, p.z), 1, 1, 1),
                    color: SIMD3(1, 1, 1), kind: 2))
            }
        }
        // props streamed in a circle around the streaming focus
        let viewR = gov.nearR + 620
        let (fx, fz) = streamFocus()
        let ccx = Int((fx / 800).rounded()), ccz = Int((fz / 800).rounded())
        let cr = Int(ceil(viewR / 800))
        var seen: [Int64: [String: Int]] = [:]
        for gx in (ccx - cr)...(ccx + cr) {
            for gz in (ccz - cr)...(ccz + cr) {
                let cxm = Double(gx) * 800, czm = Double(gz) * 800
                let dcx = cxm - fx, dcz = czm - fz
                if dcx * dcx + dcz * dcz > viewR * viewR { continue }
                let key = Game.chunkKey(gx, gz)
                guard let list = game.propsByChunk[key] else { continue }
                let counts = game.chunkTreeCounts[key]
                for p in list {
                    if game.destroyedProps.contains(p.id) { continue }
                    switch p.kind {
                    case "building", "tower":
                        continue
                    case "pine", "fir", "round", "cactus", "dead":
                        let total = counts?[p.kind] ?? 0
                        let limit = max(1, Int(Double(total) * treeScale))
                        let n = seen[key]?[p.kind] ?? 0
                        if n >= limit { continue }
                        if seen[key] == nil { seen[key] = [:] }
                        seen[key]![p.kind] = n + 1
                        add(p.kind, Instance(
                            model: mat4Yaw(p.rotY, SIMD3(p.x, p.y, p.z),
                                           p.scale, p.scale, p.scale),
                            color: col3(p.color), kind: 4))
                    case "rock":
                        if treeScale <= 0.32 { continue }
                        add("rock", Instance(
                            model: mat4Yaw(p.rotY, SIMD3(p.x, p.y, p.z),
                                           p.scale, p.scale * 0.72, p.scale),
                            color: col3(p.color), kind: 4))
                    case "mesa":
                        add("mesa", Instance(
                            model: mat4Yaw(p.rotY, SIMD3(p.x, p.y, p.z),
                                           p.scale, p.w, p.d),
                            color: col3(p.color), kind: 4))
                    default:
                        add(p.kind, Instance(
                            model: mat4Yaw(p.rotY, SIMD3(p.x, p.y, p.z),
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
        // clouds: web cloudData drift, count = tier clouds
        let elapsed = game.elapsed
        for c in game.clouds.prefix(gov.cloudCount) {
            var cx = (c.pos.x + elapsed * c.drift + 7900)
                .truncatingRemainder(dividingBy: 15800)
            if cx < 0 { cx += 15800 }
            cx -= 7900
            let cy = c.pos.y + sin(elapsed * 0.05 + c.seed * 40) * 6
            let d = hypot(cx - camPos.x, cy - camPos.y) + hypot(c.pos.z - camPos.z, 0)
            let d3 = simd_length(SIMD3(cx, cy, c.pos.z) - camPos)
            if d3 > 7200 || d3 < c.scale * 0.55 { continue }
            let fade = Core.smoothstep(c.scale * 0.55, c.scale * 1.7, d3)
                * (1 - Core.smoothstep(4000, 7200, d3))
            let _ = d
            add("cloud", Instance(
                model: mat4Yaw(0, SIMD3(cx, cy, c.pos.z),
                               c.scale, c.scale * 0.32, c.scale),
                color: SIMD3(repeating: Float(fade)), kind: 0))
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
