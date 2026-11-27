import Foundation

/// Headless sanity checks: `VoxelCraft --selftest`
func runSelfTests() -> Bool {
    var pass = 0, fail = 0
    func check(_ name: String, _ ok: Bool) {
        if ok { pass += 1; print("PASS  \(name)") }
        else { fail += 1; print("FAIL  \(name)") }
    }

    // determinism
    let w1 = World(seed: 42), w2 = World(seed: 42)
    w1.generateChunk(at: ChunkPos(x: 0, z: 0))
    w2.generateChunk(at: ChunkPos(x: 0, z: 0))
    check("terrain generation is deterministic",
          w1.chunks[ChunkPos(x: 0, z: 0)]!.blocks == w2.chunks[ChunkPos(x: 0, z: 0)]!.blocks)

    // build a small lit world
    let w = World(seed: 7)
    for dz in -1...1 { for dx in -1...1 { w.generateChunk(at: ChunkPos(x: dx, z: dz)) } }
    w.lightAll()

    let h = w.terrainHeight(4, 4)
    check("surface block is not air", w.block(4, h, 4) != AIR)
    check("above surface is air or water", w.block(4, min(WORLD_H - 1, h + 1), 4) == AIR || w.block(4, h + 1, 4) == WATER)
    check("bedrock at y=0", w.block(4, 0, 4) == BEDROCK)
    check("open sky has full skylight", h < WORLD_H - 1 ? w.skyAt(4, h + 1, 4) == 15 : true)

    // torch light propagation + removal
    let ty = min(WORLD_H - 2, h + 1)
    w.editBlock(4, ty, 4, TORCH)
    check("torch cell emits light 14", w.blkAt(4, ty, 4) == 14)
    check("torch light propagates", w.blkAt(6, ty, 4) >= 11 && w.blkAt(4, ty + 2, 4) >= 11)
    w.editBlock(4, ty, 4, AIR)
    check("torch light removed on break", w.blkAt(6, ty, 4) == 0)

    // skylight blocked by placed stone
    w.editBlock(4, ty + 3, 4, STONE)
    check("stone blocks skylight below", w.skyAt(4, ty, 4) < 15)
    w.editBlock(4, ty + 3, 4, AIR)
    check("skylight restored after break", w.skyAt(4, ty, 4) == 15)

    // meshing
    let mesh = w.buildMesh(ChunkPos(x: 0, z: 0))
    check("chunk mesh is built and non-empty", mesh != nil && !(mesh!.opaque.isEmpty))
    check("opaque mesh stride is 7 floats", (mesh?.opaque.count ?? 1) % 7 == 0)
    check("water mesh stride is 8 floats", (mesh?.water.count ?? 0) % 8 == 0)

    // raycast straight down hits the surface
    let hit = w.raycast(ox: 4.5, oy: Double(ty) + 2, oz: 4.5, dx: 0, dy: -1, dz: 0, reach: 10)
    check("raycast down hits terrain", hit != nil && hit!.by <= ty + 1)

    // torch light propagates in far chunks (BFS node packing beyond ±4096 blocks)
    let farX = 5000, farCx = farX >> 4
    for dz in -1...1 { for dx in -1...1 { w.generateChunk(at: ChunkPos(x: farCx + dx, z: dz)) } }
    _ = w.relight(center: ChunkPos(x: farCx, z: 0), radius: 1)
    let fh = w.terrainHeight(farX, 4)
    let fy = min(WORLD_H - 2, fh + 1)
    w.editBlock(farX, fy, 4, TORCH)
    check("torch light propagates at x=5000", w.blkAt(farX + 2, fy, 4) >= 11)
    check("skylight intact at x=5000", w.skyAt(farX, WORLD_H - 2, 4) == 15)

    // edits survive regeneration (persistence path)
    let key = ChunkPos(x: 0, z: 0)
    w.editBlock(2, h, 2, BRICK)
    w.chunks.removeValue(forKey: key)
    w.generateChunk(at: key)
    check("edits reapplied after chunk reload", w.block(2, h, 2) == BRICK)

    // save / load round trip
    let tmp = FileManager.default.temporaryDirectory
        .appendingPathComponent("voxelcraft-selftest-\(ProcessInfo.processInfo.processIdentifier).json")
    Game.savePathOverride = tmp
    defer { try? FileManager.default.removeItem(at: tmp) }
    let g1 = Game(loadFromDisk: false, seed: 99)
    let bx = Int(g1.px.rounded(.down)) + 2, bz = Int(g1.pz.rounded(.down))
    let by = w.terrainHeight(bx, bz)
    g1.world.editBlock(bx, min(by + 1, WORLD_H - 1), bz, GLOWSTONE)
    g1.hp = 13
    g1.hunger = 7
    g1.save()
    let g2 = Game(loadFromDisk: true)
    check("save/load preserves seed", g2.world.noise.seed == 99)
    check("save/load preserves hp", g2.hp == 13)
    check("save/load preserves hunger", g2.hunger == 7)
    check("save/load preserves block edits", g2.world.block(bx, min(by + 1, WORLD_H - 1), bz) == GLOWSTONE)

    // physics: player settles on the ground, then falls after the floor is mined
    let g = Game(loadFromDisk: false, seed: 5)
    g.captured = true
    g.creative = false
    let gh = g.world.terrainHeight(Int(g.px.rounded(.down)), Int(g.pz.rounded(.down)))
    g.py = Double(gh) + 4
    for _ in 0..<240 { g.tick(1.0 / 60.0) }
    let rested = abs(g.py - Double(gh) + 0) <= Double(gh) + 5   // sanity: not NaN, not falling forever
    check("player lands and rests on terrain", g.py > 0 && g.py <= Double(gh) + 4 && rested && g.vy == 0)

    // ---- entities
    let ge = Game(loadFromDisk: false, seed: 11)
    ge.captured = true
    ge.creative = false
    let ex = Int(ge.px.rounded(.down)), ez = Int(ge.pz.rounded(.down))
    let eh = ge.world.terrainHeight(ex, ez)

    // pig settles on terrain
    ge.mobs.spawnMob(.pig, x: ge.px + 3, y: Double(eh) + 5, z: ge.pz)
    for _ in 0..<240 { ge.mobs.tick(dt: 1.0 / 60.0, game: ge) }
    let pig = ge.mobs.entities.first { $0.kind == .pig }
    check("pig exists and lands on terrain", pig != nil && pig!.y > 0 && pig!.y < Double(eh) + 6 && pig!.vy == 0)

    // item drop magnetizes to the player and is picked up
    ge.mobs.spawnItem(BRICK, x: ge.px + 0.6, y: ge.py + 1, z: ge.pz)
    for _ in 0..<120 { ge.mobs.tick(dt: 1.0 / 60.0, game: ge) }
    check("dropped item picked up into inventory", ge.inv[BRICK, default: 0] >= 1)

    // TNT explosion destroys terrain and can drop items
    let ty2 = eh
    let before = ge.world.block(ex, ty2, ez)
    check("explosion target exists", before != AIR)
    ge.mobs.primeTNT(x: Double(ex) + 0.5, y: Double(ty2) + 1, z: Double(ez) + 0.5, fuse: 0.05)
    for _ in 0..<30 { ge.mobs.tick(dt: 1.0 / 30.0, game: ge) }
    check("explosion destroys blocks", ge.world.block(ex, ty2, ez) == AIR || ge.world.block(ex, ty2 + 1, ez) == AIR)

    // explosion above the world ceiling must not trap (inverted range regression)
    ge.mobs.primeTNT(x: ge.px, y: Double(WORLD_H) + 6, z: ge.pz, fuse: 0.05)
    for _ in 0..<30 { ge.mobs.tick(dt: 1.0 / 30.0, game: ge) }
    check("explosion above world top does not crash", true)

    // eating fills the hunger bar (not hp)
    ge.hp = 10
    ge.hunger = 10
    ge.inv[PORKCHOP] = 1
    ge.hotbar[0] = PORKCHOP
    ge.selSlot = 0
    ge.eatHeld(ITEMS[PORKCHOP]!)
    check("eating a porkchop fills 3 hunger", ge.hunger == 13 && ge.inv[PORKCHOP] == 0 && ge.hp == 10)
    check("cooked food feeds more than raw",
          ITEMS[COOKED_PORKCHOP]!.food > ITEMS[PORKCHOP]!.food && ITEMS[STEAK]!.food == 8)

    // ---- hunger & ladders
    let gv = Game(loadFromDisk: false, seed: 41)
    gv.captured = true
    gv.creative = false

    // starvation ticks hp down but never kills
    gv.hunger = 0
    gv.hp = 3
    for _ in 0..<600 { gv.tick(1.0 / 60.0) }         // 10 s → two starvation ticks
    check("starvation damages down to 1 hp", gv.hp == 1)

    // a full hunger bar regenerates hp and costs hunger
    gv.hunger = 20
    for _ in 0..<720 { gv.tick(1.0 / 60.0) }         // 12 s
    check("full hunger regenerates hp", gv.hp > 1)
    check("regeneration consumes hunger", gv.hunger < 20)

    // sprint is gated on hunger
    gv.hunger = 4
    gv.ctrlDown = true
    gv.keys.insert(KC.w)
    gv.tick(1.0 / 60.0)
    check("cannot sprint while starving", !gv.sprinting)
    gv.keys.remove(KC.w)
    gv.ctrlDown = false

    // ladder pillar: hold space to climb
    let lpx = Int(gv.px.rounded(.down)), lpz = Int(gv.pz.rounded(.down))
    let lgh = gv.world.terrainHeight(lpx, lpz)
    for dy in 1...8 {
        gv.world.editBlock(lpx + 1, lgh + dy, lpz, PLANKS)   // support wall
        gv.world.editBlock(lpx, lgh + dy, lpz, LADDER)
    }
    gv.px = Double(lpx) + 0.5; gv.pz = Double(lpz) + 0.5
    gv.py = Double(lgh + 1); gv.vy = 0
    gv.keys.insert(KC.space)
    for _ in 0..<120 { gv.tick(1.0 / 60.0) }         // 2 s climbing
    gv.keys.remove(KC.space)
    check("ladder climbing ascends", gv.py > Double(lgh) + 4)
    check("ladder is non-solid cross block", !isSolid(LADDER) && !info(LADDER).cube)

    // ---- crafting & tools
    let gc = Game(loadFromDisk: false, seed: 21)
    gc.creative = false
    gc.captured = true

    gc.inv[LOG] = 1
    let plankRecipe = RECIPES.first { $0.output == PLANKS }!
    check("can craft planks from a log", gc.canCraft(plankRecipe))
    gc.craft(plankRecipe)
    check("crafting consumes and produces", gc.inv[LOG] == 0 && gc.inv[PLANKS] == 4)
    let pickRecipe = RECIPES.first { $0.output == PICK_WOOD }!
    gc.inv[STICK] = 2
    check("tool recipe blocked away from a table", !gc.canCraft(pickRecipe))

    // drop gating: stone without a pick drops nothing; with a pick drops cobble
    let gx = Int(gc.px.rounded(.down)) + 2, gz2 = Int(gc.pz.rounded(.down))
    let gy = gc.world.terrainHeight(gx, gz2)
    gc.world.editBlock(gx, gy, gz2, STONE)
    let stoneHit = RayHit(bx: gx, by: gy, bz: gz2, px: gx, py: gy + 1, pz: gz2, id: STONE)
    let dropsBefore = gc.mobs.entities.count
    gc.testBreak(stoneHit)
    check("stone drops nothing without a pickaxe", gc.mobs.entities.count == dropsBefore)
    gc.world.editBlock(gx, gy, gz2, STONE)
    gc.inv[PICK_WOOD] = 1
    gc.hotbar[1] = PICK_WOOD
    gc.selSlot = 1
    gc.testBreak(stoneHit)
    check("stone drops cobble with a pickaxe", gc.mobs.entities.contains { $0.kind == .item && $0.itemId == COBBLE })
    check("mining is faster with a pickaxe", gc.miningMultiplier(target: STONE) == 2.0)

    // leaves occasionally drop apples (12% per break)
    let ax = Int(gc.px.rounded(.down)) + 3, az = Int(gc.pz.rounded(.down)) + 3
    let ay = gc.world.terrainHeight(ax, az) + 2
    var appleFound = false
    for _ in 0..<150 where !appleFound {
        gc.world.editBlock(ax, ay, az, LEAVES)
        gc.testBreak(RayHit(bx: ax, by: ay, bz: az, px: ax, py: ay + 1, pz: az, id: LEAVES))
        appleFound = gc.mobs.entities.contains { $0.kind == .item && $0.itemId == APPLE }
    }
    check("leaves sometimes drop an apple", appleFound)

    // chest storage round trip through save/load
    gc.chests["1,2,3"] = [COBBLE: 5]
    gc.chestTake("1,2,3", COBBLE, all: false)
    check("chest take moves one item", gc.inv[COBBLE, default: 0] >= 1 && gc.chests["1,2,3"]?[COBBLE] == 4)
    gc.chestPut("1,2,3", COBBLE, all: true)
    check("chest put moves all back", gc.inv[COBBLE, default: 0] == 0)
    gc.save()
    let gc2 = Game(loadFromDisk: true)
    check("chests persist through save/load", gc2.chests["1,2,3"]?[COBBLE] == 5)
    check("entities persist through save/load", gc2.mobs.entities.contains { $0.kind == .item })

    // exploded chests spill and clear their storage (no loot resurrection)
    let cx2 = Int(gc.px.rounded(.down)) - 3, cz3 = Int(gc.pz.rounded(.down))
    let cy2 = gc.world.terrainHeight(cx2, cz3) + 1
    gc.world.editBlock(cx2, cy2, cz3, CHEST)
    let chestKey = "\(cx2),\(cy2),\(cz3)"
    gc.chests[chestKey] = [DIAMOND_I: 3]
    gc.mobs.primeTNT(x: Double(cx2) + 0.5, y: Double(cy2) + 1, z: Double(cz3) + 0.5, fuse: 0.05)
    for _ in 0..<30 { gc.mobs.tick(dt: 1.0 / 30.0, game: gc) }
    check("exploded chest storage is cleared", gc.chests[chestKey] == nil)
    check("exploded chest spills its items",
          gc.mobs.entities.contains { $0.kind == .item && $0.itemId == DIAMOND_I } || gc.inv[DIAMOND_I, default: 0] > 0)

    // ---- furnace / bow / new mobs
    let gf = Game(loadFromDisk: false, seed: 31)
    gf.creative = false
    gf.captured = true

    // smelting: iron ore + coal → iron ingot, furnace lights up then goes out
    let fx = Int(gf.px.rounded(.down)) + 2, fz = Int(gf.pz.rounded(.down))
    let fby = gf.world.terrainHeight(fx, fz) + 1
    gf.world.editBlock(fx, fby, fz, FURNACE)
    let fkey = "\(fx),\(fby),\(fz)"
    gf.inv[IRON_ORE] = 1
    gf.inv[COAL_I] = 1
    gf.furnacePut(fkey, IRON_ORE, all: true)
    gf.furnacePut(fkey, COAL_I, all: true)
    check("furnace accepts ore and fuel",
          gf.furnaces[fkey]?.inCount == 1 && gf.furnaces[fkey]?.fuelCount == 1)
    for _ in 0..<90 { gf.tick(1.0 / 60.0) }
    check("furnace lights while burning", gf.world.block(fx, fby, fz) == FURNACE_LIT)
    for _ in 0..<300 { gf.tick(1.0 / 60.0) }
    check("furnace smelts iron ore into an ingot",
          gf.furnaces[fkey]?.outId == IRON_I && gf.furnaces[fkey]?.outCount == 1)

    // bow: charge and release fires an arrow, consumes one
    gf.hotbar[0] = BOW
    gf.selSlot = 0
    gf.inv[BOW] = 1
    gf.inv[ARROW] = 2
    gf.pitch = 0.5                       // aim upward so the arrow flies free
    gf.mouseR = true
    for _ in 0..<40 { gf.tick(1.0 / 60.0) }
    gf.mouseR = false
    gf.tick(1.0 / 60.0)
    check("bow fires an arrow and consumes one",
          gf.inv[ARROW] == 1 && gf.mobs.entities.contains { $0.kind == .arrow && $0.fromPlayer })

    // a worn-out bow (count 0) must not fire
    gf.inv[BOW] = 0
    gf.mouseR = true
    for _ in 0..<40 { gf.tick(1.0 / 60.0) }
    gf.mouseR = false
    gf.tick(1.0 / 60.0)
    check("broken bow cannot fire", gf.inv[ARROW] == 1)
    gf.inv[BOW] = 1

    // cow drops raw beef
    gf.mobs.spawnMob(.cow, x: gf.px + 4, y: gf.py + 1, z: gf.pz)
    if let cow = gf.mobs.entities.first(where: { $0.kind == .cow }) {
        gf.mobs.hurt(cow, 12, knockX: 0, knockZ: 0, game: gf)
    }
    check("cow drops raw beef on death",
          gf.mobs.entities.contains { $0.kind == .item && $0.itemId == RAW_BEEF })

    // furnace + new mobs persist
    gf.mobs.spawnMob(.skeleton, x: gf.px + 6, y: gf.py + 1, z: gf.pz)
    gf.save()
    let gf2 = Game(loadFromDisk: true)
    check("furnace state persists through save/load", gf2.furnaces[fkey]?.outId == IRON_I)
    check("skeleton persists through save/load", gf2.mobs.entities.contains { $0.kind == .skeleton })

    print(fail == 0 ? "\nAll \(pass) tests passed." : "\n\(fail) of \(pass + fail) tests FAILED.")
    return fail == 0
}
