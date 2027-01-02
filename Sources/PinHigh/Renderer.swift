import AppKit
import Metal
import MetalPerformanceShaders
import MetalFX
import simd
import GolfCore

struct Uniforms {
    var vp = float4x4(), shA = float4x4(), shB = float4x4(), cam = F4(), right = F4(), up = F4(), fwd = F4()
    var sun = F4(), sunCol = F4(), zenith = F4(), horizon = F4(), map = F4(), pin = F4(), wind = F4(), grid = F4(), cup = F4(0, 0, 0, -1), cupCol = F4()
}
struct Inst { var at: F4, look: F4 }
struct Light { var sun: F3, col: F3, zenith: F3, horizon: F3, exposure: Float
    static func of(_ t: Theme) -> Light {
        func dir(_ side: Float, _ high: Float) -> F3 { let a = side * .pi / 180, h = high * .pi / 180; return F3(sin(a) * cos(h), sin(h), cos(a) * cos(h)) }      // 0 is behind the player
        switch t { case .park: return Light(sun: dir(-58, 32), col: F3(7.4, 5.9, 4.0), zenith: F3(0.11, 0.30, 0.82), horizon: F3(0.66, 0.82, 1.00), exposure: 0.96)
        case .desert: return Light(sun: dir(64, 27), col: F3(7.8, 5.3, 3.0), zenith: F3(0.11, 0.27, 0.70), horizon: F3(1.02, 0.84, 0.66), exposure: 0.92)
        case .links: return Light(sun: dir(-66, 30), col: F3(7.4, 5.7, 3.7), zenith: F3(0.14, 0.32, 0.76), horizon: F3(0.76, 0.86, 0.98), exposure: 0.98)
        case .islands: return Light(sun: dir(-40, 50), col: F3(7.3, 6.4, 5.0), zenith: F3(0.07, 0.31, 0.90), horizon: F3(0.66, 0.92, 1.08), exposure: 0.95) }
    }
}

/// How finely to draw, from 0.55 to 1 of the screen. It goes down only when frames are really being missed, and works its way back up.
struct Sharpness {
    private(set) var scale = 0.8; private var good = 0, bad = 0, limit = 1.0, waited = 0
    mutating func step(fps: Double, goal: Double, gpu: Double) -> Double {
        waited += 1; if waited > 40 { limit = 1; waited = 0 }; if fps < goal * 0.93 && gpu > 550 / goal { bad += 1; good = 0 } else if fps > goal * 0.97 { good += 1; bad = 0 } else { good = 0 }
        if bad >= 2 { limit = max(0.55, scale - 0.07); scale = limit; bad = 0; waited = 0 } else if good >= 3 && scale + 0.05 <= limit + 0.001 { scale += 0.05; good = 0 }; return scale }
}

/// A hole made ready for drawing. Building it takes a moment, so it is done away from the main thread.
final class Stage {
    let hole: Hole, heights: MTLBuffer, tiles: MTLBuffer, edges: MTLTexture, soil: MTLTexture, deep: MTLTexture, outer: MTLBuffer?, outerCount: Int, plants: [[Inst]], light: Light; var shadow: MTLTexture?, shA = float4x4()
    init(_ h: Hole, _ d: MTLDevice) {
        hole = h; light = Light.of(h.theme); heights = d.makeBuffer(bytes: h.ground, length: h.ground.count * 4, options: .storageModeShared)!; let nx = h.nx, nz = h.nz
        var ix: [UInt32] = []; for j in 0..<32 { for i in 0..<32 { let a = UInt32(j * nx + i), b = a + 1, c = a + UInt32(nx), e = c + 1; ix += [a, e, b, a, c, e] } }; tiles = d.makeBuffer(bytes: ix, length: ix.count * 4, options: .storageModeShared)!
        // Edges of everything twice a metre, how the ground leans, and the shade under trees.
        let w = (nx - 1) * 2, t = (nz - 1) * 2; var A = [Float16](repeating: 0, count: w * t * 4), B = A
        var shade = [Float](repeating: 1, count: w * t); for q in h.trees where q.kind < 5 { let r = [3.0, 4.2, 2.2, 1.0, 1.3][q.kind] * q.size, cx = (q.x - h.x0) * 2, cz = (q.z - h.z0) * 2, n = Int(r * 2) + 1; for y in max(Int(cz) - n, 0)..<min(Int(cz) + n, t) { for x in max(Int(cx) - n, 0)..<min(Int(cx) + n, w) { let e = hypot(Double(x) - cx, Double(y) - cz) / 2 / r; if e < 1 { shade[y * w + x] *= Float(1 - 0.34 * (1 - e * e) - 0.26 * pow(1 - e, 4)) } } } }
        A.withUnsafeMutableBufferPointer { a in B.withUnsafeMutableBufferPointer { b in let a = a.baseAddress!, b = b.baseAddress!; DispatchQueue.concurrentPerform(iterations: t) { y in for x in 0..<w {
            let px = h.x0 + (Double(x) + 0.5) / 2, pz = h.z0 + (Double(y) + 0.5) / 2, e = h.edges(px, pz), s = h.slope(px, pz), k = (y * w + x) * 4; func c(_ v: Double) -> Float16 { Float16(clamp(v, -30, 60)) }
            a[k] = c(e.fair); a[k + 1] = c(e.green); a[k + 2] = c(e.bunker); a[k + 3] = c(e.tee); b[k] = Float16(s.x); b[k + 1] = Float16(s.y); b[k + 2] = Float16(max(shade[y * w + x], 0.34)); b[k + 3] = 1 } } } }
        func tex(_ f: MTLPixelFormat, _ w: Int, _ h: Int, _ p: UnsafeRawPointer, _ row: Int) -> MTLTexture { let q = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: w, height: h, mipmapped: false); q.usage = .shaderRead; let x = d.makeTexture(descriptor: q)!; x.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: p, bytesPerRow: row); return x }
        edges = tex(.rgba16Float, w, t, A, w * 8); soil = tex(.rgba16Float, w, t, B, w * 8); let H = h.ground.map { Float16($0) }; deep = tex(.r16Float, nx, nz, H, nx * 2)
        // The country beyond, coarser and coarser.
        if h.theme == .islands && h.spec.site == nil { outer = nil; outerCount = 0 } else {
            func axis(_ a: Double, _ n: Int) -> [Double] { var v = stride(from: 0, through: n - 1, by: 8).map { a + Double($0) }, s = 9.0; let far = h.spec.site == nil ? 1500.0 : 2300, grow = h.spec.site == nil ? 1.13 : 1.09; while v.last! < a + Double(n) + far { v.append(v.last! + s); v.insert(v[0] - s, at: 0); s *= grow }; return v }
            let X = axis(h.x0, nx), Z = axis(h.z0, nz), x1 = h.x0 + Double(nx - 1), z1 = h.z0 + Double(nz - 1); var P = [F3](repeating: F3(), count: X.count * Z.count)
            P.withUnsafeMutableBufferPointer { b in let p = b.baseAddress!; DispatchQueue.concurrentPerform(iterations: Z.count) { j in for i in X.indices { let x = X[i], z = Z[j], inside = x > h.x0 - 1 && x < x1 + 1 && z > h.z0 - 1 && z < z1 + 1; p[j * X.count + i] = F3(Float(x), Float(h.shape(x, z)) - (inside ? 0.7 : 0), Float(z)) } } }
            var m = Mesh(); m.style(.outer, F3(1, 1, 1)); let n = X.count; func at(_ i: Int, _ j: Int) -> F3 { P[min(max(j, 0), Z.count - 1) * n + min(max(i, 0), n - 1)] }; func nor(_ i: Int, _ j: Int) -> F3 { normalize(cross(at(i, j + 1) - at(i, j - 1), at(i + 1, j) - at(i - 1, j))) }
            for j in 0..<(Z.count - 1) { for i in 0..<(n - 1) where !(X[i] > h.x0 + 7 && X[i + 1] < x1 - 7 && Z[j] > h.z0 + 7 && Z[j + 1] < z1 - 7) { m.quad(at(i, j), at(i + 1, j), at(i + 1, j + 1), at(i, j + 1), [nor(i, j), nor(i + 1, j), nor(i + 1, j + 1), nor(i, j + 1)]) } }
            outerCount = m.v.count; outer = d.makeBuffer(bytes: m.v, length: m.v.count * 40, options: .storageModeShared)
        }
        var all = [[Inst]](repeating: [], count: 6); for q in h.trees { all[q.kind].append(Inst(at: F4(Float(q.x), Float(q.y), Float(q.z), Float(q.size)), look: F4(Float(q.turn), Float(q.tint), Float(q.kind), Float(q.x * 0.7 + q.z)))) }
        let bare = h.theme == .links ? 0.10 * h.spec.trees + 0.03 : h.theme == .park && h.spec.site != nil ? 0.25 + 0.65 * h.spec.trees : 1
        if h.outerLand {        // scenery nobody can reach
            var r = RNG(5); let gap = h.theme == .desert ? 17.0 : 9.5, x1 = h.x0 + Double(nx), z1 = h.z0 + Double(nz), far = 120.0
            for z in stride(from: h.z0 - far, to: z1 + far * 0.4, by: gap) { for x in stride(from: h.x0 - far, to: x1 + far, by: gap) where x < h.x0 || x > x1 || z < h.z0 || z > z1 { let px = x + r.next(0, gap), pz = z + r.next(0, gap), a = r.next(), s = r.next(0.8, 1.35), k = h.theme != .desert ? (a < 0.55 * bare ? (h.theme == .islands ? (a < 0.2 ? 2 : 0) : 0) : a < 0.92 * bare ? 1 : h.theme == .links && a > 0.86 ? 4 : -1) : a < 0.05 ? 3 : a < 0.30 ? 4 : a < 0.36 ? 5 : -1; if k < 0 { continue }; let y = h.shape(px, pz); if y > (h.spec.site == nil ? 30 : 200) || y < h.water + 1 { continue }; all[k].append(Inst(at: F4(Float(px), Float(y) - 0.3, Float(pz), Float(s)), look: F4(Float(a * 40), Float(r.next()), Float(k), Float(px)))) } } }
        plants = all
    }
}

/// What to draw this frame, besides the hole.
struct Frame {
    var camera = Camera(), time: Float = 0, wind = F3(), grid: Float = 0
    var balls: [(p: F3, c: F3)] = [], club: (kind: Int, look: Int, m: float4x4)?, lines: [Vert] = [], focus = F3(), blades = true, flag = true, cloth = 0
}

final class Renderer {
    let device: MTLDevice, queue: MTLCommandQueue
    var renderScale = 0.8; private(set) var gpuMS = 0.0
    private var pipes: [String: MTLRenderPipelineState] = [:], near: MTLDepthStencilState, look: MTLDepthStencilState, none: MTLDepthStencilState, less: MTLDepthStencilState
    private let noise: MTLTexture, leaf: MTLTexture, turf: MTLTexture, small: MTLTexture, blur: MPSImageGaussianBlur; private var targets: (color: MTLTexture, depth: MTLTexture, hdr: MTLTexture, half: MTLTexture, soft: MTLTexture, out: MTLTexture, far: MTLTexture, ao: MTLTexture, aoSoft: MTLTexture)?, scaler: MTLFXSpatialScaler?, outSize = SIMD2(0, 0)
    private var plants: [[(MTLBuffer, MTLBuffer, Int)]] = [], gear: [String: (MTLBuffer, Int)] = [:], spare: [MTLBuffer] = [], ring = 0; private let gate = DispatchSemaphore(value: 3)
    private(set) var stage: Stage?; private let stalks: MTLBuffer, tufts: MTLBuffer, growing: MTLComputePipelineState; static let blades = 250, room = 250 * 250

    init() throws {
        struct No: Error, CustomStringConvertible { let description: String }
        guard let d = MTLCreateSystemDefaultDevice(), let q = d.makeCommandQueue() else { throw No(description: "This Mac has no Metal graphics") }; device = d; queue = q
        let url = Bundle.main.url(forResource: "Shaders", withExtension: "metal") ?? URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Resources/Shaders.metal"); let lib = try d.makeLibrary(source: String(contentsOf: url, encoding: .utf8), options: nil)
        func depth(_ f: MTLCompareFunction, _ w: Bool) -> MTLDepthStencilState { let s = MTLDepthStencilDescriptor(); s.depthCompareFunction = f; s.isDepthWriteEnabled = w; return d.makeDepthStencilState(descriptor: s)! }
        near = depth(.greater, true); look = depth(.greater, false); none = depth(.greaterEqual, false); less = depth(.lessEqual, true)
        var made: [String: MTLRenderPipelineState] = [:]
        func pipe(_ n: String, _ v: String, _ f: String?, samples: Int = 4, color: MTLPixelFormat? = .rgba16Float, z: Bool = true, blend: Int = 0, cover: Bool = false) throws { let p = MTLRenderPipelineDescriptor(); p.vertexFunction = lib.makeFunction(name: v); p.fragmentFunction = f.flatMap { lib.makeFunction(name: $0) }; p.rasterSampleCount = samples; if let c = color { let a = p.colorAttachments[0]!; a.pixelFormat = c; if blend > 0 { a.isBlendingEnabled = true; a.sourceRGBBlendFactor = blend == 1 ? .sourceAlpha : .one; a.destinationRGBBlendFactor = .oneMinusSourceAlpha; a.destinationAlphaBlendFactor = .one } }; if z { p.depthAttachmentPixelFormat = .depth32Float }; p.isAlphaToCoverageEnabled = cover; made[n] = try d.makeRenderPipelineState(descriptor: p) }
        try pipe("sky", "fullV", "skyF"); try pipe("ground", "groundV", "groundF"); try pipe("blade", "bladeV", "bladeF"); try pipe("plant", "plantV", "thingF", cover: true); try pipe("thing", "thingV", "thingF"); try pipe("line", "thingV", "thingF", blend: 2); try pipe("water", "waterV", "waterF", blend: 1)
        try pipe("plantShadow", "plantShadowV", "shadowF", samples: 1, color: nil); try pipe("thingShadow", "thingShadowV", nil, samples: 1, color: nil); try pipe("small", "fullV", "smallF", samples: 1, z: false); try pipe("finish", "fullV", "finishF", samples: 1, color: .bgra8Unorm, z: false); try pipe("ao", "fullV", "aoF", samples: 1, color: .rg16Float, z: false); try pipe("aoSoft", "fullV", "aoSoftF", samples: 1, color: .rg16Float, z: false)
        pipes = made; noise = Paint.noise(d, q); leaf = Paint.leaves(d, q); turf = Paint.turf(d, q); blur = MPSImageGaussianBlur(device: d, sigma: 7); blur.edgeMode = .clamp
        let s = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: 1024, height: 1024, mipmapped: false); s.usage = [.renderTarget, .shaderRead]; s.storageMode = .private; small = d.makeTexture(descriptor: s)!
        func buf(_ m: Mesh) -> (MTLBuffer, Int) { (d.makeBuffer(bytes: m.v, length: m.v.count * 40, options: .storageModeShared)!, m.v.count) }
        /// Corners that are the same are kept once.
        func shared(_ m: Mesh) -> (MTLBuffer, MTLBuffer, Int) { var seen: [Vert: UInt32] = [:], v: [Vert] = [], ix: [UInt32] = []; for x in m.v { if let i = seen[x] { ix.append(i) } else { let i = UInt32(v.count); seen[x] = i; v.append(x); ix.append(i) } }; return (d.makeBuffer(bytes: v, length: v.count * 40, options: .storageModeShared)!, d.makeBuffer(bytes: ix, length: ix.count * 4, options: .storageModeShared)!, ix.count) }
        plants = Plants.all().map { $0.map(shared) }; gear = ["ball": buf(Gear.ball()), "pole": buf(Gear.pole()), "flag": buf(Gear.flag()), "marker": buf(Gear.marker())]
        let one: [UInt16] = [0, 1, 2, 1, 3, 2, 2, 3, 4], three = (0..<3).flatMap { b in one.map { $0 + UInt16(b * 5) } }; stalks = d.makeBuffer(bytes: three, length: three.count * 2, options: .storageModeShared)!
        tufts = d.makeBuffer(length: Renderer.room * 40, options: .storageModePrivate)!; growing = try d.makeComputePipelineState(function: lib.makeFunction(name: "bladeK")!)
        spare = (0..<3).map { _ in d.makeBuffer(length: 6 << 20, options: .storageModeShared)! }
    }

    private var cloths: [Int: MTLTexture] = [:]
    private func cloth(_ i: Int) -> MTLTexture { if let t = cloths[i] { return t }; let t = Flags.texture(i, device, queue); cloths[i] = t; return t }
    /// Puts a hole on screen, and draws the shadows of everything on it that stands still.
    func show(_ s: Stage) {
        if s.shadow == nil {
            let t = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: 4096, height: 4096, mipmapped: false); t.usage = [.renderTarget, .shaderRead]; t.storageMode = .private; s.shadow = device.makeTexture(descriptor: t)
            let h = s.hole, a = F3(Float(h.x0), 0, Float(h.z0)), b = a + F3(Float(h.nx), 0, Float(h.nz)), sun = s.light.sun, r = normalize(cross(F3(0, 1, 0), sun)), u = cross(sun, r); let mid = (a + b) / 2 + F3(0, 5, 0); var w: Float = 0, v: Float = 0; for c in [a, b, F3(a.x, 0, b.z), F3(b.x, 0, a.z)] { for y in [Float(-5), 30] { let q = c + F3(0, y, 0) - mid; w = max(w, abs(dot(q, r))); v = max(v, abs(dot(q, u))) } }
            s.shA = lightMatrix(center: mid, sun: sun, right: w, up: v, depth: 700)
            let p = MTLRenderPassDescriptor(); p.depthAttachment.texture = s.shadow; p.depthAttachment.loadAction = .clear; p.depthAttachment.clearDepth = 1; p.depthAttachment.storeAction = .store
            let c = queue.makeCommandBuffer()!, e = c.makeRenderCommandEncoder(descriptor: p)!; e.setDepthStencilState(less); e.setDepthClipMode(.clamp); e.setRenderPipelineState(pipes["plantShadow"]!); e.setFragmentTexture(leaf, index: 0); var S = s.shA; e.setVertexBytes(&S, length: 64, index: 2)
            for (k, list) in s.plants.enumerated() where !list.isEmpty { let i = device.makeBuffer(bytes: list, length: list.count * 32, options: .storageModeShared)!, m = plants[k][0]; e.setVertexBuffer(m.0, offset: 0, index: 0); e.setVertexBuffer(i, offset: 0, index: 1); e.drawIndexedPrimitives(type: .triangle, indexCount: m.2, indexType: .uint32, indexBuffer: m.1, indexBufferOffset: 0, instanceCount: list.count) }
            var M = move(F3(h.pin)) * size(F3(4, 1, 4)); e.setRenderPipelineState(pipes["thingShadow"]!); e.setVertexBytes(&M, length: 64, index: 1); let g = gear["pole"]!; e.setVertexBuffer(g.0, offset: 0, index: 0); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: g.1); e.endEncoding(); c.commit()
        }
        stage = s
    }
    private func size_(_ w: Int, _ h: Int, out: SIMD2<Int>) {
        guard targets == nil || targets!.color.width != w || targets!.color.height != h || outSize != out else { return }; outSize = out
        func t(_ f: MTLPixelFormat, _ w: Int, _ h: Int, _ n: Int = 1, _ u: MTLTextureUsage = [.renderTarget, .shaderRead]) -> MTLTexture { let q = MTLTextureDescriptor(); q.pixelFormat = f; q.width = w; q.height = h; q.usage = u; q.storageMode = n > 1 ? .memoryless : .private; if n > 1 { q.textureType = .type2DMultisample; q.sampleCount = n }; return device.makeTexture(descriptor: q)! }
        targets = (t(.rgba16Float, w, h, 4, .renderTarget), t(.depth32Float, w, h, 4, .renderTarget), t(.rgba16Float, w, h), t(.rgba16Float, w / 4, h / 4), t(.rgba16Float, w / 4, h / 4, 1, [.shaderRead, .shaderWrite]), t(.bgra8Unorm, w, h), t(.depth32Float, w, h), t(.rg16Float, w / 2, h / 2), t(.rg16Float, w / 2, h / 2)); scaler = nil
        if out.x > w, MTLFXSpatialScalerDescriptor.supportsDevice(device) { let d = MTLFXSpatialScalerDescriptor(); d.inputWidth = w; d.inputHeight = h; d.outputWidth = out.x; d.outputHeight = out.y; d.colorTextureFormat = .bgra8Unorm; d.outputTextureFormat = .bgra8Unorm; d.colorProcessingMode = .perceptual; scaler = d.makeSpatialScaler(device: device) }
    }

    /// Draws one picture into `target`. `present` is called with the commands before they are sent.
    func draw(_ f: Frame, into target: MTLTexture, wait: Bool = false, present: (MTLCommandBuffer) -> Void = { _ in }) {
        guard let s = stage else { return }; let out = SIMD2(target.width, target.height); let w = max(Int(Double(out.x) * renderScale) & ~1, 64), h = max(Int(Double(out.y) * renderScale) & ~1, 64); size_(w, h, out: out); let T = targets!
        gate.wait(); let c = queue.makeCommandBuffer()!; c.addCompletedHandler { [gate, weak self] b in gate.signal(); let ms = (b.gpuEndTime - b.gpuStartTime) * 1000; DispatchQueue.main.async { self?.gpuMS = ms } }
        let cam = f.camera, fwd = normalize(cam.look - cam.eye), right = normalize(cross(fwd, F3(0, 1, 0))), up = cross(right, fwd), ty = tan(cam.fov * .pi / 360), tx = ty * Float(w) / Float(h), hole = s.hole, L = s.light; var u = Uniforms()
        u.vp = perspective(tanX: tx, tanY: ty, near: 0.12) * viewMatrix(eye: cam.eye, right: right, up: up, fwd: fwd); u.shA = s.shA; u.shB = lightMatrix(center: f.focus + F3(0, 0.6, 0), sun: L.sun, right: 2.4, up: 2.4, depth: 6); u.cam = F4(cam.eye, f.time); u.right = F4(right, tx); u.up = F4(up, ty); u.fwd = F4(fwd, Float(hole.theme.rawValue))
        u.sun = F4(L.sun, 1); u.sunCol = F4(L.col, L.exposure); u.zenith = F4(L.zenith, 0); u.horizon = F4(L.horizon, min(max((-fwd.y - 0.6) / 0.35, 0), 1) * 0.88); u.map = F4(Float(hole.x0), Float(hole.z0), 1 / Float(hole.nx - 1), 1 / Float(hole.nz - 1)); u.pin = F4(F3(hole.pin), f.grid); u.wind = F4(f.wind.x, f.wind.z, Float(hole.water), 0.35 + simd_length(f.wind) * 0.16)
        let flatF = normalize(F3(fwd.x, 0, fwd.z) + F3(1e-5, 0, 0)), mid = cam.eye + flatF * 7.4; u.grid = F4(Float(hole.nx), mid.x, mid.z, hole.sea ? 1 : 0)
        if let b = f.balls.last(where: { simd_length(F3($0.p.x - Float(hole.pin.x), 0, $0.p.z - Float(hole.pin.z))) < 0.07 && $0.p.y < Float(hole.pin.y) + 0.005 }) { u.cup = F4(b.p + F3(0, 0.02135, 0), 0.02135); u.cupCol = F4(b.c, 1) }
        let buf = spare[ring]; ring = (ring + 1) % 3; var used = 0
        func put<T>(_ a: [T]) -> Int { let n = a.count * MemoryLayout<T>.stride; guard n > 0, used + n <= buf.length else { return -1 }; a.withUnsafeBytes { buf.contents().advanced(by: used).copyMemory(from: $0.baseAddress!, byteCount: n) }; let at = used; used = (used + n + 255) & ~255; return at }
        /// Everything that is not a plant and moves.
        let r0: Float = 0.02135, balls = f.balls.map { b -> float4x4 in let d = simd_distance(b.p, cam.eye), k = max(r0 * (1 + 0.25 * min(max((simd_distance(b.p, F3(hole.pin)) - 0.12) / 0.4, 0), 1)), d * 0.0023 * cam.fov / 50); return move(b.p + F3(0, k, 0)) * turn(b.p.z * 9 + b.p.x * 5, normalize(F3(1, 0.3, 0.2))) * size(F3(repeating: k)) }
        do {
            let p = MTLRenderPassDescriptor(); p.depthAttachment.texture = small; p.depthAttachment.loadAction = .clear; p.depthAttachment.clearDepth = 1; p.depthAttachment.storeAction = .store; let e = c.makeRenderCommandEncoder(descriptor: p)!; e.setDepthStencilState(less); e.setDepthClipMode(.clamp); e.setRenderPipelineState(pipes["thingShadow"]!); e.setVertexBytes(&u.shB, length: 64, index: 2)
            func thing(_ g: (MTLBuffer, Int), _ m: float4x4) { var m = m; e.setVertexBytes(&m, length: 64, index: 1); e.setVertexBuffer(g.0, offset: 0, index: 0); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: g.1) }
            for (i, b) in f.balls.enumerated() where simd_distance(b.p, f.focus) < 3 { thing(gear["ball"]!, balls[i]) }; if let k = f.club { thing(club(k.kind, k.look), k.m) }; e.endEncoding()
        }
        // The grass near the camera: pick what can be seen before drawing it.
        let grass = f.blades ? put([UInt32(27), 0, 0, 0, 0]) : -1
        if grass >= 0 { let e = c.makeComputeCommandEncoder()!; var room = UInt32(Renderer.room); e.setComputePipelineState(growing); e.setBuffer(s.heights, offset: 0, index: 0); e.setBuffer(tufts, offset: 0, index: 1); e.setBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 2); e.setBuffer(buf, offset: grass, index: 3); e.setBytes(&room, length: 4, index: 4); e.setTexture(noise, index: 0); e.setTexture(s.edges, index: 1); e.setTexture(s.soil, index: 2); e.dispatchThreads(MTLSize(width: Renderer.blades, height: Renderer.blades, depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1)); e.endEncoding() }
        let p = MTLRenderPassDescriptor(); p.colorAttachments[0].texture = T.color; p.colorAttachments[0].resolveTexture = T.hdr; p.colorAttachments[0].loadAction = .dontCare; p.colorAttachments[0].storeAction = .multisampleResolve; p.depthAttachment.texture = T.depth; p.depthAttachment.loadAction = .clear; p.depthAttachment.clearDepth = 0; p.depthAttachment.resolveTexture = T.far; p.depthAttachment.depthResolveFilter = .sample0; p.depthAttachment.storeAction = .multisampleResolve
        let e = c.makeRenderCommandEncoder(descriptor: p)!; e.setVertexBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 2); e.setFragmentBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 2); e.setFragmentTexture(noise, index: 0); e.setFragmentTexture(s.shadow, index: 3); e.setFragmentTexture(small, index: 4); e.setFragmentTexture(cloth(f.cloth), index: 5); e.setFragmentTexture(turf, index: 6); e.setDepthStencilState(near)
        // Leave out what is behind the camera or off to the side.
        let sideX = normalize(right - fwd * tx) , sideY = normalize(-right - fwd * tx); func seen(_ p: F3, _ r: Float) -> Bool { let q = p - cam.eye; return dot(q, fwd) > -r && dot(q, sideX) < r && dot(q, sideY) < r }
        func thing(_ g: (MTLBuffer, Int), _ m: float4x4) { var m = m; e.setVertexBytes(&m, length: 64, index: 1); e.setVertexBuffer(g.0, offset: 0, index: 0); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: g.1) }
        e.setRenderPipelineState(pipes["thing"]!); if let k = f.club { thing(club(k.kind, k.look), k.m) }; for b in balls { thing(gear["ball"]!, b) }
        let pin = F3(hole.pin), far = max(1, simd_distance(pin, cam.eye) / 55 * cam.fov / 50); if f.flag { thing(gear["pole"]!, move(pin) * size(F3(far, max(1, far * 0.42), far))); let d = atan2(-f.wind.z, f.wind.x), k = max(1, far * 0.42); thing(gear["flag"]!, move(pin) * turn(d, F3(0, 1, 0)) * size(F3(k, k, k))) }
        for x in [Float(-2.6), 2.6] { let q = hole.on(Double(x), -1.6); thing(gear["marker"]!, move(F3(q))) }
        e.setRenderPipelineState(pipes["ground"]!); e.setVertexBuffer(s.heights, offset: 0, index: 0); e.setFragmentTexture(s.edges, index: 1); e.setFragmentTexture(s.soil, index: 2)
        for j in stride(from: 0, to: hole.nz - 1, by: 32) { for i in stride(from: 0, to: hole.nx - 1, by: 32) { let k = j * hole.nx + i, m = F3(Float(hole.x0) + Float(i) + 16, hole.ground[k + 16 * hole.nx + 16], Float(hole.z0) + Float(j) + 16); if seen(m, 30) { e.drawIndexedPrimitives(type: .triangle, indexCount: 6144, indexType: .uint32, indexBuffer: s.tiles, indexBufferOffset: 0, instanceCount: 1, baseVertex: k, baseInstance: 0) } } }
        if grass >= 0 { e.setRenderPipelineState(pipes["blade"]!); e.setVertexBuffer(tufts, offset: 0, index: 0); e.drawIndexedPrimitives(type: .triangle, indexType: .uint16, indexBuffer: stalks, indexBufferOffset: 0, indirectBuffer: buf, indirectBufferOffset: grass) }
        if let o = s.outer { e.setRenderPipelineState(pipes["thing"]!); thing((o, s.outerCount), matrix_identity_float4x4) }
        e.setRenderPipelineState(pipes["plant"]!); e.setFragmentTexture(leaf, index: 1)
        for (k, list) in s.plants.enumerated() where !list.isEmpty { let tall: Float = [7, 7, 7, 4, 1.5, 1.5][k]; var a: [Inst] = [], b: [Inst] = []; let edge: Float = [72, 58, 80, 50, 26, 40][k]; for i in list { let p = i.at.xyz + F3(0, tall * 0.8, 0), d = simd_distance(p, cam.eye); if (k < 4 || d < 170) && seen(p, tall * i.at.w * 1.2) { if d < edge { a.append(i) } else { b.append(i) } } }
            for (n, l) in [a, b].enumerated() { let at = put(l); if at >= 0 { let m = plants[k][n]; e.setVertexBuffer(m.0, offset: 0, index: 0); e.setVertexBuffer(buf, offset: at, index: 1); e.drawIndexedPrimitives(type: .triangle, indexCount: m.2, indexType: .uint32, indexBuffer: m.1, indexBufferOffset: 0, instanceCount: l.count) } } }
        e.setRenderPipelineState(pipes["sky"]!); e.setDepthStencilState(none); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        if hole.water > -50 { e.setDepthStencilState(look); e.setRenderPipelineState(pipes["water"]!); e.setFragmentTexture(s.deep, index: 1); let g: Float = hole.sea ? 6000 : 0, x0 = Float(hole.x0) - g, z0 = Float(hole.z0) - g, x1 = Float(hole.x0) + Float(hole.nx - 1) + g, z1 = Float(hole.z0) + Float(hole.nz - 1) + g; var q = [F4(x0, z0, 0, 0), F4(x1, z0, 0, 0), F4(x0, z1, 0, 0), F4(x1, z1, 0, 0)]; e.setVertexBytes(&q, length: 64, index: 0); e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4) }
        let at = put(f.lines); if at >= 0 { e.setDepthStencilState(look); e.setRenderPipelineState(pipes["line"]!); var m = matrix_identity_float4x4; e.setVertexBytes(&m, length: 64, index: 1); e.setVertexBuffer(buf, offset: at, index: 0); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: f.lines.count) }
        e.endEncoding()
        func full(_ n: String, _ to: MTLTexture, _ a: MTLTexture, _ b: MTLTexture? = nil, _ more: MTLTexture? = nil, _ deep: MTLTexture? = nil) { let p = MTLRenderPassDescriptor(); p.colorAttachments[0].texture = to; p.colorAttachments[0].loadAction = .dontCare; p.colorAttachments[0].storeAction = .store; let e = c.makeRenderCommandEncoder(descriptor: p)!; e.setRenderPipelineState(pipes[n]!); e.setFragmentBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 2); e.setFragmentTexture(a, index: 0); e.setFragmentTexture(b, index: 1); e.setFragmentTexture(more, index: 2); e.setFragmentTexture(deep, index: 3); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3); e.endEncoding() }
        full("ao", T.ao, T.far); full("aoSoft", T.aoSoft, T.ao); full("small", T.half, T.hdr); blur.encode(commandBuffer: c, sourceTexture: T.half, destinationTexture: T.soft)
        if let x = scaler { full("finish", T.out, T.hdr, T.soft, T.aoSoft, T.far); x.colorTexture = T.out; x.outputTexture = target; x.encode(commandBuffer: c) } else { full("finish", target, T.hdr, T.soft, T.aoSoft, T.far) }
        present(c); c.commit(); if wait { c.waitUntilCompleted() }
    }
    /// A picture to look at, for tests and the menu.
    /// A club in one of its looks, made the first time it is wanted.
    private func club(_ kind: Int, _ look: Int) -> (MTLBuffer, Int) { let k = "club\(kind) \(look)"; if let g = gear[k] { return g }; let m = Gear.club(kind, look), g = (device.makeBuffer(bytes: m.v, length: m.v.count * MemoryLayout<Vert>.stride, options: .storageModeShared)!, m.v.count); gear[k] = g; return g }
    func picture(_ f: Frame, _ w: Int, _ h: Int) -> CGImage {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false); d.usage = [.renderTarget, .shaderRead, .shaderWrite]; d.storageMode = .private; let t = device.makeTexture(descriptor: d)!; let b = device.makeBuffer(length: w * h * 4, options: .storageModeShared)!
        draw(f, into: t, wait: true); let c = queue.makeCommandBuffer()!, e = c.makeBlitCommandEncoder()!; e.copy(from: t, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(), sourceSize: MTLSize(width: w, height: h, depth: 1), to: b, destinationOffset: 0, destinationBytesPerRow: w * 4, destinationBytesPerImage: w * h * 4); e.endEncoding(); c.commit(); c.waitUntilCompleted()
        let p = CGDataProvider(data: Data(bytes: b.contents(), count: w * h * 4) as CFData)!; return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue), provider: p, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
    }
}
