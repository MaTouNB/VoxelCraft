import Foundation
import simd

// player dimensions (MC-aligned)
let P_H = 1.8, P_R = 0.3, EYE_H = 1.62
private let GRAV = -32.0
private let JUMP_V = 9.0
private let WALK_SPD = 4.32, SPRINT_SPD = 5.6, SNEAK_SPD = 1.31, FLY_SPD = 10.9, SWIM_SPD = 2.2

// macOS virtual keycodes
enum KC {
    static let w: UInt16 = 13, a: UInt16 = 0, s: UInt16 = 1, d: UInt16 = 2
    static let f: UInt16 = 3, e: UInt16 = 14, space: UInt16 = 49, esc: UInt16 = 53, f3: UInt16 = 99
    static let digits: [UInt16] = [18, 19, 20, 21, 23, 22, 26, 28, 25]   // 1...9
}

struct SavedEntity: Codable {
    var kind: Int          // 0 pig, 1 sheep, 2 zombie, 3 creeper, 4 item, 5 cow, 6 skeleton
    var x: Double, y: Double, z: Double
    var hp: Int
    var item: UInt8
}

struct FurnaceState: Codable {
    var inId: UInt8 = 0
    var inCount = 0
    var fuelId: UInt8 = 0
    var fuelCount = 0
    var outId: UInt8 = 0
    var outCount = 0
    var progress = 0.0
    var burnLeft = 0.0
}

struct SaveData: Codable {
    var seed: Double
    var dayTime: Double
    var creative: Bool
    var px: Double, py: Double, pz: Double, yaw: Double, pitch: Double
    var hp: Int
    var fly: Bool
    var hotbar: [UInt8]
    var selSlot: Int
    var inv: [UInt8: Int]
    var edits: [String: [String: UInt8]]
    // added later — optional so older saves still decode
    var entities: [SavedEntity]?
    var chests: [String: [UInt8: Int]]?
    var bedSpawn: [Double]?
    var toolWear: [UInt8: Int]?
    var furnaces: [String: FurnaceState]?
    var hunger: Double?
}

final class Game {
    let world: World
    let sounds = SoundEngine()
    let mobs = EntityManager()

    // player
    var px = 8.5, py = 40.0, pz = 8.5
    var vy = 0.0
    var yaw = 0.6, pitch = -0.12
    var onGround = false, fly = false, sprinting = false, sneaking = false
    var inWaterBody = false, inWaterEye = false
    private var wasInWater = false
    private var peakY = 0.0                 // fall-damage tracking
    var spawnX = 8.5, spawnZ = 8.5

    // survival state
    var creative = true
    var hp = 20
    var air = 15.0
    var hunger = 20.0                        // 0-20 food points
    private var exhaustion = 0.0             // 4 exhaustion = 1 hunger point
    private var starveAcc = 0.0
    private var drownAcc = 0.0
    private var lastDamage = -100.0
    private var regenAcc = 0.0
    var flash = 0.0                          // damage vignette 0..1
    var dead = false

    // inventory
    var hotbar: [UInt8] = DEFAULT_HOTBAR     // 9 slots, 0 = empty
    var selSlot = 0
    var inv: [UInt8: Int] = [:]
    var toolWear: [UInt8: Int] = [:]         // current wear of the "active" tool of each id
    var chests: [String: [UInt8: Int]] = [:] // "x,y,z" → contents
    var furnaces: [String: FurnaceState] = [:]
    var bowCharge = 0.0

    // UI requests raised by gameplay (handled by the controller)
    enum PendingUI { case chest(String), furnace(String), crafting }
    var pendingUI: PendingUI?
    var toastText = ""
    var toastUntil = 0.0
    func toast(_ s: String) { toastText = s; toastUntil = now + 2.5 }
    var toastVisible: Bool { now < toastUntil }

    // input
    var keys = Set<UInt16>()
    var shiftDown = false, ctrlDown = false
    var mouseL = false, mouseR = false
    var captured = false
    private var lastWTap = -10.0, lastSpaceTap = -10.0

    // mining
    var miningTarget: RayHit?
    var miningProgress = 0.0
    var miningHardness = 1.0
    private var breakCooldown = 0.0, placeCooldown = 0.0, hitSoundAcc = 0.0

    // world time
    var dayTime = 0.30                       // 0..1, 0.25 = sunrise, 0.75 = sunset
    let dayLength = 600.0
    var isNight: Bool { sin((dayTime - 0.25) * 2 * .pi) < -0.05 }

    // weather
    var rain = 0.0
    private var rainTarget = 0.0
    private var weatherTimer = Double.random(in: 90...240)

    // knockback impulse (decays)
    private var kvx = 0.0, kvz = 0.0
    private var attackCd = 0.0

    // presentation
    var swing = 0.0                          // 1 → 0 arm swing
    var bob = 0.0
    var fps = 0
    private var fpsT = 0.0, fpsN = 0
    private var now = 0.0
    private var autosaveAcc = 0.0
    var debugOpen = false

    var onFrame: (() -> Void)?

    static var savePathOverride: URL?
    static var saveURL: URL {
        if let o = savePathOverride { return o }
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("VoxelCraft", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("world.json")
    }

    // --------------------------------------------------------- init / persistence
    init(loadFromDisk: Bool = true, seed: Double? = nil) {
        var loaded: SaveData?
        if loadFromDisk, let data = try? Data(contentsOf: Game.saveURL) {
            loaded = try? JSONDecoder().decode(SaveData.self, from: data)
        }
        var edits: [ChunkPos: [Int: UInt8]] = [:]
        if let l = loaded {
            for (k, m) in l.edits {
                let parts = k.split(separator: ",")
                guard parts.count == 2, let cx = Int(parts[0]), let cz = Int(parts[1]) else { continue }
                var inner: [Int: UInt8] = [:]
                for (ik, iv) in m { if let i = Int(ik) { inner[i] = iv } }
                edits[ChunkPos(x: cx, z: cz)] = inner
            }
        }
        world = World(seed: loaded?.seed ?? seed ?? Double(Int.random(in: 1...999_999)), edits: edits)

        if let l = loaded {
            dayTime = l.dayTime; creative = l.creative
            px = l.px; py = l.py; pz = l.pz; yaw = l.yaw; pitch = l.pitch
            hp = l.hp; fly = l.fly && creative
            hotbar = l.hotbar.count == 9 ? l.hotbar : DEFAULT_HOTBAR
            selSlot = min(8, max(0, l.selSlot)); inv = l.inv
            chests = l.chests ?? [:]
            furnaces = l.furnaces ?? [:]
            toolWear = l.toolWear ?? [:]
            hunger = l.hunger ?? 20
            if hp <= 0 { dead = true }          // died before quitting → back to the death screen
        }

        // find a dry spawn column
        var sx = 0, sz = 0
        outer: for r in 0..<64 {
            for dz in -r...r { for dx in -r...r where max(abs(dx), abs(dz)) == r {
                if world.terrainHeight(dx * 4, dz * 4) > SEA_LEVEL + 1 { sx = dx * 4; sz = dz * 4; break outer }
            }}
        }
        spawnX = Double(sx) + 0.5; spawnZ = Double(sz) + 0.5
        if let bed = loaded?.bedSpawn, bed.count == 2 {
            spawnX = bed[0]; spawnZ = bed[1]
        }
        if loaded == nil {
            px = spawnX; pz = spawnZ
            py = Double(world.terrainHeight(sx, sz)) + 1.0
        }

        // synchronous initial area so the first frame shows a world
        let pc = world.chunkPos(Int(px.rounded(.down)), Int(pz.rounded(.down)))
        for dz in -7...7 { for dx in -7...7 {
            world.generateChunk(at: ChunkPos(x: pc.x + dx, z: pc.z + dz))
        }}
        world.lightAll()
        for p in world.chunks.keys where world.meshReady(p) { world.dirtyMesh.insert(p) }
        peakY = py

        // restore saved entities (constructed directly — no spawn caps or random velocities)
        if let saved = loaded?.entities {
            let kinds: [EntityKind] = [.pig, .sheep, .zombie, .creeper, .item, .cow, .skeleton]
            for s in saved where s.kind >= 0 && s.kind < kinds.count && mobs.entities.count < 250 {
                let e = Entity(kind: kinds[s.kind], x: s.x, y: s.y, z: s.z)
                e.itemId = s.item
                e.hp = s.hp
                e.wanderYaw = Double.random(in: 0...(2 * .pi))
                e.yaw = e.wanderYaw
                mobs.entities.append(e)
            }
        }
    }

    func save() {
        var editsOut: [String: [String: UInt8]] = [:]
        for (p, m) in world.edits {
            var inner: [String: UInt8] = [:]
            for (i, v) in m { inner[String(i)] = v }
            editsOut["\(p.x),\(p.z)"] = inner
        }
        var savedEntities: [SavedEntity] = []
        for e in mobs.entities where !e.dead {
            let kind: Int
            switch e.kind {
            case .pig: kind = 0
            case .sheep: kind = 1
            case .zombie: kind = 2
            case .creeper: kind = 3
            case .item: kind = 4
            case .cow: kind = 5
            case .skeleton: kind = 6
            case .tnt, .arrow: continue          // transient entities are not saved
            }
            savedEntities.append(SavedEntity(kind: kind, x: e.x, y: e.y, z: e.z, hp: e.hp, item: e.itemId))
        }
        let s = SaveData(seed: world.noise.seed, dayTime: dayTime, creative: creative,
                         px: px, py: py, pz: pz, yaw: yaw, pitch: pitch,
                         hp: hp, fly: fly, hotbar: hotbar, selSlot: selSlot, inv: inv, edits: editsOut,
                         entities: savedEntities, chests: chests,
                         bedSpawn: [spawnX, spawnZ], toolWear: toolWear, furnaces: furnaces,
                         hunger: hunger)
        if let data = try? JSONEncoder().encode(s) {
            try? data.write(to: Game.saveURL, options: .atomic)
        }
    }

    // --------------------------------------------------------- helpers
    var heldBlock: UInt8 { hotbar[selSlot] }
    var reach: Double { creative ? 5.5 : 4.5 }

    /// The held item, but a worn-out tool (count 0 in survival) no longer counts as one.
    var heldToolItem: ItemInfo? {
        guard let item = ITEMS[heldBlock] else { return nil }
        if !creative && item.durability > 0 && inv[heldBlock, default: 0] <= 0 { return nil }
        return item
    }
    /// Pickaxes speed up stone-family blocks: hand 1x, wood 2x, stone 3x, iron 5x, diamond 8x.
    func miningMultiplier(target: UInt8) -> Double {
        guard let item = heldToolItem, item.tier > 0, info(target).material == 0 else { return 1 }
        return [1.0, 2.0, 3.0, 5.0, 8.0][item.tier]
    }
    var attackDamage: Int {
        if let item = heldToolItem, item.damage > 0 { return item.damage }
        return 2
    }
    var nearCraftingTable: Bool {
        let bx = Int(px.rounded(.down)), by = Int(py.rounded(.down)), bz = Int(pz.rounded(.down))
        for dy in -1...2 { for dz in -3...3 { for dx in -3...3 {
            if world.block(bx + dx, by + dy, bz + dz) == CRAFTING_TABLE { return true }
        }}}
        return false
    }

    /// Accumulates exhaustion; every 4 points drains one hunger point (survival only).
    func exert(_ amount: Double) {
        guard !creative else { return }
        exhaustion += amount
        while exhaustion >= 4 {
            exhaustion -= 4
            hunger = max(0, hunger - 1)
        }
    }

    /// Consumes durability on the held tool; returns after breaking it when worn out.
    func wearHeldTool() {
        guard !creative, let item = heldToolItem, item.durability > 0 else { return }
        toolWear[heldBlock, default: 0] += 1
        if toolWear[heldBlock]! >= item.durability {
            toolWear[heldBlock] = 0
            inv[heldBlock] = max(0, inv[heldBlock, default: 1] - 1)
            sounds.dig(.glass, volume: 0.9)
            toast("\(item.name) broke!")
        }
    }

    // --------------------------------------------------------- containers
    /// Spills and clears any chest/furnace storage at the position (break or explosion).
    func spillStorage(_ bx: Int, _ by: Int, _ bz: Int) {
        let key = "\(bx),\(by),\(bz)"
        var toSpill: [(UInt8, Int)] = []
        if let contents = chests[key] {
            for (id, c) in contents { toSpill.append((id, c)) }
            chests.removeValue(forKey: key)
        }
        if let f = furnaces[key] {
            for (id, c) in [(f.inId, f.inCount), (f.fuelId, f.fuelCount), (f.outId, f.outCount)]
                where id != 0 && c > 0 { toSpill.append((id, c)) }
            furnaces.removeValue(forKey: key)
        }
        var spilled = 0
        outer: for (id, c) in toSpill {
            for _ in 0..<min(c, 20) {
                mobs.spawnItem(id, x: Double(bx) + 0.5, y: Double(by) + 0.6, z: Double(bz) + 0.5)
                spilled += 1
                if spilled >= 40 { break outer }
            }
        }
    }

    func chestTake(_ key: String, _ id: UInt8, all: Bool) {
        guard var contents = chests[key], let have = contents[id], have > 0 else { return }
        let n = all ? have : 1
        contents[id] = have - n
        if contents[id] == 0 { contents.removeValue(forKey: id) }
        chests[key] = contents
        inv[id, default: 0] += n
        if !hotbar.contains(id), let empty = hotbar.firstIndex(of: 0) { hotbar[empty] = id }
        sounds.pop()
    }
    func chestPut(_ key: String, _ id: UInt8, all: Bool) {
        let have = inv[id, default: 0]
        guard have > 0 else { return }
        let n = all ? have : 1
        inv[id] = have - n
        chests[key, default: [:]][id, default: 0] += n
        sounds.pop()
    }

    // --------------------------------------------------------- furnace
    func furnacePut(_ key: String, _ id: UInt8, all: Bool) {
        var f = furnaces[key] ?? FurnaceState()
        let have = inv[id, default: 0]
        guard have > 0 else { return }
        let n = all ? have : 1
        if SMELTS[id] != nil && (f.inCount == 0 || f.inId == id) {
            f.inId = id; f.inCount += n
        } else if fuelSeconds(id) > 0 && (f.fuelCount == 0 || f.fuelId == id) {
            f.fuelId = id; f.fuelCount += n
        } else { return }
        inv[id] = have - n
        furnaces[key] = f
        sounds.pop()
    }

    /// slot: 0 = input, 1 = fuel, 2 = output
    func furnaceTake(_ key: String, slot: Int, all: Bool) {
        guard var f = furnaces[key] else { return }
        func take(_ id: inout UInt8, _ count: inout Int) {
            guard id != 0, count > 0 else { return }
            let n = all ? count : 1
            inv[id, default: 0] += n
            if !hotbar.contains(id), let empty = hotbar.firstIndex(of: 0) { hotbar[empty] = id }
            count -= n
            if count == 0 { id = 0 }
            sounds.pop()
        }
        switch slot {
        case 0: take(&f.inId, &f.inCount); f.progress = 0
        case 1: take(&f.fuelId, &f.fuelCount)
        default: take(&f.outId, &f.outCount)
        }
        furnaces[key] = f
    }

    private func tickFurnaces(_ dt: Double) {
        for (key, state) in furnaces {
            var f = state
            let out = f.inCount > 0 ? SMELTS[f.inId] : nil
            let canSmelt = out != nil && (f.outCount == 0 || f.outId == out!) && f.outCount < 64
            if f.burnLeft <= 0 && canSmelt && f.fuelCount > 0 {
                let fs = fuelSeconds(f.fuelId)
                if fs > 0 {
                    f.fuelCount -= 1
                    if f.fuelCount == 0 { f.fuelId = 0 }
                    f.burnLeft += fs
                }
            }
            if f.burnLeft > 0 {
                f.burnLeft = max(0, f.burnLeft - dt)
                if canSmelt {
                    f.progress += dt
                    if f.progress >= SMELT_TIME {
                        f.progress = 0
                        f.outId = out!
                        f.outCount += 1
                        f.inCount -= 1
                        if f.inCount == 0 { f.inId = 0 }
                    }
                } else {
                    f.progress = 0
                }
            } else {
                f.progress = 0
            }
            furnaces[key] = f

            // lit/unlit block sync (relights automatically)
            let parts = key.split(separator: ",").compactMap { Int($0) }
            if parts.count == 3 {
                let cur = world.block(parts[0], parts[1], parts[2])
                let wantLit = f.burnLeft > 0
                if cur == FURNACE && wantLit {
                    world.editBlock(parts[0], parts[1], parts[2], FURNACE_LIT)
                } else if cur == FURNACE_LIT && !wantLit {
                    world.editBlock(parts[0], parts[1], parts[2], FURNACE)
                }
            }
        }
    }

    // --------------------------------------------------------- crafting
    func canCraft(_ r: Recipe) -> Bool {
        guard !creative else { return false }
        if r.needsTable && !nearCraftingTable { return false }
        return r.inputs.allSatisfy { inv[$0.0, default: 0] >= $0.1 }
    }
    func craft(_ r: Recipe) {
        guard canCraft(r) else { return }
        for (id, n) in r.inputs { inv[id]! -= n }
        inv[r.output, default: 0] += r.count
        if !hotbar.contains(r.output), let empty = hotbar.firstIndex(of: 0) { hotbar[empty] = r.output }
        sounds.pop()
        toast("Crafted \(displayName(r.output))\(r.count > 1 ? " ×\(r.count)" : "")")
    }

    func eyeRay() -> (Double, Double, Double) {
        let cp = cos(pitch)
        return (-sin(yaw) * cp, sin(pitch), -cos(yaw) * cp)
    }
    func targetHit() -> RayHit? {
        let (dx, dy, dz) = eyeRay()
        return world.raycast(ox: px, oy: py + eyeHeight, oz: pz, dx: dx, dy: dy, dz: dz, reach: reach)
    }
    var eyeHeight: Double { sneaking ? EYE_H - 0.1 : EYE_H }

    private func blockAtBody(_ yOff: Double) -> UInt8 {
        world.block(Int(px.rounded(.down)), Int((py + yOff).rounded(.down)), Int(pz.rounded(.down)))
    }

    func look(_ dx: Double, _ dy: Double) {
        yaw += dx * 0.0022
        pitch -= dy * 0.0022
        let lim = Double.pi / 2 - 0.02
        pitch = max(-lim, min(lim, pitch))
    }

    // --------------------------------------------------------- key handling
    func keyDown(_ code: UInt16) {
        if code == KC.f { if creative { fly.toggle(); vy = 0 } ; return }
        if let slot = KC.digits.firstIndex(of: code) { selSlot = slot; return }
        if code == KC.f3 { debugOpen.toggle(); return }
        if code == KC.w {
            if now - lastWTap < 0.28 && !keys.contains(KC.w) { sprinting = true }
            lastWTap = now
        }
        if code == KC.space {
            if creative && now - lastSpaceTap < 0.28 && !keys.contains(KC.space) { fly.toggle(); vy = 0 }
            lastSpaceTap = now
        }
        keys.insert(code)
    }
    func keyUp(_ code: UInt16) {
        keys.remove(code)
        if code == KC.w { sprinting = false }
    }
    func scrollSlot(_ dir: Int) {
        selSlot = ((selSlot + dir) % 9 + 9) % 9
    }

    // --------------------------------------------------------- damage / survival
    func damage(_ n: Int, knockX: Double = 0, knockZ: Double = 0) {
        guard !creative, n > 0, !dead else { return }
        hp = max(0, hp - n)
        flash = 0.65
        lastDamage = now
        kvx += knockX; kvz += knockZ
        if knockX != 0 || knockZ != 0 { vy = max(vy, 5) }
        sounds.hurt()
        if hp <= 0 { dead = true }
    }

    func respawn() {
        dead = false
        hp = 20; air = 15; vy = 0
        hunger = 20; exhaustion = 0; starveAcc = 0
        bowCharge = 0
        px = spawnX; pz = spawnZ
        let sx = Int(spawnX.rounded(.down)), sz = Int(spawnZ.rounded(.down))
        world.generateChunk(at: world.chunkPos(sx, sz))
        var y = WORLD_H - 2
        while y > 1 && world.block(sx, y, sz) == AIR { y -= 1 }
        py = Double(y + 1)
        peakY = py
        flash = 0
    }

    func toggleMode() {
        creative.toggle()
        if !creative { fly = false }
        hp = 20; air = 15; hunger = 20; exhaustion = 0
    }

    // --------------------------------------------------------- collision
    private func collide(_ axis: Int, _ d: Double) {
        let bx0 = Int((px - P_R).rounded(.down)), bx1 = Int((px + P_R).rounded(.down))
        let by0 = Int(py.rounded(.down)), by1 = Int((py + P_H).rounded(.down))
        let bz0 = Int((pz - P_R).rounded(.down)), bz1 = Int((pz + P_R).rounded(.down))
        var hit = false
        var val = d > 0 ? Double.infinity : -Double.infinity
        let eps = 1e-3
        for x in bx0...bx1 { for y in by0...by1 { for z in bz0...bz1 {
            if !isSolid(world.block(x, y, z)) { continue }
            hit = true
            switch axis {
            case 0: val = d > 0 ? min(val, Double(x) - P_R - eps) : max(val, Double(x) + 1 + P_R + eps)
            case 1: val = d > 0 ? min(val, Double(y) - P_H - eps) : max(val, Double(y) + 1 + eps)
            default: val = d > 0 ? min(val, Double(z) - P_R - eps) : max(val, Double(z) + 1 + P_R + eps)
            }
        }}}
        guard hit else { return }
        switch axis {
        case 0: px = val
        case 1:
            py = val
            if d < 0 { landed() }
            vy = 0
        default: pz = val
        }
    }

    private func hasSupport() -> Bool {
        let y = Int((py - 0.05).rounded(.down))
        for cx in [px - P_R, px + P_R] { for cz in [pz - P_R, pz + P_R] {
            if isSolid(world.block(Int(cx.rounded(.down)), y, Int(cz.rounded(.down)))) { return true }
        }}
        return false
    }

    private func move(_ dx: Double, _ dy: Double, _ dz: Double) {
        let guardEdge = sneaking && onGround && !fly && !inWaterBody
        let ox = px, oz = pz
        px += dx; collide(0, dx)
        if guardEdge && !hasSupport() { px = ox }
        onGround = false
        py += dy; collide(1, dy)
        pz += dz; collide(2, dz)
        if guardEdge && !hasSupport() { pz = oz }
    }

    private func landed() {
        onGround = true
        if !fly && !inWaterBody && !creative {
            let fall = peakY - py
            let dmg = Int(fall - 3.2)
            if dmg > 0 { damage(dmg) }
        }
        peakY = py
    }

    // --------------------------------------------------------- tick
    func tick(_ dt: Double) {
        now += dt
        fpsT += dt; fpsN += 1
        if fpsT >= 0.5 { fps = Int((Double(fpsN) / fpsT).rounded()); fpsT = 0; fpsN = 0 }
        flash = max(0, flash - dt * 1.6)
        swing = max(0, swing - dt / 0.28)

        // chunk streaming
        let pc = world.chunkPos(Int(px.rounded(.down)), Int(pz.rounded(.down)))
        world.streamStep(center: pc, genRadius: 7, budget: 1)
        autosaveAcc += dt
        if autosaveAcc > 90 { autosaveAcc = 0; save() }
        if Int(now * 60) % 300 == 0 { world.unloadFar(center: pc, keepRadius: 10) }

        onFrame?()
        // pause = the whole simulation pauses (mobs must not attack through menus)
        guard captured, dt > 0, !dead else {
            sounds.setRain(0)
            return
        }

        dayTime = (dayTime + dt / dayLength).truncatingRemainder(dividingBy: 1.0)

        // weather
        weatherTimer -= dt
        if weatherTimer <= 0 {
            if rainTarget > 0 {
                rainTarget = 0
                weatherTimer = Double.random(in: 180...420)
            } else {
                rainTarget = Double.random(in: 0.6...1.0)
                weatherTimer = Double.random(in: 60...140)
            }
        }
        rain += (rainTarget - rain) * min(1, dt * 0.15)
        let biome = world.biomeName(Int(px.rounded(.down)), Int(pz.rounded(.down)))
        let dryHere = biome == "Desert"
        let snowyHere = biome == "Snowy Peaks" || biome == "Snowy Plains"
        sounds.setRain(Float(dryHere || snowyHere ? 0 : rain))
        if rain > 0.1 && !dryHere {
            mobs.rainStep(dt, game: self, snow: snowyHere)
        }

        mobs.tick(dt: dt, game: self)
        tickFurnaces(dt)

        physics(dt)
        interact(dt)
        survivalTick(dt)
    }

    private func physics(_ dt: Double) {
        inWaterBody = info(blockAtBody(0.4)).liquid
        inWaterEye = info(blockAtBody(eyeHeight)).liquid
        if inWaterBody && !wasInWater && vy < -3 { sounds.splash() }
        wasInWater = inWaterBody
        sneaking = shiftDown && !fly

        let fx = -sin(yaw), fz = -cos(yaw)
        let rx = cos(yaw), rz = -sin(yaw)
        var wx = 0.0, wz = 0.0
        if keys.contains(KC.w) { wx += fx; wz += fz }
        if keys.contains(KC.s) { wx -= fx; wz -= fz }
        if keys.contains(KC.d) { wx += rx; wz += rz }
        if keys.contains(KC.a) { wx -= rx; wz -= rz }
        let wl = (wx * wx + wz * wz).squareRoot()
        if wl > 0 { wx /= wl; wz /= wl }

        if ctrlDown && keys.contains(KC.w) { sprinting = true }
        if !keys.contains(KC.w) { sprinting = false }
        if !creative && hunger <= 6 { sprinting = false }        // too hungry to sprint

        var spd: Double
        if fly { spd = FLY_SPD * (sprinting ? 1.8 : 1.0) }
        else if inWaterBody { spd = SWIM_SPD }
        else if sneaking { spd = SNEAK_SPD }
        else if sprinting { spd = SPRINT_SPD }
        else { spd = WALK_SPD }

        let onLadder = !fly && !inWaterBody
            && (blockAtBody(0.2) == LADDER || blockAtBody(1.0) == LADDER)

        if fly {
            var uy = 0.0
            if keys.contains(KC.space) { uy += 1 }
            if shiftDown { uy -= 1 }
            vy = uy * FLY_SPD
            peakY = py
        } else if inWaterBody {
            let target = keys.contains(KC.space) ? 3.2 : (shiftDown ? -3.2 : -1.4)
            vy += (target - vy) * min(1, dt * 6)
            peakY = py
        } else if onLadder {
            // climb: space = up, sneak = hold, otherwise slow slide
            let target = keys.contains(KC.space) ? 3.6 : (shiftDown ? 0.0 : -2.2)
            vy += (target - vy) * min(1, dt * 12)
            peakY = py
        } else {
            vy += GRAV * dt
            vy = max(vy, -60)
            if keys.contains(KC.space) && onGround {
                vy = JUMP_V
                exert(0.2)
                sounds.step(SoundMaterial(rawValue: groundMaterial()) ?? .stone)
            }
        }

        let wasGround = onGround
        move((wx * spd + kvx) * dt, vy * dt, (wz * spd + kvz) * dt)
        kvx *= exp(-6 * dt); kvz *= exp(-6 * dt)
        if !onGround && !fly && !inWaterBody { peakY = max(peakY, py) } else if onGround { peakY = py }

        // footsteps + view bob
        let moving = wl > 0 && (onGround || inWaterBody)
        if moving && onGround {
            bob += spd * dt
            stepAcc += spd * dt
            exert(dt * (sprinting ? 0.6 : 0.08))
            if stepAcc > 2.3 {
                stepAcc = 0
                sounds.step(SoundMaterial(rawValue: groundMaterial()) ?? .stone)
            }
        }
        _ = wasGround
        if py < -20 { damage(20); if creative { respawn() } }
    }
    private var stepAcc = 0.0

    private func groundMaterial() -> Int {
        let b = world.block(Int(px.rounded(.down)), Int((py - 0.5).rounded(.down)), Int(pz.rounded(.down)))
        return info(b).material
    }

    private func intersectsPlayer(_ bx: Int, _ by: Int, _ bz: Int) -> Bool {
        Double(bx + 1) > px - P_R && Double(bx) < px + P_R &&
        Double(bz + 1) > pz - P_R && Double(bz) < pz + P_R &&
        Double(by + 1) > py && Double(by) < py + P_H
    }

    // --------------------------------------------------------- mining / placing
    private func interact(_ dt: Double) {
        breakCooldown = max(0, breakCooldown - dt)
        placeCooldown = max(0, placeCooldown - dt)
        attackCd = max(0, attackCd - dt)

        let hit = targetHit()

        // bow: hold right mouse to charge, release to fire (a worn-out bow is unusable)
        if heldBlock != BOW || heldToolItem == nil {
            bowCharge = 0
        } else {
            if mouseR {
                bowCharge = min(1, bowCharge + dt * 1.4)
            } else if bowCharge > 0 {
                if bowCharge > 0.18, creative || inv[ARROW, default: 0] > 0 {
                    if !creative { inv[ARROW]! -= 1 }
                    let (dx, dy, dz) = eyeRay()
                    let speed = 8 + 18 * bowCharge
                    mobs.spawnArrow(x: px + dx * 0.7, y: py + eyeHeight + dy * 0.7 - 0.1, z: pz + dz * 0.7,
                                    vx: dx * speed, vy: dy * speed + 0.4, vz: dz * speed,
                                    damage: 2 + Int(bowCharge * 5), fromPlayer: true)
                    sounds.twang()
                    wearHeldTool()
                    swing = 1
                }
                bowCharge = 0
            }
        }

        // attacking mobs takes priority over mining
        if mouseL, let (target, _) = mobs.entityOnRay(game: self, maxT: reach) {
            if attackCd <= 0 {
                attackCd = 0.3
                swing = 1
                let (dx, _, dz) = eyeRay()
                mobs.hurt(target, attackDamage, knockX: dx * 7, knockZ: dz * 7, game: self)
                exert(0.3)
                if let item = heldToolItem, item.damage > 0 { wearHeldTool() }
            }
            miningTarget = nil
            miningProgress = 0
            return interactPlace(hit)
        }

        // mining
        if mouseL, let h = hit {
            let inf = info(h.id)
            if creative {
                miningTarget = nil
                if breakCooldown <= 0 && inf.hardness >= 0 || breakCooldown <= 0 && creative {
                    if h.by > 0 { performBreak(h, drops: false) }
                    breakCooldown = 0.22
                }
            } else if inf.hardness >= 0 {
                if let t = miningTarget, t.bx == h.bx, t.by == h.by, t.bz == h.bz {
                    miningProgress += dt * miningMultiplier(target: h.id)
                    hitSoundAcc += dt
                    if hitSoundAcc > 0.25 {
                        hitSoundAcc = 0
                        sounds.dig(SoundMaterial(rawValue: inf.material) ?? .stone, volume: 0.4)
                        swing = 1
                    }
                    if miningProgress >= inf.hardness {
                        performBreak(h, drops: true)
                        miningTarget = nil
                        miningProgress = 0
                    }
                } else {
                    miningTarget = h
                    miningProgress = 0
                    miningHardness = inf.hardness
                    swing = 1
                }
            } else {
                miningTarget = nil; miningProgress = 0
            }
        } else {
            miningTarget = nil
            miningProgress = 0
        }

        interactPlace(hit)
    }

    private func interactPlace(_ hit: RayHit?) {
        guard heldBlock != BOW else { return }
        guard mouseR, placeCooldown <= 0 else { return }
        placeCooldown = 0.24
        // food in hand: eat
        if let item = ITEMS[heldBlock], item.food > 0 {
            eatHeld(item)
            return
        }
        guard let h = hit else { return }
        // block interactions come first, unless sneaking (MC behavior)
        if !sneaking {
            switch h.id {
            case TNT_B:
                world.editBlock(h.bx, h.by, h.bz, AIR)
                mobs.primeTNT(x: Double(h.bx) + 0.5, y: Double(h.by), z: Double(h.bz) + 0.5, fuse: 4.0)
                sounds.creeperHiss()
                swing = 1
                return
            case CHEST:
                pendingUI = .chest("\(h.bx),\(h.by),\(h.bz)")
                return
            case FURNACE, FURNACE_LIT:
                pendingUI = .furnace("\(h.bx),\(h.by),\(h.bz)")
                return
            case CRAFTING_TABLE:
                pendingUI = .crafting
                return
            case BED:
                spawnX = Double(h.bx) + 0.5
                spawnZ = Double(h.bz) + 0.5
                if isNight {
                    dayTime = 0.30
                    rain = 0
                    toast("You slept until morning · spawn point set")
                } else {
                    toast("Spawn point set · you can only sleep at night")
                }
                swing = 1
                return
            default:
                break
            }
        }
        tryPlace(at: h)
    }

    func eatHeld(_ item: ItemInfo) {
        if creative {
            guard hp < 20 else { return }
            hp = min(20, hp + item.food)
        } else {
            // survival: food fills the hunger bar; hp regenerates from a full bar
            guard hunger < 20, inv[heldBlock, default: 0] > 0 else { return }
            inv[heldBlock]! -= 1
            hunger = min(20, hunger + Double(item.food))
        }
        sounds.eat()
        swing = 1
    }

    func testBreak(_ h: RayHit) { performBreak(h, drops: true) }   // selftest hook

    private func performBreak(_ h: RayHit, drops: Bool) {
        let inf = info(h.id)
        guard h.by > 0, inf.hardness >= 0 || creative else { return }
        world.editBlock(h.bx, h.by, h.bz, AIR)
        sounds.dig(SoundMaterial(rawValue: inf.material) ?? .stone, volume: 1.0)
        mobs.breakParticles(h.id, h.bx, h.by, h.bz)
        swing = 1
        // a torch sitting on top pops off with its support
        if world.block(h.bx, h.by + 1, h.bz) == TORCH {
            world.editBlock(h.bx, h.by + 1, h.bz, AIR)
            mobs.breakParticles(TORCH, h.bx, h.by + 1, h.bz)
            if drops {
                mobs.spawnItem(TORCH, x: Double(h.bx) + 0.5, y: Double(h.by) + 1.3, z: Double(h.bz) + 0.5)
            }
        }
        // container contents spill out
        if h.id == CHEST || h.id == FURNACE || h.id == FURNACE_LIT {
            spillStorage(h.bx, h.by, h.bz)
        }
        if drops {
            exert(0.05)
            // leaves occasionally hide an apple
            if h.id == LEAVES, Double.random(in: 0...1) < 0.12 {
                mobs.spawnItem(APPLE, x: Double(h.bx) + 0.5, y: Double(h.by) + 0.4, z: Double(h.bz) + 0.5)
            }
            // stone-family blocks need a good-enough pickaxe to drop anything
            let req = pickRequirement(h.id)
            let tier = heldToolItem?.tier ?? 0
            if req == 0 || tier >= req {
                let d = inf.drops
                let dropId = d == 255 ? h.id : d
                if dropId != 0 {
                    mobs.spawnItem(dropId, x: Double(h.bx) + 0.5, y: Double(h.by) + 0.4, z: Double(h.bz) + 0.5)
                }
            }
            wearHeldTool()
        }
    }

    func pickUp(_ id: UInt8) {
        inv[id, default: 0] += 1
        sounds.pop()
        if !hotbar.contains(id), let empty = hotbar.firstIndex(of: 0) { hotbar[empty] = id }
    }

    private func tryPlace(at h: RayHit) {
        let t = heldBlock
        guard isPlaceableBlock(t) else { return }
        let (x, y, z) = (h.px, h.py, h.pz)
        guard y >= 1, y < WORLD_H, world.block(x, y, z) == AIR else { return }
        if isSolid(t) && intersectsPlayer(x, y, z) { return }
        if t == TORCH && !isSolid(world.block(x, y - 1, z)) { return }
        if t == LADDER && !hasSideSupport(x, y, z) { return }
        if !creative {
            guard inv[t, default: 0] > 0 else { return }
            inv[t]! -= 1
        }
        world.editBlock(x, y, z, t)
        sounds.place(SoundMaterial(rawValue: info(t).material) ?? .stone)
        swing = 1
    }

    /// Ladders need at least one solid horizontal neighbor to hang on.
    private func hasSideSupport(_ x: Int, _ y: Int, _ z: Int) -> Bool {
        isSolid(world.block(x + 1, y, z)) || isSolid(world.block(x - 1, y, z))
            || isSolid(world.block(x, y, z + 1)) || isSolid(world.block(x, y, z - 1))
    }

    func pickBlock() {
        guard let h = targetHit() else { return }
        guard PALETTE.contains(h.id) else { return }
        if creative {
            if let existing = hotbar.firstIndex(of: h.id) { selSlot = existing }
            else { hotbar[selSlot] = h.id }
        } else if inv[h.id, default: 0] > 0 {
            if let existing = hotbar.firstIndex(of: h.id) { selSlot = existing }
        }
    }

    // --------------------------------------------------------- survival systems
    private func survivalTick(_ dt: Double) {
        guard !creative else { air = 15; return }
        if inWaterEye {
            air -= dt
            if air <= 0 {
                air = 0
                drownAcc += dt
                if drownAcc >= 1 { drownAcc = 0; damage(2) }
            }
        } else {
            air = min(15, air + dt * 6)
            drownAcc = 0
        }
        // starvation: 1 damage every 4 s, never below 1 hp
        if hunger <= 0 {
            starveAcc += dt
            if starveAcc >= 4 { starveAcc = 0; if hp > 1 { damage(1) } }
        } else {
            starveAcc = 0
        }
        // regeneration needs a nearly full hunger bar and costs hunger
        if hp < 20 && hunger >= 18 && now - lastDamage > 5 {
            regenAcc += dt
            if regenAcc >= 2 { regenAcc = 0; hp = min(20, hp + 1); exert(1.5) }
        }
    }

    // --------------------------------------------------------- debug
    func debugText() -> String {
        let bx = Int(px.rounded(.down)), bz = Int(pz.rounded(.down))
        let feetY = Int((py - 0.1).rounded(.down)) + 1
        let sky = world.skyAt(bx, feetY, bz), blk = world.blkAt(bx, feetY, bz)
        let hours = Int(dayTime * 24)
        let mins = Int(dayTime * 24 * 60) % 60
        return String(format: """
        VoxelCraft (native Metal) — %d fps
        XYZ: %.2f / %.2f / %.2f
        Chunk: %d %d   Loaded: %d
        Biome: %@   Weather: %@
        Light: sky %d, block %d   Food: %.0f/20
        Entities: %d mobs, %d total, %d particles
        Time: %02d:%02d   Mode: %@%@
        """, fps, px, py, pz, bx >> 4, bz >> 4, world.chunks.count,
        world.biomeName(bx, bz), rain > 0.1 ? String(format: "rain %.0f%%", rain * 100) : "clear",
        sky, blk, hunger, mobs.mobCount, mobs.entities.count, mobs.particles.count, hours, mins,
        creative ? "Creative" : "Survival", fly ? " [FLY]" : "")
    }
}
