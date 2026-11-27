import Foundation
import simd

let CHUNK = 16
let WORLD_H = 80
let SEA_LEVEL = 30

struct ChunkPos: Hashable {
    var x: Int
    var z: Int
}

@inline(__always) func lidx(_ x: Int, _ y: Int, _ z: Int) -> Int { (y << 8) | (z << 4) | x }

final class Chunk {
    let pos: ChunkPos
    var blocks = [UInt8](repeating: 0, count: CHUNK * CHUNK * WORLD_H)
    var sky = [UInt8](repeating: 0, count: CHUNK * CHUNK * WORLD_H)
    var blk = [UInt8](repeating: 0, count: CHUNK * CHUNK * WORLD_H)
    var generated = false
    init(pos: ChunkPos) { self.pos = pos }
}

struct RayHit {
    var bx: Int, by: Int, bz: Int      // hit block
    var px: Int, py: Int, pz: Int      // adjacent placement cell
    var id: UInt8
}

// ============================================================= seeded noise
struct Noise {
    let seed: Double
    @inline(__always) func hash2(_ x: Double, _ y: Double, _ o: Double) -> Double {
        let v = sin(x * 127.1 + y * 311.7 + seed * 74.3 + o * 53.7) * 43758.5453123
        return v - v.rounded(.down)
    }
    @inline(__always) func hash3(_ x: Double, _ y: Double, _ z: Double, _ o: Double) -> Double {
        let v = sin(x * 12.9898 + y * 78.233 + z * 37.719 + seed * 91.3 + o * 17.98) * 43758.5453
        return v - v.rounded(.down)
    }
    func vnoise(_ x: Double, _ y: Double, _ o: Double) -> Double {
        let x0 = x.rounded(.down), y0 = y.rounded(.down)
        let fx = x - x0, fy = y - y0
        let ux = fx * fx * (3 - 2 * fx), uy = fy * fy * (3 - 2 * fy)
        let a = hash2(x0, y0, o), b = hash2(x0 + 1, y0, o)
        let c = hash2(x0, y0 + 1, o), d = hash2(x0 + 1, y0 + 1, o)
        return a * (1 - ux) * (1 - uy) + b * ux * (1 - uy) + c * (1 - ux) * uy + d * ux * uy
    }
    func vnoise3(_ x: Double, _ y: Double, _ z: Double, _ o: Double) -> Double {
        let x0 = x.rounded(.down), y0 = y.rounded(.down), z0 = z.rounded(.down)
        let fx = x - x0, fy = y - y0, fz = z - z0
        let ux = fx * fx * (3 - 2 * fx), uy = fy * fy * (3 - 2 * fy), uz = fz * fz * (3 - 2 * fz)
        func h(_ i: Double, _ j: Double, _ k: Double) -> Double { hash3(i, j, k, o) }
        let c00 = h(x0, y0, z0) * (1 - ux) + h(x0 + 1, y0, z0) * ux
        let c10 = h(x0, y0 + 1, z0) * (1 - ux) + h(x0 + 1, y0 + 1, z0) * ux
        let c01 = h(x0, y0, z0 + 1) * (1 - ux) + h(x0 + 1, y0, z0 + 1) * ux
        let c11 = h(x0, y0 + 1, z0 + 1) * (1 - ux) + h(x0 + 1, y0 + 1, z0 + 1) * ux
        let c0 = c00 * (1 - uy) + c10 * uy
        let c1 = c01 * (1 - uy) + c11 * uy
        return c0 * (1 - uz) + c1 * uz
    }
    func fbm(_ x: Double, _ y: Double, octaves: Int, _ o: Double) -> Double {
        var n = 0.0, amp = 1.0, sum = 0.0, f = 1.0
        for _ in 0..<octaves {
            n += vnoise(x * f, y * f, o) * amp
            sum += amp; amp *= 0.5; f *= 2
        }
        return n / sum
    }
}

// ============================================================= meshing tables
struct Face {
    let n: (Int, Int, Int), u: (Int, Int, Int), v: (Int, Int, Int)
    let top: Bool, bot: Bool
    let shade: Float
}
let FACES: [Face] = [
    Face(n: (1, 0, 0), u: (0, 1, 0), v: (0, 0, 1), top: false, bot: false, shade: 0.72),
    Face(n: (-1, 0, 0), u: (0, 1, 0), v: (0, 0, 1), top: false, bot: false, shade: 0.66),
    Face(n: (0, 1, 0), u: (1, 0, 0), v: (0, 0, 1), top: true, bot: false, shade: 1.00),
    Face(n: (0, -1, 0), u: (1, 0, 0), v: (0, 0, 1), top: false, bot: true, shade: 0.55),
    Face(n: (0, 0, 1), u: (1, 0, 0), v: (0, 1, 0), top: false, bot: false, shade: 0.86),
    Face(n: (0, 0, -1), u: (1, 0, 0), v: (0, 1, 0), top: false, bot: false, shade: 0.80),
]
let AO_LEVEL: [Float] = [0.55, 0.75, 0.9, 1.0]
let CORNERS: [(Int, Int)] = [(-1, -1), (1, -1), (1, 1), (-1, 1)]

// ============================================================= world
final class World {
    let noise: Noise
    var chunks: [ChunkPos: Chunk] = [:]
    var edits: [ChunkPos: [Int: UInt8]] = [:]
    var dirtyMesh = Set<ChunkPos>()

    init(seed: Double, edits: [ChunkPos: [Int: UInt8]] = [:]) {
        self.noise = Noise(seed: seed)
        self.edits = edits
    }

    // --------------------------------------------------------- access
    @inline(__always) func chunkPos(_ x: Int, _ z: Int) -> ChunkPos { ChunkPos(x: x >> 4, z: z >> 4) }

    private var cacheKey = ChunkPos(x: Int.min, z: Int.min)
    private var cacheChunk: Chunk?
    @inline(__always) func chunkAt(_ p: ChunkPos) -> Chunk? {
        if p == cacheKey { return cacheChunk }
        let c = chunks[p]
        cacheKey = p; cacheChunk = c
        return c
    }
    private func invalidateCache() { cacheKey = ChunkPos(x: Int.min, z: Int.min); cacheChunk = nil }

    /// Missing chunks read as STONE (solid sentinel); above/below world = air/bedrock.
    func block(_ x: Int, _ y: Int, _ z: Int) -> UInt8 {
        if y < 0 { return BEDROCK }
        if y >= WORLD_H { return AIR }
        guard let c = chunkAt(chunkPos(x, z)) else { return STONE }
        return c.blocks[lidx(x & 15, y, z & 15)]
    }
    func skyAt(_ x: Int, _ y: Int, _ z: Int) -> Int {
        if y >= WORLD_H { return 15 }
        if y < 0 { return 0 }
        guard let c = chunkAt(chunkPos(x, z)) else { return 15 }
        return Int(c.sky[lidx(x & 15, y, z & 15)])
    }
    func blkAt(_ x: Int, _ y: Int, _ z: Int) -> Int {
        guard y >= 0, y < WORLD_H, let c = chunkAt(chunkPos(x, z)) else { return 0 }
        return Int(c.blk[lidx(x & 15, y, z & 15)])
    }
    func setBlock(_ x: Int, _ y: Int, _ z: Int, _ v: UInt8, record: Bool) {
        guard y >= 0, y < WORLD_H else { return }
        let cp = chunkPos(x, z)
        guard let c = chunkAt(cp) else { return }
        let i = lidx(x & 15, y, z & 15)
        c.blocks[i] = v
        if record { edits[cp, default: [:]][i] = v }
    }

    /// Player edit: set + relight + queue remeshes. Returns affected chunk set.
    @discardableResult
    func editBlock(_ x: Int, _ y: Int, _ z: Int, _ v: UInt8) -> Set<ChunkPos> {
        setBlock(x, y, z, v, record: true)
        let cp = chunkPos(x, z)
        var changed = relight(center: cp, radius: 1)
        changed.insert(cp)
        // border edits touch the neighbor's mesh
        let lx = x & 15, lz = z & 15
        if lx == 0 { changed.insert(ChunkPos(x: cp.x - 1, z: cp.z)) }
        if lx == 15 { changed.insert(ChunkPos(x: cp.x + 1, z: cp.z)) }
        if lz == 0 { changed.insert(ChunkPos(x: cp.x, z: cp.z - 1)) }
        if lz == 15 { changed.insert(ChunkPos(x: cp.x, z: cp.z + 1)) }
        for p in changed where chunks[p] != nil { dirtyMesh.insert(p) }
        return changed
    }

    /// Batch edit (explosions): one relight pass for the whole set.
    @discardableResult
    func editBlocks(_ list: [(Int, Int, Int, UInt8)]) -> Set<ChunkPos> {
        guard !list.isEmpty else { return [] }
        var touched = Set<ChunkPos>()
        var sx = 0, sz = 0
        for (x, y, z, v) in list {
            setBlock(x, y, z, v, record: true)
            touched.insert(chunkPos(x, z))
            sx += x; sz += z
        }
        let center = chunkPos(sx / list.count, sz / list.count)
        var changed = relight(center: center, radius: 2)
        changed.formUnion(touched)
        for p in touched {
            for d in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                changed.insert(ChunkPos(x: p.x + d.0, z: p.z + d.1))
            }
        }
        for p in changed where chunks[p] != nil { dirtyMesh.insert(p) }
        return changed
    }

    // --------------------------------------------------------- terrain shape
    func terrainHeight(_ x: Int, _ z: Int) -> Int {
        let fx = Double(x), fz = Double(z)
        let cont = noise.fbm(fx * 0.004, fz * 0.004, octaves: 3, 11)
        let hill = noise.fbm(fx * 0.02, fz * 0.02, octaves: 4, 23)
        let mntN = noise.fbm(fx * 0.008, fz * 0.008, octaves: 4, 37)
        let mnt = pow(max(0, mntN - 0.55) / 0.45, 2.0) * 100
        let h = 16.0 + cont * 26 + hill * 9 + mnt
        return min(WORLD_H - 8, max(2, Int(h)))
    }
    func temperature(_ x: Int, _ z: Int) -> Double { noise.fbm(Double(x) * 0.003, Double(z) * 0.003, octaves: 2, 53) }
    func forestness(_ x: Int, _ z: Int) -> Double { noise.fbm(Double(x) * 0.012, Double(z) * 0.012, octaves: 2, 71) }

    func biomeName(_ x: Int, _ z: Int) -> String {
        let h = terrainHeight(x, z)
        if h <= SEA_LEVEL { return "Ocean" }
        if h >= 56 { return "Snowy Peaks" }
        let t = temperature(x, z)
        if t > 0.68 { return "Desert" }
        if t < 0.25 { return "Snowy Plains" }
        return forestness(x, z) > 0.5 ? "Forest" : "Plains"
    }

    private func treeAt(_ x: Int, _ z: Int) -> Int {
        // returns trunk height, 0 = no tree
        let h = terrainHeight(x, z)
        guard h > SEA_LEVEL + 1, h < 62 else { return 0 }
        let t = temperature(x, z)
        guard t <= 0.68 else { return 0 }                       // no trees in desert
        let density = forestness(x, z) > 0.5 ? 0.028 : 0.004
        guard noise.hash2(Double(x) * 13.37, Double(z) * 7.77, 83) < density else { return 0 }
        return 4 + Int(noise.hash2(Double(x), Double(z), 97) * 2.99)
    }
    private func cactusAt(_ x: Int, _ z: Int) -> Int {
        let h = terrainHeight(x, z)
        guard h > SEA_LEVEL + 1, temperature(x, z) > 0.68 else { return 0 }
        guard noise.hash2(Double(x) * 3.1, Double(z) * 9.3, 87) < 0.006 else { return 0 }
        return 1 + Int(noise.hash2(Double(x), Double(z), 89) * 2.5)
    }

    private func caveAt(_ x: Int, _ y: Int, _ z: Int) -> Bool {
        let fx = Double(x), fy = Double(y), fz = Double(z)
        let n1 = noise.vnoise3(fx * 0.075, fy * 0.10, fz * 0.075, 91)
        let n2 = noise.vnoise3(fx * 0.075, fy * 0.10, fz * 0.075, 113)
        if abs(n1 - 0.5) < 0.052 && abs(n2 - 0.5) < 0.052 { return true }     // spaghetti tunnels
        if y < 26 && noise.vnoise3(fx * 0.04, fy * 0.06, fz * 0.04, 131) > 0.79 { return true }  // caverns
        return false
    }

    // --------------------------------------------------------- generation
    func generateChunk(at pos: ChunkPos) {
        guard chunks[pos] == nil else { return }
        let c = Chunk(pos: pos)
        let bx = pos.x << 4, bz = pos.z << 4

        for lx in 0..<CHUNK { for lz in 0..<CHUNK {
            let gx = bx + lx, gz = bz + lz
            let h = terrainHeight(gx, gz)
            let temp = temperature(gx, gz)
            let desert = temp > 0.68
            let snowyTop = h >= 56 || (temp < 0.25 && h > SEA_LEVEL + 1)
            let beach = h <= SEA_LEVEL + 1

            for y in 0...h {
                var t: UInt8 = STONE
                if beach || desert {
                    if y >= h - 3 { t = SAND }
                } else if y == h {
                    t = snowyTop ? SNOW : GRASS
                } else if y >= h - 3 {
                    t = DIRT
                }
                c.blocks[lidx(lx, y, lz)] = t
            }
            // caves (keep a sealed roof near the surface / ocean floor)
            let carveTop = h - (beach ? 6 : 3)
            if carveTop > 2 {
                for y in 2..<carveTop where caveAt(gx, y, gz) {
                    c.blocks[lidx(lx, y, lz)] = AIR
                }
            }
            // ores in remaining stone
            for y in 2..<h where c.blocks[lidx(lx, y, lz)] == STONE {
                let fx = Double(gx), fy = Double(y), fz = Double(gz)
                if y < 14, noise.hash3(fx, fy, fz, 151) < 0.003 { c.blocks[lidx(lx, y, lz)] = DIAMOND_ORE }
                else if y < 20, noise.hash3(fx, fy, fz, 157) < 0.004 { c.blocks[lidx(lx, y, lz)] = GOLD_ORE }
                else if y < 34, noise.hash3(fx, fy, fz, 163) < 0.008 { c.blocks[lidx(lx, y, lz)] = IRON_ORE }
                else if y < 50, noise.hash3(fx, fy, fz, 167) < 0.011 { c.blocks[lidx(lx, y, lz)] = COAL_ORE }
            }
            // bedrock floor
            c.blocks[lidx(lx, 0, lz)] = BEDROCK
            if noise.hash2(Double(gx), Double(gz), 171) < 0.5 { c.blocks[lidx(lx, 1, lz)] = BEDROCK }
            // ocean water
            if h < SEA_LEVEL {
                for y in (h + 1)...SEA_LEVEL where c.blocks[lidx(lx, y, lz)] == AIR {
                    c.blocks[lidx(lx, y, lz)] = WATER
                }
            }
        }}

        // trees & cacti (scan a margin so trees crossing the border are consistent)
        for tx in (bx - 3)...(bx + CHUNK + 2) { for tz in (bz - 3)...(bz + CHUNK + 2) {
            let cactus = cactusAt(tx, tz)
            if cactus > 0 {
                let h = terrainHeight(tx, tz)
                for dy in 1...cactus {
                    write(c, tx, h + dy, tz, CACTUS, onlyAir: true)
                }
                continue
            }
            let th = treeAt(tx, tz)
            guard th > 0 else { continue }
            let h = terrainHeight(tx, tz)
            for dy in 1...th { write(c, tx, h + dy, tz, LOG, onlyAir: false) }
            let cy = h + th
            for dx in -2...2 { for dz in -2...2 { for dy in -1...1 {
                let d = abs(dx) + abs(dz) + abs(dy)
                if d <= 3 && !(dx == 0 && dz == 0 && dy < 1) {
                    write(c, tx + dx, cy + dy, tz + dz, LEAVES, onlyAir: true)
                }
            }}}
            write(c, tx, cy + 1, tz, LEAVES, onlyAir: true)
        }}

        // re-apply player edits
        if let e = edits[pos] {
            for (i, v) in e { c.blocks[i] = v }
        }
        c.generated = true
        chunks[pos] = c
        invalidateCache()
    }

    private func write(_ c: Chunk, _ gx: Int, _ y: Int, _ gz: Int, _ v: UInt8, onlyAir: Bool) {
        let lx = gx - (c.pos.x << 4), lz = gz - (c.pos.z << 4)
        guard lx >= 0, lx < CHUNK, lz >= 0, lz < CHUNK, y >= 1, y < WORLD_H else { return }
        let i = lidx(lx, y, lz)
        if onlyAir && c.blocks[i] != AIR { return }
        c.blocks[i] = v
    }

    // --------------------------------------------------------- lighting
    // Packed BFS node: light(5) | y(7) | zi(21) | xi(21), coords offset by 2^20 (world spans ±1M blocks).
    @inline(__always) private func pack(_ x: Int, _ y: Int, _ z: Int, _ l: Int) -> Int64 {
        Int64(l) << 49 | Int64(y) << 42 | Int64((z + 1_048_576) & 0x1F_FFFF) << 21 | Int64((x + 1_048_576) & 0x1F_FFFF)
    }
    @inline(__always) private func unpack(_ n: Int64) -> (Int, Int, Int, Int) {
        (Int(n & 0x1F_FFFF) - 1_048_576, Int((n >> 42) & 0x7F), Int((n >> 21) & 0x1F_FFFF) - 1_048_576, Int(n >> 49))
    }

    /// Recompute lighting for the loaded chunks in a square region. Returns chunks whose light changed
    /// (already expanded by one ring so border-sampling meshes get rebuilt).
    @discardableResult
    func relight(center: ChunkPos, radius: Int) -> Set<ChunkPos> {
        var region: [Chunk] = []
        var regionSet = Set<ChunkPos>()
        for dz in -radius...radius { for dx in -radius...radius {
            let p = ChunkPos(x: center.x + dx, z: center.z + dz)
            if let c = chunks[p], c.generated { region.append(c); regionSet.insert(p) }
        }}
        guard !region.isEmpty else { return [] }

        var oldLight: [ChunkPos: ([UInt8], [UInt8])] = [:]
        for c in region { oldLight[c.pos] = (c.sky, c.blk) }

        var squeue = [Int64](); squeue.reserveCapacity(1 << 15)
        var bqueue = [Int64](); bqueue.reserveCapacity(1 << 12)

        // 1) sky columns + clear block light + collect emissive seeds
        for c in region {
            let bx = c.pos.x << 4, bz = c.pos.z << 4
            for lx in 0..<CHUNK { for lz in 0..<CHUNK {
                var level = 15
                var y = WORLD_H - 1
                while y >= 0 {
                    let i = lidx(lx, y, lz)
                    let op = BLOCKS[Int(c.blocks[i])].opacity
                    if op > 0 { level = max(0, level - op) }
                    c.sky[i] = UInt8(level)
                    if level > 1 { squeue.append(pack(bx + lx, y, bz + lz, level)) }
                    y -= 1
                }
            }}
            for i in 0..<c.blk.count { c.blk[i] = 0 }
            for y in 0..<WORLD_H { for lz in 0..<CHUNK { for lx in 0..<CHUNK {
                let i = lidx(lx, y, lz)
                let em = BLOCKS[Int(c.blocks[i])].emission
                if em > 0 {
                    c.blk[i] = UInt8(em)
                    bqueue.append(pack(bx + lx, y, bz + lz, em))
                }
            }}}
        }

        // 2) seeds from loaded chunks just outside the region border
        let minX = (center.x - radius) << 4, maxX = ((center.x + radius) << 4) + 15
        let minZ = (center.z - radius) << 4, maxZ = ((center.z + radius) << 4) + 15
        func borderSeed(_ x: Int, _ y: Int, _ z: Int) {
            guard chunkAt(chunkPos(x, z)) != nil else { return }
            let s = skyAt(x, y, z)
            if s > 1 { squeue.append(pack(x, y, z, s)) }
            let b = blkAt(x, y, z)
            if b > 1 { bqueue.append(pack(x, y, z, b)) }
        }
        for y in 0..<WORLD_H {
            for x in minX...maxX { borderSeed(x, y, minZ - 1); borderSeed(x, y, maxZ + 1) }
            for z in minZ...maxZ { borderSeed(minX - 1, y, z); borderSeed(maxX + 1, y, z) }
        }

        // 3) flood
        flood(&squeue, sky: true, regionSet: regionSet)
        flood(&bqueue, sky: false, regionSet: regionSet)

        var changed = Set<ChunkPos>()
        for c in region {
            if let old = oldLight[c.pos], old.0 != c.sky || old.1 != c.blk {
                changed.insert(c.pos)
            }
        }
        // meshes sample neighbor light: rebuild the ring around changed chunks too
        for p in changed {
            for dz in -1...1 { for dx in -1...1 {
                let q = ChunkPos(x: p.x + dx, z: p.z + dz)
                if chunks[q] != nil { changed.insert(q) }
            }}
        }
        return changed
    }

    private func flood(_ queue: inout [Int64], sky: Bool, regionSet: Set<ChunkPos>) {
        var head = 0
        var lastPos = ChunkPos(x: Int.min, z: Int.min)
        var lastChunk: Chunk?
        @inline(__always) func chunkFor(_ x: Int, _ z: Int) -> Chunk? {
            let p = ChunkPos(x: x >> 4, z: z >> 4)
            if p == lastPos { return lastChunk }
            lastPos = p
            lastChunk = regionSet.contains(p) ? chunks[p] : nil
            return lastChunk
        }
        let dirs: [(Int, Int, Int)] = [(1, 0, 0), (-1, 0, 0), (0, 1, 0), (0, -1, 0), (0, 0, 1), (0, 0, -1)]
        while head < queue.count {
            let (x, y, z, l) = unpack(queue[head]); head += 1
            for (dx, dy, dz) in dirs {
                let nx = x + dx, ny = y + dy, nz = z + dz
                guard ny >= 0, ny < WORLD_H, let c = chunkFor(nx, nz) else { continue }
                let i = lidx(nx & 15, ny, nz & 15)
                let op = BLOCKS[Int(c.blocks[i])].opacity
                guard op < 15 else { continue }
                var t: Int
                if sky && dy == -1 && l == 15 && op == 0 {
                    t = 15                                       // skylight falls straight down
                } else {
                    t = l - max(1, op)
                }
                guard t > 0 else { continue }
                if sky {
                    if Int(c.sky[i]) < t { c.sky[i] = UInt8(t); queue.append(pack(nx, ny, nz, t)) }
                } else {
                    if Int(c.blk[i]) < t { c.blk[i] = UInt8(t); queue.append(pack(nx, ny, nz, t)) }
                }
            }
        }
    }

    func lightAll() {
        guard let any = chunks.values.first else { return }
        var minX = any.pos.x, maxX = any.pos.x, minZ = any.pos.z, maxZ = any.pos.z
        for p in chunks.keys {
            minX = min(minX, p.x); maxX = max(maxX, p.x)
            minZ = min(minZ, p.z); maxZ = max(maxZ, p.z)
        }
        let cx = (minX + maxX) / 2, cz = (minZ + maxZ) / 2
        let r = max(maxX - minX, maxZ - minZ) / 2 + 1
        _ = relight(center: ChunkPos(x: cx, z: cz), radius: r)
    }

    // --------------------------------------------------------- streaming
    private static let ringOffsets: [(Int, Int)] = {
        var offs: [(Int, Int)] = []
        for dz in -12...12 { for dx in -12...12 { offs.append((dx, dz)) } }
        offs.sort { $0.0 * $0.0 + $0.1 * $0.1 < $1.0 * $1.0 + $1.1 * $1.1 }
        return offs
    }()

    /// Generate up to `budget` missing chunks near the player. Returns true if work was done.
    @discardableResult
    func streamStep(center: ChunkPos, genRadius: Int, budget: Int) -> Bool {
        var done = 0
        for (dx, dz) in World.ringOffsets {
            if done >= budget { break }
            guard abs(dx) <= genRadius, abs(dz) <= genRadius else { continue }
            let p = ChunkPos(x: center.x + dx, z: center.z + dz)
            guard chunks[p] == nil else { continue }
            generateChunk(at: p)
            var affected = relight(center: p, radius: 1)
            affected.insert(p)
            for ddz in -1...1 { for ddx in -1...1 {
                affected.insert(ChunkPos(x: p.x + ddx, z: p.z + ddz))
            }}
            for q in affected where chunks[q] != nil { dirtyMesh.insert(q) }
            done += 1
        }
        return done > 0
    }

    func unloadFar(center: ChunkPos, keepRadius: Int) {
        var toRemove: [ChunkPos] = []
        for p in chunks.keys {
            if max(abs(p.x - center.x), abs(p.z - center.z)) > keepRadius { toRemove.append(p) }
        }
        for p in toRemove {
            chunks.removeValue(forKey: p)
            dirtyMesh.remove(p)
        }
        if !toRemove.isEmpty { invalidateCache() }
    }

    func meshReady(_ p: ChunkPos) -> Bool {
        guard chunks[p]?.generated == true else { return false }
        for dz in -1...1 { for dx in -1...1 {
            if chunks[ChunkPos(x: p.x + dx, z: p.z + dz)]?.generated != true { return false }
        }}
        return true
    }

    // --------------------------------------------------------- meshing
    /// Returns interleaved vertex data. Opaque: 7 floats (pos3, uv2, sky, blk).
    /// Water: 8 floats (pos3, uv2, sky, blk, wave).
    func buildMesh(_ pos: ChunkPos) -> (opaque: [Float], water: [Float])? {
        guard meshReady(pos), let chunk = chunks[pos] else { return nil }
        var op: [Float] = []; op.reserveCapacity(1 << 16)
        var wa: [Float] = []; wa.reserveCapacity(1 << 12)
        let bx = pos.x << 4, bz = pos.z << 4

        for lx in 0..<CHUNK { for lz in 0..<CHUNK { for y in 0..<WORLD_H {
            let t = chunk.blocks[lidx(lx, y, lz)]
            if t == AIR { continue }
            let x = bx + lx, z = bz + lz
            let inf = BLOCKS[Int(t)]

            if !inf.cube {                       // torch cross
                emitCross(x, y, z, tile: inf.texSide, into: &op)
                continue
            }
            for (fi, f) in FACES.enumerated() {
                let nb = block(x + f.n.0, y + f.n.1, z + f.n.2)
                if !faceVisible(t, nb) { continue }
                let tile = f.top ? inf.texTop : f.bot ? inf.texBot : inf.texSide
                if inf.liquid {
                    emitFace(x, y, z, fi, f, tile: tile, into: &wa, water: true,
                             lowerTop: block(x, y + 1, z) != WATER)
                } else {
                    emitFace(x, y, z, fi, f, tile: tile, into: &op, water: false, lowerTop: false)
                }
            }
        }}}
        return (op, wa)
    }

    private func faceVisible(_ t: UInt8, _ nb: UInt8) -> Bool {
        if isOpaqueCube(nb) { return false }
        if t == nb && (t == WATER || t == GLASS || t == LEAVES) { return false }
        return true
    }

    private func emitFace(_ x: Int, _ y: Int, _ z: Int, _ fi: Int, _ f: Face, tile: Int,
                          into data: inout [Float], water: Bool, lowerTop: Bool) {
        var px = [SIMD3<Float>](repeating: .zero, count: 4)
        var ao = [Int](repeating: 3, count: 4)
        var lightS = [Float](repeating: 0, count: 4)
        var lightB = [Float](repeating: 0, count: 4)
        var wave = [Float](repeating: 0, count: 4)

        for c in 0..<4 {
            let su = CORNERS[c].0, sv = CORNERS[c].1
            var pos = SIMD3<Float>(
                Float(x) + 0.5 + 0.5 * Float(f.n.0 + su * f.u.0 + sv * f.v.0),
                Float(y) + 0.5 + 0.5 * Float(f.n.1 + su * f.u.1 + sv * f.v.1),
                Float(z) + 0.5 + 0.5 * Float(f.n.2 + su * f.u.2 + sv * f.v.2))
            if water && lowerTop && pos.y == Float(y + 1) {
                pos.y = Float(y) + 0.88
                wave[c] = 1
            }
            px[c] = pos

            // sample the 4 cells on the face's outer plane touching this corner
            let baseX = x + f.n.0, baseY = y + f.n.1, baseZ = z + f.n.2
            let cells = [
                (baseX, baseY, baseZ),
                (baseX + su * f.u.0, baseY + su * f.u.1, baseZ + su * f.u.2),
                (baseX + sv * f.v.0, baseY + sv * f.v.1, baseZ + sv * f.v.2),
                (baseX + su * f.u.0 + sv * f.v.0, baseY + su * f.u.1 + sv * f.v.1, baseZ + su * f.u.2 + sv * f.v.2),
            ]
            var sSum = 0, bSum = 0, n = 0
            var s1 = false, s2 = false, corner = false
            for (ci, cell) in cells.enumerated() {
                let b = block(cell.0, cell.1, cell.2)
                let opaque = isOpaqueCube(b)
                if ci == 1 { s1 = opaque }
                if ci == 2 { s2 = opaque }
                if ci == 3 { corner = opaque }
                if !opaque {
                    sSum += skyAt(cell.0, cell.1, cell.2)
                    bSum += blkAt(cell.0, cell.1, cell.2)
                    n += 1
                }
            }
            ao[c] = (s1 && s2) ? 0 : 3 - (s1 ? 1 : 0) - (s2 ? 1 : 0) - (corner ? 1 : 0)
            let denom = Float(max(1, n))
            lightS[c] = Float(sSum) / denom / 15.0
            lightB[c] = Float(bSum) / denom / 15.0
        }

        let col = tile % 16, row = tile / 16
        func vert(_ c: Int) {
            let p = px[c]
            let fx = p.x - Float(x), fy = p.y - Float(y), fz = p.z - Float(z)
            var u: Float; var v: Float
            switch fi {
            case 0, 1: u = fz; v = 1 - min(1, fy)
            case 2, 3: u = fx; v = fz
            default: u = fx; v = 1 - min(1, fy)
            }
            let uu = (Float(col) + 0.03125 + u * 0.9375) / 16
            let vv = (Float(row) + 0.03125 + v * 0.9375) / 16
            let aoF = water ? 1.0 : AO_LEVEL[ao[c]]
            data.append(contentsOf: [p.x, p.y, p.z, uu, vv,
                                     lightS[c] * f.shade * aoF, lightB[c] * f.shade * aoF])
            if water { data.append(wave[c]) }
        }
        let order = (ao[0] + ao[2] > ao[1] + ao[3]) ? [0, 1, 2, 0, 2, 3] : [1, 2, 3, 1, 3, 0]
        for c in order { vert(c) }
    }

    private func emitCross(_ x: Int, _ y: Int, _ z: Int, tile: Int, into data: inout [Float]) {
        let s = Float(skyAt(x, y, z)) / 15.0
        let b = Float(blkAt(x, y, z)) / 15.0
        let col = tile % 16, row = tile / 16
        func vert(_ px: Float, _ py: Float, _ pz: Float, _ u: Float, _ v: Float) {
            let uu = (Float(col) + 0.03125 + u * 0.9375) / 16
            let vv = (Float(row) + 0.03125 + v * 0.9375) / 16
            data.append(contentsOf: [px, py, pz, uu, vv, s, b])
        }
        let x0 = Float(x), y0 = Float(y), z0 = Float(z)
        // quad A: z = 0.5 plane
        let qa: [(Float, Float, Float, Float, Float)] = [
            (x0, y0, z0 + 0.5, 0, 1), (x0 + 1, y0, z0 + 0.5, 1, 1), (x0 + 1, y0 + 1, z0 + 0.5, 1, 0),
            (x0, y0, z0 + 0.5, 0, 1), (x0 + 1, y0 + 1, z0 + 0.5, 1, 0), (x0, y0 + 1, z0 + 0.5, 0, 0),
        ]
        // quad B: x = 0.5 plane
        let qb: [(Float, Float, Float, Float, Float)] = [
            (x0 + 0.5, y0, z0, 0, 1), (x0 + 0.5, y0, z0 + 1, 1, 1), (x0 + 0.5, y0 + 1, z0 + 1, 1, 0),
            (x0 + 0.5, y0, z0, 0, 1), (x0 + 0.5, y0 + 1, z0 + 1, 1, 0), (x0 + 0.5, y0 + 1, z0, 0, 0),
        ]
        for q in qa { vert(q.0, q.1, q.2, q.3, q.4) }
        for q in qb { vert(q.0, q.1, q.2, q.3, q.4) }
    }

    // --------------------------------------------------------- raycast
    /// DDA voxel raycast. Water is transparent to the ray.
    func raycast(ox: Double, oy: Double, oz: Double,
                 dx: Double, dy: Double, dz: Double, reach: Double) -> RayHit? {
        var x = Int(ox.rounded(.down)), y = Int(oy.rounded(.down)), z = Int(oz.rounded(.down))
        let stepX = dx > 0 ? 1 : dx < 0 ? -1 : 0
        let stepY = dy > 0 ? 1 : dy < 0 ? -1 : 0
        let stepZ = dz > 0 ? 1 : dz < 0 ? -1 : 0
        let tDX = dx != 0 ? abs(1 / dx) : .infinity
        let tDY = dy != 0 ? abs(1 / dy) : .infinity
        let tDZ = dz != 0 ? abs(1 / dz) : .infinity
        var tMX = dx > 0 ? (Double(x + 1) - ox) / dx : dx < 0 ? (Double(x) - ox) / dx : .infinity
        var tMY = dy > 0 ? (Double(y + 1) - oy) / dy : dy < 0 ? (Double(y) - oy) / dy : .infinity
        var tMZ = dz > 0 ? (Double(z + 1) - oz) / dz : dz < 0 ? (Double(z) - oz) / dz : .infinity
        var lx = x, ly = y, lz = z
        var t = 0.0
        for _ in 0..<120 {
            if t > reach { break }
            if y >= 0 && y < WORLD_H {
                let id = block(x, y, z)
                if id != AIR && id != WATER {
                    return RayHit(bx: x, by: y, bz: z, px: lx, py: ly, pz: lz, id: id)
                }
            }
            lx = x; ly = y; lz = z
            if tMX < tMY {
                if tMX < tMZ { x += stepX; t = tMX; tMX += tDX } else { z += stepZ; t = tMZ; tMZ += tDZ }
            } else {
                if tMY < tMZ { y += stepY; t = tMY; tMY += tDY } else { z += stepZ; t = tMZ; tMZ += tDZ }
            }
        }
        return nil
    }
}
