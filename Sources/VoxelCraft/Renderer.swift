import Foundation
import MetalKit
import QuartzCore
import simd

private let SHADER_SRC = """
#include <metal_stdlib>
using namespace metal;

constexpr sampler samp(filter::nearest, address::clamp_to_edge);
constexpr sampler csamp(filter::nearest, address::repeat);

struct U {
    float4x4 mvp;
    float4 offset;     // xyz model offset, w = crack stage
    float4 cam;        // xyz camera pos
    float4 fogColor;
    float4 fogParams;  // x near, y far, z dayLight, w time
};

// ---------------- world (opaque + cutout)
struct WVIn {
    float3 pos [[attribute(0)]];
    float2 uv [[attribute(1)]];
    float2 light [[attribute(2)]];
};
struct WVOut {
    float4 pos [[position]];
    float2 uv;
    float2 light;
    float fog;
};

vertex WVOut vWorld(WVIn vin [[stage_in]], constant U& u [[buffer(1)]]) {
    float3 wp = vin.pos + u.offset.xyz;
    WVOut o;
    o.pos = u.mvp * float4(wp, 1.0);
    o.uv = vin.uv;
    o.light = vin.light;
    float d = distance(wp, u.cam.xyz);
    o.fog = clamp((d - u.fogParams.x) / (u.fogParams.y - u.fogParams.x), 0.0, 1.0);
    return o;
}

fragment float4 fWorld(WVOut i [[stage_in]], constant U& u [[buffer(1)]],
                       texture2d<float> atlas [[texture(0)]]) {
    float4 c = atlas.sample(samp, i.uv);
    if (c.a < 0.5) discard_fragment();
    float l = max(i.light.x * u.fogParams.z, i.light.y);
    float b = 0.045 + 0.955 * pow(l, 1.35);
    return float4(mix(c.rgb * b, u.fogColor.rgb, i.fog), 1.0);
}

// ---------------- water
struct WaVIn {
    float3 pos [[attribute(0)]];
    float2 uv [[attribute(1)]];
    float2 light [[attribute(2)]];
    float wave [[attribute(3)]];
};

vertex WVOut vWater(WaVIn vin [[stage_in]], constant U& u [[buffer(1)]]) {
    float3 wp = vin.pos + u.offset.xyz;
    wp.y += vin.wave * (sin(u.fogParams.w * 1.7 + (wp.x + wp.z) * 0.7) * 0.045 - 0.02);
    WVOut o;
    o.pos = u.mvp * float4(wp, 1.0);
    o.uv = vin.uv;
    o.light = vin.light;
    float d = distance(wp, u.cam.xyz);
    o.fog = clamp((d - u.fogParams.x) / (u.fogParams.y - u.fogParams.x), 0.0, 1.0);
    return o;
}

fragment float4 fWater(WVOut i [[stage_in]], constant U& u [[buffer(1)]],
                       texture2d<float> atlas [[texture(0)]]) {
    float4 c = atlas.sample(samp, i.uv);
    float l = max(i.light.x * u.fogParams.z, i.light.y);
    float b = 0.05 + 0.95 * pow(l, 1.3);
    float a = c.a * 0.92;
    return float4(mix(c.rgb * b, u.fogColor.rgb, i.fog), mix(a, 1.0, i.fog));
}

// ---------------- crack overlay
struct CVIn {
    float3 pos [[attribute(0)]];
    float2 uv [[attribute(1)]];
};
struct CVOut {
    float4 pos [[position]];
    float2 uv;
};

vertex CVOut vCrack(CVIn vin [[stage_in]], constant U& u [[buffer(1)]]) {
    CVOut o;
    o.pos = u.mvp * float4(vin.pos + u.offset.xyz, 1.0);
    int tile = 24 + int(u.offset.w);
    float2 t0 = float2(tile % 16, tile / 16);
    o.uv = (t0 + float2(0.03125) + vin.uv * 0.9375) / 16.0;
    return o;
}

fragment float4 fCrack(CVOut i [[stage_in]], texture2d<float> atlas [[texture(0)]]) {
    float4 c = atlas.sample(samp, i.uv);
    if (c.a < 0.35) discard_fragment();
    return float4(0.0, 0.0, 0.0, 0.55);
}

// ---------------- selection wireframe
struct LVIn { float3 pos [[attribute(0)]]; };

vertex float4 vLine(LVIn vin [[stage_in]], constant U& u [[buffer(1)]]) {
    return u.mvp * float4(vin.pos + u.offset.xyz, 1.0);
}
fragment float4 fLine() { return float4(0.05, 0.05, 0.05, 0.85); }

// ---------------- clouds
struct ClOut {
    float4 pos [[position]];
    float2 uv;
    float fog;
};

vertex ClOut vCloud(CVIn vin [[stage_in]], constant U& u [[buffer(1)]]) {
    ClOut o;
    o.pos = u.mvp * float4(vin.pos, 1.0);
    o.uv = vin.uv + float2(u.fogParams.w * 0.0018, 0.0);
    float d = distance(vin.pos.xz, u.cam.xz);
    o.fog = clamp((d - 130.0) / 130.0, 0.0, 1.0);
    return o;
}

fragment float4 fCloud(ClOut i [[stage_in]], constant U& u [[buffer(1)]],
                       texture2d<float> tex [[texture(0)]]) {
    float4 c = tex.sample(csamp, i.uv);
    if (c.a < 0.1) discard_fragment();
    float b = 0.25 + 0.75 * u.fogParams.z;
    return float4(float3(b), c.a * 0.72 * (1.0 - i.fog));
}

// ---------------- sky dome
struct SU {
    float4 fwd;        // xyz
    float4 right;      // xyz, w = tanHalfFov * aspect
    float4 up;         // xyz, w = tanHalfFov
    float4 sun;        // xyz dir, w = dayFactor
    float4 zenith;
    float4 horizon;    // w = starFactor
};
struct SOut {
    float4 pos [[position]];
    float3 dir;
};

vertex SOut vSky(uint vid [[vertex_id]], constant SU& s [[buffer(0)]]) {
    float2 p = float2((vid << 1) & 2, vid & 2) * 2.0 - 1.0;
    SOut o;
    o.pos = float4(p, 0.5, 1.0);
    o.dir = s.fwd.xyz + p.x * s.right.w * s.right.xyz + p.y * s.up.w * s.up.xyz;
    return o;
}

fragment float4 fSky(SOut i [[stage_in]], constant SU& s [[buffer(0)]]) {
    float3 d = normalize(i.dir);
    float3 col;
    if (d.y >= 0.0) {
        col = mix(s.horizon.rgb, s.zenith.rgb, pow(clamp(d.y, 0.0, 1.0), 0.6));
    } else {
        col = mix(s.horizon.rgb, s.horizon.rgb * 0.45, clamp(-d.y * 2.5, 0.0, 1.0));
    }
    float sd = dot(d, s.sun.xyz);
    col += float3(1.0, 0.92, 0.72) * smoothstep(0.9992, 0.9997, sd) * 1.3;
    col += float3(1.0, 0.72, 0.42) * pow(clamp(sd, 0.0, 1.0), 180.0) * 0.4;
    float md = dot(d, -s.sun.xyz);
    col += float3(0.88, 0.92, 1.0) * smoothstep(0.99955, 0.99985, md) * 0.85;
    float st = s.horizon.w;
    if (st > 0.001 && d.y > 0.02) {
        float3 cell = floor(d * 230.0);
        float h = fract(sin(dot(cell, float3(12.9898, 78.233, 37.719))) * 43758.5453);
        if (h > 0.9974) col += float3(st * (0.35 + 0.65 * fract(h * 91.7)));
    }
    return float4(col, 1.0);
}
"""

struct Uniforms {
    var mvp: simd_float4x4
    var offset: SIMD4<Float>
    var cam: SIMD4<Float>
    var fogColor: SIMD4<Float>
    var fogParams: SIMD4<Float>
}
struct SkyUniforms {
    var fwd: SIMD4<Float>
    var right: SIMD4<Float>
    var up: SIMD4<Float>
    var sun: SIMD4<Float>
    var zenith: SIMD4<Float>
    var horizon: SIMD4<Float>
}

func perspectiveMatrix(_ fovy: Float, _ aspect: Float, _ near: Float, _ far: Float) -> simd_float4x4 {
    let f = 1 / tan(fovy / 2)
    return simd_float4x4(columns: (
        SIMD4<Float>(f / aspect, 0, 0, 0),
        SIMD4<Float>(0, f, 0, 0),
        SIMD4<Float>(0, 0, far / (near - far), -1),
        SIMD4<Float>(0, 0, far * near / (near - far), 0)))
}
func lookAtMatrix(_ eye: SIMD3<Float>, _ center: SIMD3<Float>, _ up: SIMD3<Float>) -> simd_float4x4 {
    let z = simd_normalize(eye - center)
    let x = simd_normalize(simd_cross(up, z))
    let y = simd_cross(z, x)
    return simd_float4x4(columns: (
        SIMD4<Float>(x.x, y.x, z.x, 0),
        SIMD4<Float>(x.y, y.y, z.y, 0),
        SIMD4<Float>(x.z, y.z, z.z, 0),
        SIMD4<Float>(-simd_dot(x, eye), -simd_dot(y, eye), -simd_dot(z, eye), 1)))
}
private func translate(_ t: SIMD3<Float>) -> simd_float4x4 {
    var m = matrix_identity_float4x4
    m.columns.3 = SIMD4<Float>(t.x, t.y, t.z, 1)
    return m
}
private func rotY(_ a: Float) -> simd_float4x4 {
    let c = cos(a), s = sin(a)
    return simd_float4x4(columns: (
        SIMD4<Float>(c, 0, -s, 0), SIMD4<Float>(0, 1, 0, 0),
        SIMD4<Float>(s, 0, c, 0), SIMD4<Float>(0, 0, 0, 1)))
}
private func rotX(_ a: Float) -> simd_float4x4 {
    let c = cos(a), s = sin(a)
    return simd_float4x4(columns: (
        SIMD4<Float>(1, 0, 0, 0), SIMD4<Float>(0, c, s, 0),
        SIMD4<Float>(0, -s, c, 0), SIMD4<Float>(0, 0, 0, 1)))
}
private func scaleM(_ s: Float) -> simd_float4x4 {
    simd_float4x4(diagonal: SIMD4<Float>(s, s, s, 1))
}

private func smoothstepD(_ e0: Double, _ e1: Double, _ x: Double) -> Double {
    let t = max(0, min(1, (x - e0) / (e1 - e0)))
    return t * t * (3 - 2 * t)
}

// ============================================================= renderer
final class Renderer: NSObject, MTKViewDelegate {
    private let device: MTLDevice
    private let queue: MTLCommandQueue
    private var worldPipe: MTLRenderPipelineState!
    private var waterPipe: MTLRenderPipelineState!
    private var crackPipe: MTLRenderPipelineState!
    private var linePipe: MTLRenderPipelineState!
    private var cloudPipe: MTLRenderPipelineState!
    private var skyPipe: MTLRenderPipelineState!
    private var depthWrite: MTLDepthStencilState!
    private var depthRead: MTLDepthStencilState!
    private var depthAlways: MTLDepthStencilState!

    private var atlasTex: MTLTexture!
    private var cloudTex: MTLTexture!

    private struct ChunkBuf {
        var opaque: MTLBuffer?
        var opCount = 0
        var water: MTLBuffer?
        var waCount = 0
    }
    private var meshes: [ChunkPos: ChunkBuf] = [:]
    private var boxBuf: MTLBuffer!
    private var crackBuf: MTLBuffer!

    private let game: Game
    private var lastTime = CACurrentMediaTime()
    private var timeAcc: Float = 0
    private var currentFov: Float = 1.22
    let atlasPixels: [UInt8]

    init(view: MTKView, game: Game) {
        self.device = view.device!
        self.queue = device.makeCommandQueue()!
        self.game = game
        self.atlasPixels = buildAtlasRGBA()
        super.init()

        view.colorPixelFormat = .bgra8Unorm
        view.depthStencilPixelFormat = .depth32Float
        view.clearDepth = 1

        buildPipelines(view: view)
        buildTextures()
        buildStaticBuffers()
        rebuildReadyMeshes(limit: Int.max)
        view.delegate = self
    }

    // --------------------------------------------------------- setup
    private func buildPipelines(view: MTKView) {
        let lib: MTLLibrary
        do { lib = try device.makeLibrary(source: SHADER_SRC, options: nil) }
        catch { fatalError("shader compile failed: \\(error)") }

        func pipe(_ v: String, _ f: String, vd: MTLVertexDescriptor?, blend: Bool) -> MTLRenderPipelineState {
            let pd = MTLRenderPipelineDescriptor()
            pd.vertexFunction = lib.makeFunction(name: v)
            pd.fragmentFunction = lib.makeFunction(name: f)
            pd.vertexDescriptor = vd
            pd.colorAttachments[0].pixelFormat = view.colorPixelFormat
            pd.depthAttachmentPixelFormat = view.depthStencilPixelFormat
            if blend {
                let c = pd.colorAttachments[0]!
                c.isBlendingEnabled = true
                c.sourceRGBBlendFactor = .sourceAlpha
                c.destinationRGBBlendFactor = .oneMinusSourceAlpha
                c.sourceAlphaBlendFactor = .sourceAlpha
                c.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            }
            return try! device.makeRenderPipelineState(descriptor: pd)
        }

        let worldVD = MTLVertexDescriptor()
        worldVD.attributes[0].format = .float3; worldVD.attributes[0].offset = 0; worldVD.attributes[0].bufferIndex = 0
        worldVD.attributes[1].format = .float2; worldVD.attributes[1].offset = 12; worldVD.attributes[1].bufferIndex = 0
        worldVD.attributes[2].format = .float2; worldVD.attributes[2].offset = 20; worldVD.attributes[2].bufferIndex = 0
        worldVD.layouts[0].stride = 28

        let waterVD = MTLVertexDescriptor()
        waterVD.attributes[0].format = .float3; waterVD.attributes[0].offset = 0; waterVD.attributes[0].bufferIndex = 0
        waterVD.attributes[1].format = .float2; waterVD.attributes[1].offset = 12; waterVD.attributes[1].bufferIndex = 0
        waterVD.attributes[2].format = .float2; waterVD.attributes[2].offset = 20; waterVD.attributes[2].bufferIndex = 0
        waterVD.attributes[3].format = .float; waterVD.attributes[3].offset = 28; waterVD.attributes[3].bufferIndex = 0
        waterVD.layouts[0].stride = 32

        let uvVD = MTLVertexDescriptor()
        uvVD.attributes[0].format = .float3; uvVD.attributes[0].offset = 0; uvVD.attributes[0].bufferIndex = 0
        uvVD.attributes[1].format = .float2; uvVD.attributes[1].offset = 12; uvVD.attributes[1].bufferIndex = 0
        uvVD.layouts[0].stride = 20

        let posVD = MTLVertexDescriptor()
        posVD.attributes[0].format = .float3; posVD.attributes[0].offset = 0; posVD.attributes[0].bufferIndex = 0
        posVD.layouts[0].stride = 12

        worldPipe = pipe("vWorld", "fWorld", vd: worldVD, blend: false)
        waterPipe = pipe("vWater", "fWater", vd: waterVD, blend: true)
        crackPipe = pipe("vCrack", "fCrack", vd: uvVD, blend: true)
        cloudPipe = pipe("vCloud", "fCloud", vd: uvVD, blend: true)
        linePipe = pipe("vLine", "fLine", vd: posVD, blend: true)
        skyPipe = pipe("vSky", "fSky", vd: nil, blend: false)

        let dw = MTLDepthStencilDescriptor()
        dw.depthCompareFunction = .less; dw.isDepthWriteEnabled = true
        depthWrite = device.makeDepthStencilState(descriptor: dw)
        let dr = MTLDepthStencilDescriptor()
        dr.depthCompareFunction = .lessEqual; dr.isDepthWriteEnabled = false
        depthRead = device.makeDepthStencilState(descriptor: dr)
        let da = MTLDepthStencilDescriptor()
        da.depthCompareFunction = .always; da.isDepthWriteEnabled = false
        depthAlways = device.makeDepthStencilState(descriptor: da)
    }

    private func buildTextures() {
        let ad = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 256, height: 256, mipmapped: false)
        atlasTex = device.makeTexture(descriptor: ad)
        atlasPixels.withUnsafeBytes { p in
            atlasTex.replace(region: MTLRegionMake2D(0, 0, 256, 256), mipmapLevel: 0,
                             withBytes: p.baseAddress!, bytesPerRow: 1024)
        }
        let cd = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 64, height: 64, mipmapped: false)
        cloudTex = device.makeTexture(descriptor: cd)
        let cp = buildCloudRGBA()
        cp.withUnsafeBytes { p in
            cloudTex.replace(region: MTLRegionMake2D(0, 0, 64, 64), mipmapLevel: 0,
                             withBytes: p.baseAddress!, bytesPerRow: 256)
        }
    }

    private func buildStaticBuffers() {
        // selection box (line list)
        let e: Float = -0.004, f: Float = 1.004
        let c: [SIMD3<Float>] = [
            SIMD3(e, e, e), SIMD3(f, e, e), SIMD3(f, e, f), SIMD3(e, e, f),
            SIMD3(e, f, e), SIMD3(f, f, e), SIMD3(f, f, f), SIMD3(e, f, f)]
        let edges = [(0, 1), (1, 2), (2, 3), (3, 0), (4, 5), (5, 6), (6, 7), (7, 4), (0, 4), (1, 5), (2, 6), (3, 7)]
        var d: [Float] = []
        for (a, b) in edges {
            d.append(contentsOf: [c[a].x, c[a].y, c[a].z, c[b].x, c[b].y, c[b].z])
        }
        boxBuf = device.makeBuffer(bytes: d, length: d.count * 4, options: .storageModeShared)

        // crack cube (36 verts, pos + local uv, slightly inflated)
        var cd: [Float] = []
        let lo: Float = -0.002, hi: Float = 1.002
        func quad(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ cc: SIMD3<Float>, _ dd: SIMD3<Float>) {
            let uv: [SIMD2<Float>] = [SIMD2(0, 1), SIMD2(1, 1), SIMD2(1, 0), SIMD2(0, 0)]
            let pts = [a, b, cc, dd]
            for i in [0, 1, 2, 0, 2, 3] {
                cd.append(contentsOf: [pts[i].x, pts[i].y, pts[i].z, uv[i].x, uv[i].y])
            }
        }
        quad(SIMD3(hi, lo, lo), SIMD3(hi, lo, hi), SIMD3(hi, hi, hi), SIMD3(hi, hi, lo))
        quad(SIMD3(lo, lo, hi), SIMD3(lo, lo, lo), SIMD3(lo, hi, lo), SIMD3(lo, hi, hi))
        quad(SIMD3(lo, hi, lo), SIMD3(hi, hi, lo), SIMD3(hi, hi, hi), SIMD3(lo, hi, hi))
        quad(SIMD3(lo, lo, hi), SIMD3(hi, lo, hi), SIMD3(hi, lo, lo), SIMD3(lo, lo, lo))
        quad(SIMD3(lo, lo, hi), SIMD3(lo, hi, hi), SIMD3(hi, hi, hi), SIMD3(hi, lo, hi))
        quad(SIMD3(hi, lo, lo), SIMD3(hi, hi, lo), SIMD3(lo, hi, lo), SIMD3(lo, lo, lo))
        crackBuf = device.makeBuffer(bytes: cd, length: cd.count * 4, options: .storageModeShared)
    }

    // --------------------------------------------------------- chunk meshes
    private func rebuildChunk(_ p: ChunkPos) {
        guard let mesh = game.world.buildMesh(p) else { return }
        var cb = ChunkBuf()
        if !mesh.opaque.isEmpty {
            cb.opaque = device.makeBuffer(bytes: mesh.opaque, length: mesh.opaque.count * 4, options: .storageModeShared)
            cb.opCount = mesh.opaque.count / 7
        }
        if !mesh.water.isEmpty {
            cb.water = device.makeBuffer(bytes: mesh.water, length: mesh.water.count * 4, options: .storageModeShared)
            cb.waCount = mesh.water.count / 8
        }
        meshes[p] = cb
    }

    private func rebuildReadyMeshes(limit: Int) {
        guard !game.world.dirtyMesh.isEmpty else { return }
        let pc = game.world.chunkPos(Int(game.px.rounded(.down)), Int(game.pz.rounded(.down)))
        let sorted = game.world.dirtyMesh.sorted {
            let da = ($0.x - pc.x) * ($0.x - pc.x) + ($0.z - pc.z) * ($0.z - pc.z)
            let db = ($1.x - pc.x) * ($1.x - pc.x) + ($1.z - pc.z) * ($1.z - pc.z)
            return da < db
        }
        var done = 0
        for p in sorted {
            if done >= limit { break }
            guard game.world.meshReady(p) else { continue }
            game.world.dirtyMesh.remove(p)
            rebuildChunk(p)
            done += 1
        }
    }

    private func pruneUnloaded() {
        for p in meshes.keys where game.world.chunks[p] == nil {
            meshes.removeValue(forKey: p)
        }
    }

    // --------------------------------------------------------- sky colors
    private struct SkyState {
        var zenith: SIMD3<Float>
        var horizon: SIMD3<Float>
        var sunDir: SIMD3<Float>
        var dayFactor: Float
        var starFactor: Float
    }
    private func skyState() -> SkyState {
        let t = game.dayTime
        let theta = (t - 0.25) * 2 * Double.pi
        let sunE = sin(theta)
        let dayF = smoothstepD(-0.07, 0.15, sunE)
        let tw = pow(max(0, 1 - abs(sunE) * 4.0), 1.5)
        let rainF = Float(game.rain)

        let dayZen = SIMD3<Float>(0.42, 0.65, 0.98), nightZen = SIMD3<Float>(0.012, 0.02, 0.055)
        let dayHor = SIMD3<Float>(0.72, 0.83, 0.93), nightHor = SIMD3<Float>(0.045, 0.06, 0.10)
        var zen = simd_mix(nightZen, dayZen, SIMD3<Float>(repeating: Float(dayF)))
        var hor = simd_mix(nightHor, dayHor, SIMD3<Float>(repeating: Float(dayF)))
        hor += SIMD3<Float>(0.95, 0.42, 0.18) * Float(tw * 0.55) * (1 - rainF)
        zen += SIMD3<Float>(0.30, 0.12, 0.06) * Float(tw * 0.2) * (1 - rainF)
        // storm grey
        let greyZen = SIMD3<Float>(0.30, 0.33, 0.38) * Float(max(0.12, dayF))
        let greyHor = SIMD3<Float>(0.45, 0.48, 0.52) * Float(max(0.12, dayF))
        zen = simd_mix(zen, greyZen, SIMD3<Float>(repeating: rainF * 0.8))
        hor = simd_mix(hor, greyHor, SIMD3<Float>(repeating: rainF * 0.8))

        let sunDir = simd_normalize(SIMD3<Float>(Float(cos(theta)) * 0.85, Float(sunE), Float(cos(theta)) * 0.35 + 0.2))
        return SkyState(zenith: zen, horizon: hor, sunDir: sunDir,
                        dayFactor: Float(max(0.055, dayF)) * (1 - rainF * 0.4),
                        starFactor: Float(max(0, min(1, -sunE * 5))) * (1 - rainF))
    }

    // --------------------------------------------------------- frame
    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        let nowT = CACurrentMediaTime()
        let dt = min(0.05, nowT - lastTime)
        lastTime = nowT
        timeAcc += Float(dt)
        game.tick(dt)
        rebuildReadyMeshes(limit: 3)
        pruneUnloaded()

        guard view.drawableSize.width > 0, view.drawableSize.height > 0,
              let rpd = view.currentRenderPassDescriptor,
              let cmd = queue.makeCommandBuffer(),
              let drawable = view.currentDrawable else { return }

        let sky = skyState()
        let underwater = game.inWaterEye
        var fogColor = SIMD3<Float>(sky.horizon.x, sky.horizon.y, sky.horizon.z)
        var fogNear: Float = 52 - Float(game.rain) * 18
        var fogFar: Float = 95 - Float(game.rain) * 22
        if underwater {
            fogColor = SIMD3<Float>(0.03, 0.13, 0.3) * max(0.3, sky.dayFactor)
            fogNear = 3; fogFar = 18
        }
        rpd.colorAttachments[0].clearColor = MTLClearColor(
            red: Double(fogColor.x), green: Double(fogColor.y), blue: Double(fogColor.z), alpha: 1)

        guard let enc = cmd.makeRenderCommandEncoder(descriptor: rpd) else { return }

        // camera
        var targetFov: Float = game.sprinting && !game.fly ? 1.32 : 1.22
        if game.bowCharge > 0 { targetFov = 1.22 - Float(game.bowCharge) * 0.2 }
        currentFov += (targetFov - currentFov) * min(1, Float(dt) * 8)
        let eye = SIMD3<Float>(Float(game.px), Float(game.py + game.eyeHeight), Float(game.pz))
        let cp = Float(cos(game.pitch))
        let fwd = SIMD3<Float>(-Float(sin(game.yaw)) * cp, Float(sin(game.pitch)), -Float(cos(game.yaw)) * cp)
        let aspect = Float(view.drawableSize.width / view.drawableSize.height)
        let proj = perspectiveMatrix(currentFov, aspect, 0.08, 400)
        let viewM = lookAtMatrix(eye, eye + fwd, SIMD3<Float>(0, 1, 0))
        let mvp = proj * viewM

        var u = Uniforms(mvp: mvp, offset: SIMD4<Float>(0, 0, 0, 0),
                         cam: SIMD4<Float>(eye.x, eye.y, eye.z, 0),
                         fogColor: SIMD4<Float>(fogColor.x, fogColor.y, fogColor.z, 1),
                         fogParams: SIMD4<Float>(fogNear, fogFar, sky.dayFactor, timeAcc))

        // ---- sky
        let tanH = tan(currentFov / 2)
        let camRight = simd_normalize(simd_cross(fwd, SIMD3<Float>(0, 1, 0)))
        let camUp = simd_cross(camRight, fwd)
        var su = SkyUniforms(
            fwd: SIMD4<Float>(fwd.x, fwd.y, fwd.z, 0),
            right: SIMD4<Float>(camRight.x, camRight.y, camRight.z, tanH * aspect),
            up: SIMD4<Float>(camUp.x, camUp.y, camUp.z, tanH),
            sun: SIMD4<Float>(sky.sunDir.x, sky.sunDir.y, sky.sunDir.z, sky.dayFactor),
            zenith: underwater
                ? SIMD4<Float>(fogColor.x, fogColor.y, fogColor.z, 0)
                : SIMD4<Float>(sky.zenith.x, sky.zenith.y, sky.zenith.z, 0),
            horizon: underwater
                ? SIMD4<Float>(fogColor.x, fogColor.y, fogColor.z, 0)
                : SIMD4<Float>(sky.horizon.x, sky.horizon.y, sky.horizon.z, sky.starFactor))
        enc.setRenderPipelineState(skyPipe)
        enc.setDepthStencilState(depthAlways)
        enc.setVertexBytes(&su, length: MemoryLayout<SkyUniforms>.stride, index: 0)
        enc.setFragmentBytes(&su, length: MemoryLayout<SkyUniforms>.stride, index: 0)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)

        // coarse horizontal frustum cull
        let fwd2 = simd_normalize(SIMD2<Float>(fwd.x, fwd.z))
        func visible(_ p: ChunkPos) -> Bool {
            let cx = Float(p.x * 16 + 8), cz = Float(p.z * 16 + 8)
            let to = SIMD2<Float>(cx - eye.x, cz - eye.z)
            let d = simd_length(to)
            if d < 40 { return true }
            if d > fogFar + 30 { return false }
            return simd_dot(to / d, fwd2) > -0.1
        }

        // ---- opaque world
        enc.setRenderPipelineState(worldPipe)
        enc.setDepthStencilState(depthWrite)
        enc.setFragmentTexture(atlasTex, index: 0)
        enc.setVertexBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 1)
        enc.setFragmentBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 1)
        for (p, m) in meshes where m.opCount > 0 && visible(p) {
            enc.setVertexBuffer(m.opaque, offset: 0, index: 0)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: m.opCount)
        }

        // ---- entities + particles (same pipeline, one dynamic buffer)
        let entVerts = game.mobs.renderVerts(world: game.world, time: Double(timeAcc),
                                             camRight: camRight, camUp: camUp)
        if !entVerts.isEmpty,
           let ebuf = device.makeBuffer(bytes: entVerts, length: entVerts.count * 4, options: .storageModeShared) {
            enc.setVertexBuffer(ebuf, offset: 0, index: 0)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: entVerts.count / 7)
        }

        // ---- crack overlay
        if let t = game.miningTarget, game.miningProgress > 0.02 {
            let stage = min(9, Int(game.miningProgress / max(0.05, game.miningHardness) * 10))
            var cu = u
            cu.offset = SIMD4<Float>(Float(t.bx), Float(t.by), Float(t.bz), Float(stage))
            enc.setRenderPipelineState(crackPipe)
            enc.setDepthStencilState(depthRead)
            enc.setVertexBuffer(crackBuf, offset: 0, index: 0)
            enc.setVertexBytes(&cu, length: MemoryLayout<Uniforms>.stride, index: 1)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 36)
        }

        // ---- selection wireframe
        if game.captured && !game.dead, let hit = game.targetHit() {
            var wu = u
            wu.offset = SIMD4<Float>(Float(hit.bx), Float(hit.by), Float(hit.bz), 0)
            enc.setRenderPipelineState(linePipe)
            enc.setDepthStencilState(depthRead)
            enc.setVertexBuffer(boxBuf, offset: 0, index: 0)
            enc.setVertexBytes(&wu, length: MemoryLayout<Uniforms>.stride, index: 1)
            enc.drawPrimitives(type: .line, vertexStart: 0, vertexCount: 24)
        }

        // ---- water (back to front)
        enc.setRenderPipelineState(waterPipe)
        enc.setDepthStencilState(depthWrite)
        enc.setVertexBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 1)
        let waterChunks = meshes.filter { $0.value.waCount > 0 && visible($0.key) }.sorted {
            let da = (Float($0.key.x * 16 + 8) - eye.x) * (Float($0.key.x * 16 + 8) - eye.x)
                   + (Float($0.key.z * 16 + 8) - eye.z) * (Float($0.key.z * 16 + 8) - eye.z)
            let db = (Float($1.key.x * 16 + 8) - eye.x) * (Float($1.key.x * 16 + 8) - eye.x)
                   + (Float($1.key.z * 16 + 8) - eye.z) * (Float($1.key.z * 16 + 8) - eye.z)
            return da > db
        }
        for (_, m) in waterChunks {
            enc.setVertexBuffer(m.water, offset: 0, index: 0)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: m.waCount)
        }

        // ---- clouds
        if !underwater {
            let cy: Float = 96
            let snap: Float = 16
            let cxs = (eye.x / snap).rounded(.down) * snap
            let czs = (eye.z / snap).rounded(.down) * snap
            let ext: Float = 320
            let uvScale: Float = 1.0 / (12.0 * 64.0)   // 12 blocks per cloud texel
            func cv(_ x: Float, _ z: Float) -> [Float] {
                [x, cy, z, x * uvScale * 64 / 64 + x * 0, 0]   // placeholder, replaced below
            }
            _ = cv
            var cverts: [Float] = []
            let corners: [(Float, Float)] = [(-ext, -ext), (ext, -ext), (ext, ext), (-ext, ext)]
            var pts: [[Float]] = []
            for (dx, dz) in corners {
                let x = cxs + dx, z = czs + dz
                pts.append([x, cy, z, x / (12 * 64), z / (12 * 64)])
            }
            for i in [0, 1, 2, 0, 2, 3] { cverts.append(contentsOf: pts[i]) }
            enc.setRenderPipelineState(cloudPipe)
            enc.setDepthStencilState(depthRead)
            enc.setFragmentTexture(cloudTex, index: 0)
            enc.setVertexBytes(cverts, length: cverts.count * 4, index: 0)
            enc.setVertexBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 1)
            enc.setFragmentBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 1)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6)
        }
        enc.endEncoding()

        // ---- held block (second pass, cleared depth)
        if game.heldBlock != AIR, !game.dead {
            let rpd2 = MTLRenderPassDescriptor()
            rpd2.colorAttachments[0].texture = drawable.texture
            rpd2.colorAttachments[0].loadAction = .load
            rpd2.colorAttachments[0].storeAction = .store
            if let dtex = view.depthStencilTexture {
                rpd2.depthAttachment.texture = dtex
                rpd2.depthAttachment.loadAction = .clear
                rpd2.depthAttachment.storeAction = .dontCare
                rpd2.depthAttachment.clearDepth = 1
            }
            if let enc2 = cmd.makeRenderCommandEncoder(descriptor: rpd2) {
                drawHeld(enc2, proj: proj, sky: sky, fogColor: fogColor)
                enc2.endEncoding()
            }
        }

        cmd.present(drawable)
        cmd.commit()
    }

    private func drawHeld(_ enc: MTLRenderCommandEncoder, proj: simd_float4x4,
                          sky: SkyState, fogColor: SIMD3<Float>) {
        let id = game.heldBlock
        // light at the eye
        let bx = Int(game.px.rounded(.down)), bz = Int(game.pz.rounded(.down))
        let by = Int((game.py + game.eyeHeight).rounded(.down))
        let s = Float(game.world.skyAt(bx, by, bz)) / 15
        let b = Float(game.world.blkAt(bx, by, bz)) / 15

        var verts: [Float] = []
        func vert(_ p: SIMD3<Float>, _ u: Float, _ v: Float, _ tile: Int, _ shade: Float) {
            let uu = (Float(tile % 16) + 0.03125 + u * 0.9375) / 16
            let vv = (Float(tile / 16) + 0.03125 + v * 0.9375) / 16
            verts.append(contentsOf: [p.x, p.y, p.z, uu, vv, s * shade, b * shade])
        }
        if let item = ITEMS[id] {
            // flat item sprite (both quads of a cross)
            func quad(_ pts: [SIMD3<Float>]) {
                let uv: [(Float, Float)] = [(0, 1), (1, 1), (1, 0), (0, 0)]
                for i in [0, 1, 2, 0, 2, 3] { vert(pts[i], uv[i].0, uv[i].1, item.tile, 1.0) }
            }
            quad([SIMD3(0, 0, 0.5), SIMD3(1, 0, 0.5), SIMD3(1, 1, 0.5), SIMD3(0, 1, 0.5)])
            quad([SIMD3(0.5, 0, 0), SIMD3(0.5, 0, 1), SIMD3(0.5, 1, 1), SIMD3(0.5, 1, 0)])
            drawHeldVerts(enc, verts: verts, proj: proj, sky: sky, fogColor: fogColor)
            return
        }
        guard id < UInt8(BLOCK_COUNT) else { return }
        let inf = info(id)
        if inf.cube {
            func face(_ pts: [SIMD3<Float>], _ tile: Int, _ shade: Float) {
                let uv: [(Float, Float)] = [(0, 1), (1, 1), (1, 0), (0, 0)]
                for i in [0, 1, 2, 0, 2, 3] { vert(pts[i], uv[i].0, uv[i].1, tile, shade) }
            }
            face([SIMD3(1, 0, 0), SIMD3(1, 0, 1), SIMD3(1, 1, 1), SIMD3(1, 1, 0)], inf.texSide, 0.75)
            face([SIMD3(0, 0, 1), SIMD3(0, 0, 0), SIMD3(0, 1, 0), SIMD3(0, 1, 1)], inf.texSide, 0.68)
            face([SIMD3(0, 1, 0), SIMD3(1, 1, 0), SIMD3(1, 1, 1), SIMD3(0, 1, 1)], inf.texTop, 1.0)
            face([SIMD3(0, 0, 1), SIMD3(1, 0, 1), SIMD3(1, 0, 0), SIMD3(0, 0, 0)], inf.texBot, 0.55)
            face([SIMD3(0, 0, 1), SIMD3(0, 1, 1), SIMD3(1, 1, 1), SIMD3(1, 0, 1)], inf.texSide, 0.86)
            face([SIMD3(1, 0, 0), SIMD3(1, 1, 0), SIMD3(0, 1, 0), SIMD3(0, 0, 0)], inf.texSide, 0.80)
        } else {
            // torch: crossed quads
            func quad(_ pts: [SIMD3<Float>]) {
                let uv: [(Float, Float)] = [(0, 1), (1, 1), (1, 0), (0, 0)]
                for i in [0, 1, 2, 0, 2, 3] { vert(pts[i], uv[i].0, uv[i].1, inf.texSide, 1.0) }
            }
            quad([SIMD3(0, 0, 0.5), SIMD3(1, 0, 0.5), SIMD3(1, 1, 0.5), SIMD3(0, 1, 0.5)])
            quad([SIMD3(0.5, 0, 0), SIMD3(0.5, 0, 1), SIMD3(0.5, 1, 1), SIMD3(0.5, 1, 0)])
        }
        drawHeldVerts(enc, verts: verts, proj: proj, sky: sky, fogColor: fogColor)
    }

    private func drawHeldVerts(_ enc: MTLRenderCommandEncoder, verts: [Float],
                               proj: simd_float4x4, sky: SkyState, fogColor: SIMD3<Float>) {
        guard !verts.isEmpty else { return }
        let swingT = Float(game.swing)
        let dip = sin(swingT * .pi)
        let bobY = Float(sin(game.bob * 2.1)) * 0.018
        let model = translate(SIMD3<Float>(0.62, -0.68 + bobY - dip * 0.22, -1.6))
            * rotY(-0.55 - dip * 0.7) * rotX(0.10 + dip * 0.35)
            * scaleM(0.58) * translate(SIMD3<Float>(-0.5, -0.5, -0.5))
        var hu = Uniforms(mvp: proj * model, offset: SIMD4<Float>(0, 0, 0, 0),
                          cam: SIMD4<Float>(0, 0, 0, 0),
                          fogColor: SIMD4<Float>(fogColor.x, fogColor.y, fogColor.z, 1),
                          fogParams: SIMD4<Float>(900, 1000, sky.dayFactor, timeAcc))
        enc.setRenderPipelineState(worldPipe)
        enc.setDepthStencilState(depthWrite)
        enc.setFragmentTexture(atlasTex, index: 0)
        enc.setVertexBytes(verts, length: verts.count * 4, index: 0)
        enc.setVertexBytes(&hu, length: MemoryLayout<Uniforms>.stride, index: 1)
        enc.setFragmentBytes(&hu, length: MemoryLayout<Uniforms>.stride, index: 1)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: verts.count / 7)
    }
}
