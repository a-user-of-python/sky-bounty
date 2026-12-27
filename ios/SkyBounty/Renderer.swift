import MetalKit
import simd

// Stage-1 Metal renderer: seeded terrain (golden heights), water plane,
// instanced trees/buildings, jet. Chunk resident around player, rebuilt
// only when crossing a cell; frustum/distance culling via chunk radius.
struct Vertex { var pos: SIMD4<Float>; var color: SIMD4<Float>
    init(pos: SIMD3<Float>, color: SIMD3<Float>) { self.pos = SIMD4(pos, 1); self.color = SIMD4(color, 1) } }
struct Instance { var offsetScale: SIMD4<Float>; var color: SIMD4<Float>
    init(offset: SIMD3<Float>, scale: Float, color: SIMD3<Float>) {
        offsetScale = SIMD4(offset, scale); self.color = SIMD4(color, 1) } }

let shaderSource = """
#include <metal_stdlib>
using namespace metal;
struct VIn { float4 pos; float4 color; };
struct IIn { float4 offsetScale; float4 color; };
struct Uniforms { float4x4 mvp; };
struct VOut { float4 pos [[position]]; float3 color; };
vertex VOut vmain(const device VIn* verts [[buffer(0)]],
                  const device IIn* inst [[buffer(1)]],
                  constant Uniforms& u [[buffer(2)]],
                  uint vid [[vertex_id]], uint iid [[instance_id]]) {
    VIn v = verts[vid]; IIn i = inst[iid];
    VOut o;
    o.pos = u.mvp * float4(v.pos.xyz * i.offsetScale.w + i.offsetScale.xyz, 1.0);
    o.color = v.color.xyz * i.color.xyz;
    return o;
}
fragment float4 fmain(VOut in [[stage_in]]) { return float4(in.color, 1.0); }
"""

final class Renderer: NSObject, MTKViewDelegate {
    let device: MTLDevice
    let queue: MTLCommandQueue
    let pipeline: MTLRenderPipelineState
    let depthState: MTLDepthStencilState
    let player = Player()
    var input = InputState()
    var governor: Governor
    var lastTime: CFTimeInterval = 0
    var accumulator: Double = 0
    // terrain chunk
    var terrainBuffer: MTLBuffer?; var terrainCount = 0
    var chunkCenter = SIMD2<Double>(1e9, 1e9)
    var treeBuffer: MTLBuffer?; var treeCount = 0
    var buildingBuffer: MTLBuffer?; var buildingCount = 0
    var unitBox: MTLBuffer?; var cone: MTLBuffer?; var jetBuffer: MTLBuffer?
    var jetCount = 0
    var fpsText = ""

    init?(mtkView: MTKView) {
        guard let dev = MTLCreateSystemDefaultDevice(),
              let q = dev.makeCommandQueue() else { return nil }
        device = dev; queue = q
        mtkView.device = dev
        mtkView.colorPixelFormat = .bgra8Unorm
        mtkView.depthStencilPixelFormat = .depth32Float
        mtkView.preferredFramesPerSecond = 120 // ProMotion; governor targets native Hz
        governor = Governor(nativeHz: Double(UIScreen.main.maximumFramesPerSecond))
        do {
            let lib = try dev.makeLibrary(source: shaderSource, options: nil)
            let desc = MTLRenderPipelineDescriptor()
            desc.vertexFunction = lib.makeFunction(name: "vmain")
            desc.fragmentFunction = lib.makeFunction(name: "fmain")
            desc.colorAttachments[0].pixelFormat = .bgra8Unorm
            desc.depthAttachmentPixelFormat = .depth32Float
            pipeline = try dev.makeRenderPipelineState(descriptor: desc)
        } catch { return nil }
        let dd = MTLDepthStencilDescriptor()
        dd.depthCompareFunction = .less; dd.isDepthWriteEnabled = true
        depthState = dev.makeDepthStencilState(descriptor: dd)!
        super.init()
        unitBox = makeBuffer(boxVertices())
        cone = makeBuffer(coneVertices())
        let jet = jetVertices(); jetCount = jet.count; jetBuffer = makeBuffer(jet)
        rebuildChunkIfNeeded(force: true)
    }
    func makeBuffer<T>(_ arr: [T]) -> MTLBuffer? {
        device.makeBuffer(bytes: arr, length: MemoryLayout<T>.stride * arr.count,
                          options: .storageModeShared)
    }
    func boxVertices() -> [Vertex] {
        let c = SIMD3<Float>(1, 1, 1)
        let f: [(SIMD3<Float>, SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)] = [
            (SIMD3<Float>(-0.5,0,-0.5),SIMD3<Float>(0.5,0,-0.5),SIMD3<Float>(0.5,1,-0.5),SIMD3<Float>(-0.5,1,-0.5)),
            (SIMD3<Float>(0.5,0,0.5),SIMD3<Float>(-0.5,0,0.5),SIMD3<Float>(-0.5,1,0.5),SIMD3<Float>(0.5,1,0.5)),
            (SIMD3<Float>(-0.5,0,0.5),SIMD3<Float>(-0.5,0,-0.5),SIMD3<Float>(-0.5,1,-0.5),SIMD3<Float>(-0.5,1,0.5)),
            (SIMD3<Float>(0.5,0,-0.5),SIMD3<Float>(0.5,0,0.5),SIMD3<Float>(0.5,1,0.5),SIMD3<Float>(0.5,1,-0.5)),
            (SIMD3<Float>(-0.5,1,-0.5),SIMD3<Float>(0.5,1,-0.5),SIMD3<Float>(0.5,1,0.5),SIMD3<Float>(-0.5,1,0.5)),
        ]
        var out: [Vertex] = []
        for q in f { out += [q.0, q.1, q.2, q.0, q.2, q.3].map { Vertex(pos: $0, color: c) } }
        return out
    }
    func coneVertices() -> [Vertex] {
        var out: [Vertex] = []; let n = 7
        for i in 0..<n {
            let a0 = Float(i) / Float(n) * 2 * .pi, a1 = Float(i + 1) / Float(n) * 2 * .pi
            let p0 = SIMD3<Float>(cos(a0) * 0.5, 0, sin(a0) * 0.5)
            let p1 = SIMD3<Float>(cos(a1) * 0.5, 0, sin(a1) * 0.5)
            out += [Vertex(pos: p0, color: .one), Vertex(pos: p1, color: .one),
                    Vertex(pos: SIMD3(0, 1, 0), color: .one)]
        }
        return out
    }
    func jetVertices() -> [Vertex] {
        // Simple dart: nose -Z, wings, tail. Stage-2 replaces with ported model builder.
        let body = SIMD3<Float>(0.68, 0.75, 0.82), accent = SIMD3<Float>(1, 0.77, 0.33)
        let tris: [(SIMD3<Float>, SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)] = [
            (SIMD3<Float>(0,0,-7),SIMD3<Float>(1.2,0.6,3),SIMD3<Float>(-1.2,0.6,3),body),
            (SIMD3<Float>(0,0,-7),SIMD3<Float>(-1.2,-0.5,3),SIMD3<Float>(1.2,-0.5,3),body),
            (SIMD3<Float>(-1,0,1),SIMD3<Float>(-7,0,4.5),SIMD3<Float>(-1,0,4.8),accent),
            (SIMD3<Float>(1,0,1),SIMD3<Float>(1,0,4.8),SIMD3<Float>(7,0,4.5),accent),
            (SIMD3<Float>(0,0.4,3.4),SIMD3<Float>(0,3,5.4),SIMD3<Float>(0,0.4,5.6),accent),
        ]
        return tris.flatMap { [Vertex(pos: $0.0, color: $0.3),
                               Vertex(pos: $0.1, color: $0.3),
                               Vertex(pos: $0.2, color: $0.3)] }
    }
    func terrainColor(h: Double, region: String) -> SIMD3<Float> {
        if h < Core.biome().water + 2 { return SIMD3(0.84, 0.76, 0.56) }
        switch region {
        case "desert": return SIMD3(0.77, 0.60, 0.37)
        case "snow": return SIMD3(0.89, 0.93, 0.95)
        case "swamp": return SIMD3(0.29, 0.42, 0.23)
        case "plains": return SIMD3(0.44, 0.64, 0.26)
        case "coast": return SIMD3(0.37, 0.60, 0.29)
        default: return SIMD3(0.25, 0.49, 0.22)
        }
    }
    func rebuildChunkIfNeeded(force: Bool = false) {
        let cell = 700.0
        let c = SIMD2<Double>((player.pos.x / cell).rounded(), (player.pos.z / cell).rounded())
        guard force || c != chunkCenter else { return }
        chunkCenter = c
        let n = 80, spacing = 42.0, half = Double(n) * spacing / 2
        let ox = c.x * cell - half, oz = c.y * cell - half
        var heights: [[Double]] = []
        for j in 0...n { var row: [Double] = []
            for i in 0...n { row.append(Core.heightAt(ox + Double(i) * spacing,
                                                      oz + Double(j) * spacing)) }
            heights.append(row) }
        var verts: [Vertex] = []; verts.reserveCapacity(n * n * 6)
        for j in 0..<n { for i in 0..<n {
            let x = ox + Double(i) * spacing, z = oz + Double(j) * spacing
            let col = terrainColor(h: heights[j][i], region: Core.regionAt(x, z))
            func v(_ i: Int, _ j: Int) -> Vertex {
                Vertex(pos: SIMD3(Float(ox + Double(i) * spacing),
                                   Float(heights[j][i]),
                                   Float(oz + Double(j) * spacing)), color: col)
            }
            verts += [v(i,j), v(i,j+1), v(i+1,j), v(i+1,j), v(i,j+1), v(i+1,j+1)]
        } }
        terrainCount = verts.count; terrainBuffer = makeBuffer(verts)
        // Deterministic instanced trees/buildings from Core.rand grid
        var trees: [Instance] = [], buildings: [Instance] = []
        let step = 130.0
        var gx = ox
        while gx < ox + Double(n) * spacing {
            var gz = oz
            while gz < oz + Double(n) * spacing {
                let r = Core.rand(gx * 0.731 + gz * 1.197 + Core.worldCfg.seed)
                let x = gx + r * 80, z = gz + Core.rand(gx * 1.31 + gz * 0.57) * 80
                let h = Core.heightAt(x, z)
                if h > Core.biome().water + 3 && h < 300 && r > 0.35 {
                    trees.append(Instance(offset: SIMD3(Float(x), Float(h), Float(z)),
                                          scale: Float(14 + r * 16),
                                          color: SIMD3(0.16, 0.42, 0.20)))
                }
                if r > 0.985 && h > Core.biome().water + 4 {
                    buildings.append(Instance(offset: SIMD3(Float(x), Float(h), Float(z)),
                                              scale: Float(26 + r * 30),
                                              color: SIMD3(0.72, 0.70, 0.68)))
                }
                gz += step
            }
            gx += step
        }
        treeCount = trees.count; treeBuffer = makeBuffer(trees)
        buildingCount = buildings.count; buildingBuffer = makeBuffer(buildings)
    }
    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}
    func draw(in view: MTKView) {
        let now = CACurrentMediaTime()
        let frameDt = lastTime == 0 ? 1.0 / 60 : min(0.1, now - lastTime)
        lastTime = now
        governor.record(frameMs: frameDt * 1000, flying: true)
        // Fixed 120Hz simulation (JS physics tick), render interpolation stage 2.
        accumulator += frameDt
        let step = 1.0 / 120.0
        var steps = 0
        while accumulator >= step && steps < 8 {
            player.update(dt: step, input: input); accumulator -= step; steps += 1
        }
        if steps == 8 { accumulator = 0 }
        rebuildChunkIfNeeded()
        guard let drawable = view.currentDrawable,
              let desc = view.currentRenderPassDescriptor else { return }
        desc.colorAttachments[0].clearColor = MTLClearColor(red: 0.55, green: 0.72, blue: 0.88, alpha: 1)
        desc.colorAttachments[0].loadAction = .clear
        guard let cmd = queue.makeCommandBuffer(),
              let enc = cmd.makeRenderCommandEncoder(descriptor: desc) else { return }
        // Chase camera: JS back=11 (boost 14), up=3.4, fov 55 menu / boost zoom
        let back = input.boost ? 14.0 : 11.0
        let camPos = player.pos + player.quat.act(SIMD3<Double>(0, 3.4, back))
        let look = player.pos + player.quat.act(SIMD3<Double>(0, 1, -40))
        let aspect = Float(view.drawableSize.width / max(1, view.drawableSize.height))
        let proj = perspective(fovY: 62 * .pi / 180, aspect: aspect, near: 0.5, far: 9000)
        let viewM = lookAt(eye: SIMD3<Float>(Float(camPos.x), Float(camPos.y), Float(camPos.z)), center: SIMD3<Float>(Float(look.x), Float(look.y), Float(look.z)),
                           up: SIMD3<Float>(0, 1, 0))
        var uniforms = proj * viewM
        enc.setRenderPipelineState(pipeline)
        enc.setDepthStencilState(depthState)
        func drawInstanced(_ vb: MTLBuffer?, _ count: Int, _ ib: MTLBuffer?, _ icount: Int) {
            guard let vb, let ib, count > 0, icount > 0 else { return }
            enc.setVertexBuffer(vb, offset: 0, index: 0)
            enc.setVertexBuffer(ib, offset: 0, index: 1)
            enc.setVertexBytes(&uniforms, length: MemoryLayout<simd_float4x4>.stride, index: 2)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: count,
                               instanceCount: icount)
        }
        let identity = [Instance(offset: .zero, scale: 1, color: .one)]
        let idBuf = makeBuffer(identity)
        drawInstanced(terrainBuffer, terrainCount, idBuf, 1)
        // Water plane at biome level
        let wy = Float(Core.biome().water)
        let water = [Vertex(pos: SIMD3(-8000, wy, -8000), color: SIMD3(0.10, 0.38, 0.55)),
                     Vertex(pos: SIMD3(-8000, wy, 8000), color: SIMD3(0.10, 0.38, 0.55)),
                     Vertex(pos: SIMD3(8000, wy, -8000), color: SIMD3(0.10, 0.38, 0.55)),
                     Vertex(pos: SIMD3(8000, wy, -8000), color: SIMD3(0.10, 0.38, 0.55)),
                     Vertex(pos: SIMD3(-8000, wy, 8000), color: SIMD3(0.10, 0.38, 0.55)),
                     Vertex(pos: SIMD3(8000, wy, 8000), color: SIMD3(0.10, 0.38, 0.55))]
        drawInstanced(makeBuffer(water), 6, idBuf, 1)
        drawInstanced(cone, 21, treeBuffer, treeCount)
        drawInstanced(unitBox, 30, buildingBuffer, buildingCount)
        // Jet at player transform (rotation baked into instance via MVP trick:
        // stage-1 uses separate uniform with model matrix)
        var jetUniforms = proj * viewM * modelMatrix(pos: player.pos, quat: player.quat)
        if let jb = jetBuffer {
            enc.setVertexBuffer(jb, offset: 0, index: 0)
            enc.setVertexBuffer(idBuf, offset: 0, index: 1)
            enc.setVertexBytes(&jetUniforms, length: MemoryLayout<simd_float4x4>.stride, index: 2)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: jetCount)
        }
        enc.endEncoding()
        cmd.present(drawable)
        cmd.commit()
        fpsText = "\(Int(1 / max(frameDt, 0.001))) FPS · \(Int(player.speed * 3.6)) kt"
    }
    func perspective(fovY: Float, aspect: Float, near: Float, far: Float) -> simd_float4x4 {
        let y = 1 / tan(fovY / 2), x = y / aspect
        let z = far / (near - far)
        return simd_float4x4(columns: (
            SIMD4(x, 0, 0, 0), SIMD4(0, y, 0, 0),
            SIMD4(0, 0, z, -1), SIMD4(0, 0, z * near, 0)))
    }
    func lookAt(eye: SIMD3<Float>, center: SIMD3<Float>, up: SIMD3<Float>) -> simd_float4x4 {
        let f = simd_normalize(center - eye)
        let s = simd_normalize(simd_cross(f, up))
        let u = simd_cross(s, f)
        return simd_float4x4(columns: (
            SIMD4(s.x, u.x, -f.x, 0), SIMD4(s.y, u.y, -f.y, 0),
            SIMD4(s.z, u.z, -f.z, 0),
            SIMD4(-simd_dot(s, eye), -simd_dot(u, eye), simd_dot(f, eye), 1)))
    }
    func modelMatrix(pos: SIMD3<Double>, quat: simd_quatd) -> simd_float4x4 {
        let m = simd_float3x3(simd_quatf(ix: Float(quat.imag.x), iy: Float(quat.imag.y), iz: Float(quat.imag.z), r: Float(quat.real)))
        return simd_float4x4(columns: (
            SIMD4(m.columns.0, 0), SIMD4(m.columns.1, 0), SIMD4(m.columns.2, 0),
            SIMD4(Float(pos.x), Float(pos.y), Float(pos.z), 1)))
    }
}
