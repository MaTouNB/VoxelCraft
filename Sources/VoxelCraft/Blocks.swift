import Foundation

// ============================================================= block ids
let AIR: UInt8 = 0
let GRASS: UInt8 = 1
let DIRT: UInt8 = 2
let STONE: UInt8 = 3
let COBBLE: UInt8 = 4
let SAND: UInt8 = 5
let LOG: UInt8 = 6
let LEAVES: UInt8 = 7
let PLANKS: UInt8 = 8
let BRICK: UInt8 = 9
let GLASS: UInt8 = 10
let WATER: UInt8 = 11
let BEDROCK: UInt8 = 12
let COAL_ORE: UInt8 = 13
let IRON_ORE: UInt8 = 14
let GOLD_ORE: UInt8 = 15
let DIAMOND_ORE: UInt8 = 16
let TORCH: UInt8 = 17
let SNOW: UInt8 = 18
let CACTUS: UInt8 = 19
let GLOWSTONE: UInt8 = 20
let TNT_B: UInt8 = 21
let CRAFTING_TABLE: UInt8 = 22
let CHEST: UInt8 = 23
let WOOL: UInt8 = 24
let BED: UInt8 = 25
let FURNACE: UInt8 = 26
let FURNACE_LIT: UInt8 = 27
let LADDER: UInt8 = 28
let BLOCK_COUNT = 29

// non-placeable items (ids far above the block range)
let PORKCHOP: UInt8 = 200
let STICK: UInt8 = 201
let COAL_I: UInt8 = 202
let IRON_I: UInt8 = 203
let GOLD_I: UInt8 = 204
let DIAMOND_I: UInt8 = 205
let PICK_WOOD: UInt8 = 210
let PICK_STONE: UInt8 = 211
let PICK_IRON: UInt8 = 212
let PICK_DIAMOND: UInt8 = 213
let SWORD_WOOD: UInt8 = 214
let SWORD_STONE: UInt8 = 215
let SWORD_IRON: UInt8 = 216
let SWORD_DIAMOND: UInt8 = 217
let COOKED_PORKCHOP: UInt8 = 206
let RAW_BEEF: UInt8 = 207
let STEAK: UInt8 = 208
let ARROW: UInt8 = 218
let BOW: UInt8 = 219
let APPLE: UInt8 = 220

struct ItemInfo {
    let name: String
    let tile: Int
    var food: Int = 0
    var tier: Int = 0         // pickaxe tier 1-4 (0 = not a pick)
    var damage: Int = 0       // sword attack damage (0 = not a weapon)
    var durability: Int = 0   // 0 = not a tool
}
let ITEMS: [UInt8: ItemInfo] = [
    PORKCHOP: ItemInfo(name: "Raw Porkchop", tile: 42, food: 3),
    COOKED_PORKCHOP: ItemInfo(name: "Cooked Porkchop", tile: 72, food: 8),
    RAW_BEEF: ItemInfo(name: "Raw Beef", tile: 73, food: 3),
    STEAK: ItemInfo(name: "Steak", tile: 74, food: 8),
    ARROW: ItemInfo(name: "Arrow", tile: 75),
    BOW: ItemInfo(name: "Bow", tile: 76, durability: 120),
    APPLE: ItemInfo(name: "Apple", tile: 82, food: 4),
    STICK: ItemInfo(name: "Stick", tile: 55),
    COAL_I: ItemInfo(name: "Coal", tile: 56),
    IRON_I: ItemInfo(name: "Iron Ingot", tile: 57),
    GOLD_I: ItemInfo(name: "Gold Ingot", tile: 58),
    DIAMOND_I: ItemInfo(name: "Diamond", tile: 59),
    PICK_WOOD: ItemInfo(name: "Wooden Pickaxe", tile: 60, tier: 1, durability: 60),
    PICK_STONE: ItemInfo(name: "Stone Pickaxe", tile: 61, tier: 2, durability: 130),
    PICK_IRON: ItemInfo(name: "Iron Pickaxe", tile: 62, tier: 3, durability: 250),
    PICK_DIAMOND: ItemInfo(name: "Diamond Pickaxe", tile: 63, tier: 4, durability: 1500),
    SWORD_WOOD: ItemInfo(name: "Wooden Sword", tile: 64, damage: 4, durability: 60),
    SWORD_STONE: ItemInfo(name: "Stone Sword", tile: 65, damage: 5, durability: 130),
    SWORD_IRON: ItemInfo(name: "Iron Sword", tile: 66, damage: 6, durability: 250),
    SWORD_DIAMOND: ItemInfo(name: "Diamond Sword", tile: 67, damage: 7, durability: 1500),
]

// ============================================================= crafting
struct Recipe {
    let output: UInt8
    let count: Int
    let inputs: [(UInt8, Int)]
    let needsTable: Bool
}
let RECIPES: [Recipe] = [
    Recipe(output: PLANKS, count: 4, inputs: [(LOG, 1)], needsTable: false),
    Recipe(output: STICK, count: 4, inputs: [(PLANKS, 2)], needsTable: false),
    Recipe(output: TORCH, count: 4, inputs: [(COAL_I, 1), (STICK, 1)], needsTable: false),
    Recipe(output: CRAFTING_TABLE, count: 1, inputs: [(PLANKS, 4)], needsTable: false),
    Recipe(output: PICK_WOOD, count: 1, inputs: [(PLANKS, 3), (STICK, 2)], needsTable: true),
    Recipe(output: PICK_STONE, count: 1, inputs: [(COBBLE, 3), (STICK, 2)], needsTable: true),
    Recipe(output: PICK_IRON, count: 1, inputs: [(IRON_I, 3), (STICK, 2)], needsTable: true),
    Recipe(output: PICK_DIAMOND, count: 1, inputs: [(DIAMOND_I, 3), (STICK, 2)], needsTable: true),
    Recipe(output: SWORD_WOOD, count: 1, inputs: [(PLANKS, 2), (STICK, 1)], needsTable: true),
    Recipe(output: SWORD_STONE, count: 1, inputs: [(COBBLE, 2), (STICK, 1)], needsTable: true),
    Recipe(output: SWORD_IRON, count: 1, inputs: [(IRON_I, 2), (STICK, 1)], needsTable: true),
    Recipe(output: SWORD_DIAMOND, count: 1, inputs: [(DIAMOND_I, 2), (STICK, 1)], needsTable: true),
    Recipe(output: CHEST, count: 1, inputs: [(PLANKS, 8)], needsTable: true),
    Recipe(output: BED, count: 1, inputs: [(WOOL, 3), (PLANKS, 3)], needsTable: true),
    Recipe(output: TNT_B, count: 1, inputs: [(SAND, 4), (COAL_I, 5)], needsTable: true),
    Recipe(output: FURNACE, count: 1, inputs: [(COBBLE, 8)], needsTable: true),
    Recipe(output: BOW, count: 1, inputs: [(STICK, 3), (WOOL, 3)], needsTable: true),
    Recipe(output: ARROW, count: 4, inputs: [(STICK, 1), (COBBLE, 1)], needsTable: false),
    Recipe(output: LADDER, count: 3, inputs: [(STICK, 7)], needsTable: true),
]

/// Pick tier required for a block to drop anything (0 = none).
func pickRequirement(_ id: UInt8) -> Int {
    switch id {
    case STONE, COBBLE, BRICK, COAL_ORE, FURNACE, FURNACE_LIT: return 1
    case IRON_ORE: return 2
    case GOLD_ORE, DIAMOND_ORE: return 3
    default: return 0
    }
}

// ============================================================= smelting
let SMELTS: [UInt8: UInt8] = [
    IRON_ORE: IRON_I, GOLD_ORE: GOLD_I, SAND: GLASS, COBBLE: STONE,
    PORKCHOP: COOKED_PORKCHOP, RAW_BEEF: STEAK,
]
let SMELT_TIME = 5.0
func fuelSeconds(_ id: UInt8) -> Double {
    switch id {
    case COAL_I: return 40
    case LOG, PLANKS: return 7.5
    case STICK: return 2.5
    default: return 0
    }
}

func displayName(_ id: UInt8) -> String {
    if let item = ITEMS[id] { return item.name }
    if id < UInt8(BLOCK_COUNT) { return BLOCKS[Int(id)].name }
    return "?"
}
@inline(__always) func isPlaceableBlock(_ id: UInt8) -> Bool { id != AIR && id < UInt8(BLOCK_COUNT) }

// atlas tile indices (16x16 tiles in a 256x256 atlas)
let T_GRASS_TOP = 0, T_GRASS_SIDE = 1, T_DIRT = 2, T_STONE = 3, T_COBBLE = 4
let T_SAND = 5, T_LOG_SIDE = 6, T_LOG_TOP = 7, T_LEAVES = 8, T_PLANKS = 9
let T_BRICK = 10, T_GLASS = 11, T_WATER = 12, T_BEDROCK = 13, T_COAL = 14
let T_IRON = 15, T_GOLD = 16, T_DIAMOND = 17, T_TORCH = 18, T_SNOW = 19
let T_CACTUS_SIDE = 20, T_CACTUS_TOP = 21, T_GLOW = 22
let T_CRACK0 = 24   // 24...33 = 10 crack stages
let T_TNT_SIDE = 34, T_TNT_TOP = 35
let T_PIG = 36, T_PIG_FACE = 37, T_ZOMBIE = 38, T_ZOMBIE_FACE = 39
let T_CREEPER = 40, T_CREEPER_FACE = 41
let T_PORKCHOP = 42, T_RAIN = 43, T_SNOWFLAKE = 44
let T_TABLE_TOP = 45, T_TABLE_SIDE = 46, T_CHEST_SIDE = 47, T_CHEST_FRONT = 48, T_CHEST_TOP = 49
let T_WOOL = 50, T_BED_TOP = 51, T_BED_SIDE = 52, T_SHEEP = 53, T_SHEEP_FACE = 54
let T_STICK = 55, T_COAL_ITEM = 56, T_IRON_ITEM = 57, T_GOLD_ITEM = 58, T_DIAMOND_ITEM = 59
let T_PICK0 = 60      // 60-63 = wood/stone/iron/diamond pickaxes
let T_SWORD0 = 64     // 64-67 = wood/stone/iron/diamond swords
let T_FURN_SIDE = 68, T_FURN_FRONT = 69, T_FURN_FRONT_LIT = 70, T_FURN_TOP = 71
let T_COOKED_PORK = 72, T_RAW_BEEF = 73, T_STEAK = 74, T_ARROW = 75, T_BOW = 76
let T_COW = 77, T_COW_FACE = 78, T_SKEL = 79, T_SKEL_FACE = 80
let T_LADDER = 81, T_APPLE = 82

// ============================================================= block table
struct BlockInfo {
    let name: String
    let texTop: Int, texSide: Int, texBot: Int
    let hardness: Double      // seconds to mine by hand; < 0 = unbreakable
    let opacity: Int          // light opacity 0-15
    let emission: Int         // emitted light 0-15
    let solid: Bool           // player collision
    let cube: Bool            // full cube model (false = torch cross)
    let liquid: Bool
    let material: Int         // SoundMaterial rawValue
    let drops: UInt8          // 255 = drops itself, 0 = drops nothing
}

private func blk(_ name: String, t: Int, s: Int? = nil, b: Int? = nil,
                 hard: Double, opac: Int = 15, emit: Int = 0,
                 solid: Bool = true, cube: Bool = true, liquid: Bool = false,
                 mat: Int = 0, drops: UInt8 = 255) -> BlockInfo {
    BlockInfo(name: name, texTop: t, texSide: s ?? t, texBot: b ?? s ?? t,
              hardness: hard, opacity: opac, emission: emit,
              solid: solid, cube: cube, liquid: liquid, material: mat, drops: drops)
}

let BLOCKS: [BlockInfo] = [
    blk("Air", t: 0, hard: -1, opac: 0, solid: false, cube: false, drops: 0),
    blk("Grass", t: T_GRASS_TOP, s: T_GRASS_SIDE, b: T_DIRT, hard: 0.9, mat: 1, drops: DIRT),
    blk("Dirt", t: T_DIRT, hard: 0.75, mat: 1),
    blk("Stone", t: T_STONE, hard: 1.5, mat: 0, drops: COBBLE),
    blk("Cobblestone", t: T_COBBLE, hard: 1.7, mat: 0),
    blk("Sand", t: T_SAND, hard: 0.7, mat: 2),
    blk("Oak Log", t: T_LOG_TOP, s: T_LOG_SIDE, b: T_LOG_TOP, hard: 2.4, mat: 3),
    blk("Leaves", t: T_LEAVES, hard: 0.3, opac: 1, mat: 5, drops: 0),
    blk("Planks", t: T_PLANKS, hard: 2.2, mat: 3),
    blk("Bricks", t: T_BRICK, hard: 2.0, mat: 0),
    blk("Glass", t: T_GLASS, hard: 0.4, opac: 0, mat: 4, drops: 0),
    blk("Water", t: T_WATER, hard: -1, opac: 2, solid: false, liquid: true, mat: 2, drops: 0),
    blk("Bedrock", t: T_BEDROCK, hard: -1, mat: 0, drops: 0),
    blk("Coal Ore", t: T_COAL, hard: 3.0, mat: 0, drops: COAL_I),
    blk("Iron Ore", t: T_IRON, hard: 3.4, mat: 0),
    blk("Gold Ore", t: T_GOLD, hard: 3.4, mat: 0),
    blk("Diamond Ore", t: T_DIAMOND, hard: 4.0, mat: 0, drops: DIAMOND_I),
    blk("Torch", t: T_TORCH, hard: 0.06, opac: 0, emit: 14, solid: false, cube: false, mat: 3),
    blk("Snow", t: T_SNOW, hard: 0.25, mat: 6),
    blk("Cactus", t: T_CACTUS_TOP, s: T_CACTUS_SIDE, hard: 0.5, mat: 5),
    blk("Glowstone", t: T_GLOW, hard: 0.4, emit: 15, mat: 4),
    blk("TNT", t: T_TNT_TOP, s: T_TNT_SIDE, b: T_TNT_TOP, hard: 0.1, mat: 1),
    blk("Crafting Table", t: 45, s: 46, b: T_PLANKS, hard: 2.2, mat: 3),
    blk("Chest", t: 49, s: 48, b: T_PLANKS, hard: 2.2, mat: 3),
    blk("Wool", t: 50, hard: 0.5, mat: 5),
    blk("Bed", t: 51, s: 52, b: T_PLANKS, hard: 0.4, mat: 3),
    blk("Furnace", t: 71, s: 69, b: 71, hard: 2.0, mat: 0),
    blk("Furnace", t: 71, s: 70, b: 71, hard: 2.0, emit: 13, mat: 0, drops: FURNACE),
    blk("Ladder", t: T_LADDER, hard: 0.5, opac: 0, solid: false, cube: false, mat: 3),
]

@inline(__always) func info(_ id: UInt8) -> BlockInfo { BLOCKS[Int(id)] }
@inline(__always) func isOpaqueCube(_ id: UInt8) -> Bool {
    let i = BLOCKS[Int(id)]
    return i.cube && i.opacity >= 15 && !i.liquid
}
@inline(__always) func isSolid(_ id: UInt8) -> Bool { BLOCKS[Int(id)].solid }

// palette order for the inventory screen
let PALETTE: [UInt8] = [GRASS, DIRT, STONE, COBBLE, SAND, LOG, LEAVES, PLANKS, BRICK, GLASS,
                        TORCH, GLOWSTONE, TNT_B, CRAFTING_TABLE, CHEST, FURNACE, LADDER, WOOL, BED, SNOW,
                        CACTUS, WATER, COAL_ORE, IRON_ORE, GOLD_ORE, DIAMOND_ORE, BEDROCK]
let DEFAULT_HOTBAR: [UInt8] = [GRASS, DIRT, STONE, COBBLE, PLANKS, LOG, GLASS, TORCH, BRICK]

// ============================================================= texture atlas
// deterministic pixel hash
@inline(__always) func th(_ x: Int, _ y: Int, _ s: Int) -> Double {
    var h = UInt32(truncatingIfNeeded: x &* 374_761_393 &+ y &* 668_265_263 &+ s &* 2_246_822_519)
    h = (h ^ (h >> 13)) &* 1_274_126_177
    h = h ^ (h >> 16)
    return Double(h) / Double(UInt32.max)
}

typealias RGBA = (UInt8, UInt8, UInt8, UInt8)

@inline(__always) private func shade(_ r: Int, _ g: Int, _ b: Int, _ f: Double, a: Int = 255) -> RGBA {
    (UInt8(max(0, min(255, Double(r) * f))), UInt8(max(0, min(255, Double(g) * f))),
     UInt8(max(0, min(255, Double(b) * f))), UInt8(a))
}

private func noisy(_ r: Int, _ g: Int, _ b: Int, _ x: Int, _ y: Int, _ salt: Int, _ amt: Double) -> RGBA {
    let f = 1.0 - amt + th(x, y, salt) * amt * 2
    return shade(r, g, b, f)
}

private func texPixel(_ tile: Int, _ x: Int, _ y: Int) -> RGBA {
    switch tile {
    case T_GRASS_TOP:
        let f = th(x, y, 1) * 0.28 + th(x / 2, y / 2, 2) * 0.14
        return shade(101, 168, 66, 0.82 + f)
    case T_GRASS_SIDE:
        let edge = 3 + Int(th(x, 0, 3) * 2.4)   // ragged grass fringe
        if y < edge { return texPixel(T_GRASS_TOP, x, y) }
        return texPixel(T_DIRT, x, y)
    case T_DIRT:
        var c = noisy(134, 96, 67, x, y, 4, 0.14)
        if th(x, y, 5) > 0.86 { c = shade(110, 78, 52, 1.0) }   // dark specks
        return c
    case T_STONE:
        let blotch = th(x / 3, y / 3, 6) * 0.16
        return noisy(Int(125 * (0.9 + blotch)), Int(125 * (0.9 + blotch)), Int(128 * (0.9 + blotch)), x, y, 7, 0.06)
    case T_COBBLE:
        // 4x4 jittered stones with dark mortar
        let cx = x / 4, cy = y / 4
        let jx = Int(th(cx, cy, 8) * 2), jy = Int(th(cx, cy, 9) * 2)
        let lx = (x + jx) % 4, ly = (y + jy) % 4
        if lx == 0 || ly == 0 { return shade(72, 72, 74, 1.0) }
        let f = 0.82 + th(cx, cy, 10) * 0.3
        return shade(118, 118, 121, f * (0.94 + th(x, y, 11) * 0.12))
    case T_SAND:
        return noisy(219, 207, 163, x, y, 12, 0.09)
    case T_LOG_SIDE:
        let col = 0.8 + th(x, 0, 13) * 0.35
        let ring = (x % 5 == 0) ? 0.72 : 1.0
        return shade(105, 84, 50, col * ring * (0.94 + th(x, y, 14) * 0.12))
    case T_LOG_TOP:
        let dx = Double(x) - 7.5, dy = Double(y) - 7.5
        let d = (dx * dx + dy * dy).squareRoot()
        let ring = (Int(d) % 3 == 0) ? 0.74 : 1.0
        return shade(166, 133, 84, ring * (0.92 + th(x, y, 15) * 0.16))
    case T_LEAVES:
        if th(x, y, 16) < 0.14 { return (0, 0, 0, 0) }          // holes (cutout)
        let f = 0.66 + th(x, y, 17) * 0.55
        return shade(58, 122, 44, f)
    case T_PLANKS:
        if y % 4 == 3 { return shade(92, 68, 40, 1.0) }         // board seams
        let seamX = (y / 4 % 2 == 0) ? 7 : 13
        if x == seamX { return shade(92, 68, 40, 1.0) }
        let grain = (th(0, y, 18) * 8 + Double(x) * 0.5).truncatingRemainder(dividingBy: 4) < 0.6 ? 0.88 : 1.0
        return shade(178, 136, 84, grain * (0.94 + th(x, y, 19) * 0.1))
    case T_BRICK:
        let row = y / 4
        let mortarY = y % 4 == 0
        let off = (row % 2 == 0) ? 0 : 4
        let mortarX = (x + off) % 8 == 0
        if mortarY || mortarX { return shade(188, 180, 172, 1.0) }
        return noisy(150, 82, 66, x, y, 20, 0.1)
    case T_GLASS:
        if x == 0 || y == 0 || x == 15 || y == 15 { return (222, 240, 245, 255) }
        if (x + y) % 13 == 3 && x > 2 && x < 13 { return (235, 248, 252, 160) }  // streak
        return (0, 0, 0, 0)
    case T_WATER:
        let f = 0.85 + th(x / 2, y / 2, 21) * 0.28
        return shade(52, 96, 200, f, a: 178)
    case T_BEDROCK:
        let f = th(x / 2, y / 2, 22)
        return shade(f > 0.5 ? 88 : 44, f > 0.5 ? 88 : 44, f > 0.5 ? 90 : 46, 0.9 + th(x, y, 23) * 0.2)
    case T_COAL, T_IRON, T_GOLD, T_DIAMOND:
        let salt = 30 + tile
        if th(x / 2, y / 2, salt) > 0.84 {
            switch tile {
            case T_COAL: return shade(46, 46, 46, 0.9 + th(x, y, salt + 1) * 0.2)
            case T_IRON: return shade(216, 175, 147, 0.9 + th(x, y, salt + 1) * 0.2)
            case T_GOLD: return shade(250, 216, 100, 0.9 + th(x, y, salt + 1) * 0.2)
            default: return shade(migColor(x, y), 235, 226, 1.0)
            }
        }
        return texPixel(T_STONE, x, y)
    case T_TORCH:
        if x >= 7 && x <= 8 {
            if y >= 4 && y <= 5 { return (255, 240, 160, 255) }              // hot tip
            if y == 6 { return (255, 180, 60, 255) }
            if y >= 7 { return shade(150, 116, 70, 0.85 + th(x, y, 40) * 0.3) }  // stick
        }
        return (0, 0, 0, 0)
    case T_SNOW:
        return noisy(240, 246, 250, x, y, 41, 0.035)
    case T_CACTUS_SIDE:
        let rib = x % 4 == 1 ? 0.7 : 1.0
        var c = shade(64, 128, 44, rib * (0.9 + th(x, y, 42) * 0.2))
        if x % 4 == 3 && y % 4 == 1 { c = (190, 210, 160, 255) }   // spines
        return c
    case T_CACTUS_TOP:
        if x >= 4 && x <= 11 && y >= 4 && y <= 11 { return shade(120, 176, 90, 0.92 + th(x, y, 43) * 0.16) }
        return shade(64, 128, 44, 0.9 + th(x, y, 44) * 0.2)
    case T_GLOW:
        let f = th(x / 2, y / 2, 45)
        if f > 0.62 { return shade(255, 220, 140, 0.95 + th(x, y, 46) * 0.1) }
        return shade(196, 152, 84, 0.85 + th(x, y, 47) * 0.2)
    case T_TNT_SIDE:
        if y >= 6 && y <= 9 {           // white label band with dark "TNT"
            let bar = (x >= 2 && x <= 4) || (x >= 6 && x <= 9) || (x >= 11 && x <= 13)
            let glyph = (y == 6 && bar) || (y > 6 && (x == 3 || x == 6 || x == 9 || x == 12
                        || (y == 7 && x == 7) || (y == 8 && x == 8)))
            return glyph ? shade(70, 20, 16, 1.0) : shade(228, 220, 208, 0.95 + th(x, y, 70) * 0.1)
        }
        return noisy(198, 48, 38, x, y, 71, 0.12)
    case T_TNT_TOP:
        if x >= 5 && x <= 10 && y >= 5 && y <= 10 { return noisy(226, 200, 160, x, y, 72, 0.1) }
        return noisy(198, 48, 38, x, y, 73, 0.12)
    case T_PIG:
        return noisy(238, 160, 150, x, y, 74, 0.07)
    case T_PIG_FACE:
        if (y == 5 || y == 6) && (x == 3 || x == 4 || x == 11 || x == 12) {
            return x == 3 || x == 12 ? (245, 245, 245, 255) : (30, 25, 40, 255)
        }
        if x >= 5 && x <= 10 && y >= 8 && y <= 11 {   // snout
            if y >= 9 && y <= 10 && (x == 6 || x == 9) { return (150, 70, 70, 255) }
            return noisy(220, 120, 120, x, y, 75, 0.06)
        }
        return noisy(238, 160, 150, x, y, 76, 0.07)
    case T_ZOMBIE:
        if th(x / 2, y / 2, 77) > 0.72 { return noisy(70, 110, 60, x, y, 78, 0.1) }
        return noisy(92, 140, 78, x, y, 79, 0.1)
    case T_ZOMBIE_FACE:
        if (y == 5 || y == 6) && (x == 3 || x == 4 || x == 11 || x == 12) { return (15, 15, 20, 255) }
        if y >= 10 && y <= 12 && x >= 6 && x <= 9 { return (40, 60, 35, 255) }   // mouth
        return noisy(92, 140, 78, x, y, 80, 0.1)
    case T_CREEPER:
        let g = th(x / 2, y / 2, 81)
        if g > 0.75 { return noisy(160, 200, 120, x, y, 82, 0.08) }
        if g > 0.45 { return noisy(88, 160, 70, x, y, 83, 0.08) }
        if g > 0.2 { return noisy(60, 120, 48, x, y, 84, 0.08) }
        return noisy(110, 175, 90, x, y, 85, 0.08)
    case T_CREEPER_FACE:
        // canonical creeper face, 8x8 pattern scaled 2x
        let facePat = [
            "........",
            ".XX..XX.",
            ".XX..XX.",
            "...XX...",
            "..XXXX..",
            "..XXXX..",
            "..X..X..",
            "........",
        ]
        let row = Array(facePat[min(7, y / 2)])
        if row[min(7, x / 2)] == "X" { return (12, 16, 12, 255) }
        return texPixel(T_CREEPER, x, y)
    case T_PORKCHOP:
        let pat = [
            "................",
            "......mmmm......",
            ".....mllllm.....",
            "....mllllllm....",
            "....mllllllm....",
            "....mllllllm....",
            ".....mllllm.....",
            "......mllm......",
            ".......mm.......",
            "......bb........",
            ".....bb.........",
            "....bb..........",
            "...bb...........",
            "..bb............",
            "................",
            "................",
        ]
        switch Array(pat[y])[x] {
        case "m": return (166, 70, 58, 255)
        case "l": return (232, 150, 130, 255)
        case "b": return (240, 234, 214, 255)
        default: return (0, 0, 0, 0)
        }
    case T_RAIN:
        if (x == 3 || x == 9 || x == 14) && (y + x * 5) % 4 != 0 {
            return (172, 202, 255, 168)
        }
        return (0, 0, 0, 0)
    case T_SNOWFLAKE:
        if th(x, y, 86) > 0.90 { return (245, 248, 255, 220) }
        return (0, 0, 0, 0)
    case T_TABLE_TOP:
        if x == 0 || x == 15 || y == 0 || y == 15 { return shade(96, 70, 42, 1.0) }
        if x == 5 || x == 10 || y == 5 || y == 10 { return shade(110, 82, 50, 1.0) }
        return texPixel(T_PLANKS, x, y)
    case T_TABLE_SIDE:
        // planks with a saw + hammer mark
        if (y == 4 || y == 5) && x >= 3 && x <= 7 { return shade(70, 52, 32, 1.0) }
        if y >= 6 && y <= 8 && x >= 10 && x <= 11 { return shade(160, 160, 165, 1.0) }
        return texPixel(T_PLANKS, x, y)
    case T_CHEST_SIDE, T_CHEST_FRONT, T_CHEST_TOP:
        if x == 0 || x == 15 || y == 0 || y == 15 { return shade(92, 62, 30, 1.0) }
        if tile == T_CHEST_FRONT {
            if y == 7 || y == 8 { return shade(92, 62, 30, 1.0) }
            if x >= 7 && x <= 8 && y >= 6 && y <= 9 { return shade(170, 170, 176, 1.0) }  // latch
        }
        return noisy(172, 118, 60, x, y, 90, 0.08)
    case T_WOOL:
        var c = noisy(232, 230, 226, x, y, 91, 0.05)
        if th(x, y, 92) > 0.85 { c = shade(205, 202, 198, 1.0) }
        return c
    case T_BED_TOP:
        if y <= 4 { return noisy(236, 236, 240, x, y, 93, 0.04) }        // pillow
        if y == 5 { return shade(120, 24, 24, 1.0) }
        return noisy(178, 40, 40, x, y, 94, 0.07)                        // blanket
    case T_BED_SIDE:
        if y >= 11 { return texPixel(T_PLANKS, x, y) }
        if y <= 3 { return noisy(236, 236, 240, x, y, 95, 0.04) }
        return noisy(160, 36, 36, x, y, 96, 0.07)
    case T_SHEEP:
        return texPixel(T_WOOL, x, y)
    case T_SHEEP_FACE:
        if (y == 5 || y == 6) && (x == 3 || x == 4 || x == 11 || x == 12) { return (25, 22, 30, 255) }
        if y >= 9 && y <= 12 && x >= 5 && x <= 10 { return noisy(226, 190, 180, x, y, 97, 0.05) }  // muzzle
        return texPixel(T_WOOL, x, y)
    case T_STICK:
        // diagonal stick
        let d = x - (15 - y)
        if d >= -1 && d <= 1 && x >= 2 && x <= 13 { return shade(140, 104, 60, d == 0 ? 1.0 : 0.8) }
        return (0, 0, 0, 0)
    case T_COAL_ITEM:
        let dx = Double(x) - 7.5, dy = Double(y) - 7.5
        if dx * dx + dy * dy < 22 + th(x, y, 98) * 8 { return shade(52, 52, 56, 0.8 + th(x, y, 99) * 0.4) }
        return (0, 0, 0, 0)
    case T_IRON_ITEM, T_GOLD_ITEM:
        // ingot bar
        if y >= 5 && y <= 10 && x >= 2 && x <= 13 {
            let base: (Int, Int, Int) = tile == T_IRON_ITEM ? (216, 216, 222) : (250, 208, 90)
            let f = y == 5 ? 1.15 : y == 10 ? 0.75 : 1.0
            return shade(base.0, base.1, base.2, f * (0.95 + th(x, y, 100) * 0.1))
        }
        return (0, 0, 0, 0)
    case T_DIAMOND_ITEM:
        // rhombus gem
        let dd = abs(x - 8) + abs(y - 8)
        if dd <= 6 { return shade(96, 226, 220, (dd < 3 ? 1.1 : 0.85) * (0.95 + th(x, y, 101) * 0.1)) }
        return (0, 0, 0, 0)
    case T_PICK0, T_PICK0 + 1, T_PICK0 + 2, T_PICK0 + 3:
        let heads: [(Int, Int, Int)] = [(150, 112, 66), (130, 130, 134), (216, 216, 222), (96, 226, 220)]
        let hcol = heads[tile - T_PICK0]
        // head arc across the top
        let arc = (y == 1 && x >= 4 && x <= 11) || (y == 2 && (x == 2 || x == 3 || x == 12 || x == 13))
            || ((y == 3 || y == 4) && (x == 1 || x == 14)) || (y == 5 && (x == 1 || x == 14))
            || (y == 2 && x >= 5 && x <= 10)
        if arc { return shade(hcol.0, hcol.1, hcol.2, 0.9 + th(x, y, 102) * 0.2) }
        // diagonal handle
        let d = x - (15 - y)
        if d >= -1 && d <= 0 && y >= 3 && y <= 14 { return shade(140, 104, 60, d == 0 ? 1.0 : 0.8) }
        return (0, 0, 0, 0)
    case T_SWORD0, T_SWORD0 + 1, T_SWORD0 + 2, T_SWORD0 + 3:
        let blades: [(Int, Int, Int)] = [(170, 132, 80), (140, 140, 144), (226, 226, 232), (110, 232, 226)]
        let bcol = blades[tile - T_SWORD0]
        let d = x - (15 - y)
        // blade from upper-right toward center
        if d >= -1 && d <= 1 && x >= 6 && x <= 14 && y <= 9 {
            return shade(bcol.0, bcol.1, bcol.2, d == 0 ? 1.05 : 0.85)
        }
        // guard
        if ((x == 4 && y == 9) || (x == 5 && y == 10) || (x == 6 && y == 11) || (x == 5 && y == 8) || (x == 4 && y == 11) || (x == 6 && y == 9)) {
            return shade(80, 60, 40, 1.0)
        }
        // grip
        if d >= -1 && d <= 0 && x >= 1 && x <= 4 && y >= 11 { return shade(120, 88, 50, 1.0) }
        return (0, 0, 0, 0)
    case T_FURN_SIDE, T_FURN_TOP:
        let c = texPixel(T_COBBLE, x, y)
        return (UInt8(Double(c.0) * 0.82), UInt8(Double(c.1) * 0.82), UInt8(Double(c.2) * 0.82), 255)
    case T_FURN_FRONT, T_FURN_FRONT_LIT:
        if x >= 4 && x <= 11 && y >= 8 && y <= 13 {
            if tile == T_FURN_FRONT_LIT {
                let f = th(x, y, 110)
                if y >= 12 || f > 0.55 { return shade(255, 160, 40, 0.8 + f * 0.4) }
                return shade(255, 220, 120, 0.9 + f * 0.2)
            }
            return shade(28, 26, 24, 1.0)
        }
        if y == 7 && x >= 3 && x <= 12 { return shade(60, 60, 62, 1.0) }   // lintel
        return texPixel(T_FURN_SIDE, x, y)
    case T_COOKED_PORK:
        let base = texPixel(T_PORKCHOP, x, y)
        if base.3 == 0 { return base }
        if base == (240, 234, 214, 255) { return base }                      // bone stays
        return shade(Int(Double(base.0) * 0.72), Int(Double(base.1) * 0.62), Int(Double(base.2) * 0.5), 1.0)
    case T_RAW_BEEF:
        if x >= 3 && x <= 12 && y >= 4 && y <= 11 {
            if th(x / 2, y / 2, 111) > 0.72 { return (240, 225, 220, 255) }  // marbling
            return noisy(190, 48, 45, x, y, 112, 0.1)
        }
        return (0, 0, 0, 0)
    case T_STEAK:
        if x >= 3 && x <= 12 && y >= 4 && y <= 11 {
            if (x + y) % 5 == 0 { return shade(70, 34, 22, 1.0) }            // grill lines
            return noisy(130, 72, 48, x, y, 113, 0.1)
        }
        return (0, 0, 0, 0)
    case T_ARROW:
        let d = x - (15 - y)
        // head (top-right)
        if x >= 12 && y <= 3 && abs(d) <= 2 { return shade(150, 150, 156, 1.0) }
        // shaft
        if d >= 0 && d <= 1 && x >= 4 && x <= 12 { return shade(140, 104, 60, 1.0) }
        // fletching (bottom-left)
        if x <= 4 && y >= 11 && abs(d) <= 2 { return (235, 235, 235, 255) }
        return (0, 0, 0, 0)
    case T_BOW:
        // curved limb: quarter arc + string
        let fx = Double(x) - 13.5, fy = Double(y) - 2.5
        let r = (fx * fx + fy * fy).squareRoot()
        if r >= 9.5 && r <= 11.2 && x <= 13 && y >= 2 { return shade(130, 96, 55, 1.0) }
        if x - (15 - y) >= -1 && x - (15 - y) <= 0 && x >= 2 && x <= 12 { return (225, 225, 225, 200) }  // string
        return (0, 0, 0, 0)
    case T_COW:
        if th(x / 3, y / 3, 114) > 0.62 { return noisy(235, 230, 224, x, y, 115, 0.05) }  // white patches
        return noisy(112, 78, 55, x, y, 116, 0.1)
    case T_COW_FACE:
        if (y == 5 || y == 6) && (x == 3 || x == 4 || x == 11 || x == 12) { return (25, 22, 30, 255) }
        if x >= 7 && x <= 8 && y <= 8 { return noisy(235, 230, 224, x, y, 117, 0.05) }    // blaze
        if y >= 10 && x >= 4 && x <= 11 { return noisy(222, 178, 168, x, y, 118, 0.06) }  // muzzle
        return noisy(112, 78, 55, x, y, 119, 0.1)
    case T_SKEL:
        let joint = y % 5 == 4 ? 0.78 : 1.0
        return shade(202, 200, 192, joint * (0.92 + th(x, y, 120) * 0.14))
    case T_SKEL_FACE:
        if (y == 5 || y == 6) && (x >= 3 && x <= 5 || x >= 10 && x <= 12) { return (12, 12, 14, 255) }
        if y == 8 && (x == 7 || x == 8) { return (40, 40, 42, 255) }         // nose
        if y >= 11 && y <= 13 && x >= 4 && x <= 11 && x % 2 == 0 { return (60, 58, 54, 255) }  // teeth
        return texPixel(T_SKEL, x, y)
    case T_LADDER:
        // two wooden rails + rungs, transparent between
        let rail = x == 2 || x == 3 || x == 12 || x == 13
        let rung = y % 4 == 2 && x >= 2 && x <= 13
        if rail || rung { return shade(158, 118, 66, 0.82 + th(x, y, 130) * 0.3) }
        return (0, 0, 0, 0)
    case T_APPLE:
        let adx = Double(x) - 7.5, ady = Double(y) - 9
        if adx * adx + ady * ady * 1.2 < 27 {                                // round body
            let f = 0.82 + th(x, y, 131) * 0.25
            if adx < -1.5 && ady < -0.5 { return shade(250, 120, 95, f) }    // highlight
            return shade(198, 40, 32, f)
        }
        if x == 8 && y >= 2 && y <= 4 { return shade(110, 78, 40, 1.0) }     // stem
        if (x == 9 || x == 10) && y == 3 { return shade(88, 156, 52, 1.0) }  // leaf
        return (0, 0, 0, 0)
    default:
        return (255, 0, 255, 255)
    }
}

private func migColor(_ x: Int, _ y: Int) -> Int { 108 }   // diamond r-channel

// crack overlay stages: random-walk cracks from the center, denser per stage
private func drawCrack(into px: inout [UInt8], tileX: Int, tileY: Int, stage: Int) {
    func plot(_ x: Int, _ y: Int, _ a: UInt8) {
        guard x >= 0, x < 16, y >= 0, y < 16 else { return }
        let i = ((tileY * 16 + y) * 256 + tileX * 16 + x) * 4
        px[i] = 20; px[i + 1] = 15; px[i + 2] = 10
        px[i + 3] = max(px[i + 3], a)
    }
    let walkers = 3 + stage / 2
    for w in 0..<walkers {
        var x = 7 + Int(th(w, stage, 50) * 3) - 1
        var y = 7 + Int(th(w, stage, 51) * 3) - 1
        var dx = th(w, stage, 52) > 0.5 ? 1 : -1
        var dy = th(w, stage, 53) > 0.5 ? 1 : -1
        let steps = 3 + stage
        for s in 0..<steps {
            plot(x, y, 200)
            if stage >= 5 { plot(x + 1, y, 120) }
            if stage >= 8 { plot(x, y + 1, 120) }
            let r = th(w * 31 + s, stage, 54)
            if r < 0.30 { x += dx } else if r < 0.60 { y += dy }
            else if r < 0.75 { x += dx; y += dy }
            else if r < 0.85 { dx = -dx } else if r < 0.95 { dy = -dy }
            else { x += dx; y -= dy }
        }
    }
}

/// 256x256 RGBA atlas, 16x16 tiles
func buildAtlasRGBA() -> [UInt8] {
    var px = [UInt8](repeating: 0, count: 256 * 256 * 4)
    for tile in Array(0...T_GLOW) + Array(T_TNT_SIDE...T_APPLE) {
        let tx = tile % 16, ty = tile / 16
        for y in 0..<16 { for x in 0..<16 {
            let c = texPixel(tile, x, y)
            let i = ((ty * 16 + y) * 256 + tx * 16 + x) * 4
            px[i] = c.0; px[i + 1] = c.1; px[i + 2] = c.2; px[i + 3] = c.3
        }}
    }
    for s in 0..<10 {
        let tile = T_CRACK0 + s
        drawCrack(into: &px, tileX: tile % 16, tileY: tile / 16, stage: s)
    }
    return px
}

/// 64x64 RGBA cloud texture (white where cloudy, transparent elsewhere)
func buildCloudRGBA() -> [UInt8] {
    func vn(_ x: Double, _ y: Double, _ s: Int) -> Double {
        let x0 = Int(floor(x)), y0 = Int(floor(y))
        let fx = x - floor(x), fy = y - floor(y)
        let ux = fx * fx * (3 - 2 * fx), uy = fy * fy * (3 - 2 * fy)
        // wrap at 8 cells so the texture tiles seamlessly
        func w(_ a: Int, _ b: Int) -> Double { th(((a % 8) + 8) % 8, ((b % 8) + 8) % 8, s) }
        return w(x0, y0) * (1 - ux) * (1 - uy) + w(x0 + 1, y0) * ux * (1 - uy)
             + w(x0, y0 + 1) * (1 - ux) * uy + w(x0 + 1, y0 + 1) * ux * uy
    }
    var px = [UInt8](repeating: 0, count: 64 * 64 * 4)
    for y in 0..<64 { for x in 0..<64 {
        let n = vn(Double(x) / 8, Double(y) / 8, 60) * 0.65 + vn(Double(x) / 4, Double(y) / 4, 61) * 0.35
        let i = (y * 64 + x) * 4
        if n > 0.58 {
            px[i] = 255; px[i + 1] = 255; px[i + 2] = 255
            px[i + 3] = n > 0.68 ? 235 : 170
        }
    }}
    return px
}

// ============================================================= HUD icons
// 32x32 isometric block icon rendered from atlas tiles (top / left / right faces)
func blockIconRGBA(_ id: UInt8, atlas: [UInt8]) -> [UInt8] {
    var out = [UInt8](repeating: 0, count: 32 * 32 * 4)

    func sampleTile(_ tile: Int, _ u: Double, _ v: Double) -> RGBA {
        let sx = tile % 16 * 16 + min(15, max(0, Int(u * 16)))
        let sy = tile / 16 * 16 + min(15, max(0, Int(v * 16)))
        let i = (sy * 256 + sx) * 4
        return (atlas[i], atlas[i + 1], atlas[i + 2], atlas[i + 3])
    }
    func put(_ x: Int, _ y: Int, _ c: RGBA, _ f: Double) {
        guard c.3 > 30 else { return }
        let i = (y * 32 + x) * 4
        out[i] = UInt8(Double(c.0) * f); out[i + 1] = UInt8(Double(c.1) * f)
        out[i + 2] = UInt8(Double(c.2) * f); out[i + 3] = c.3
    }
    // face = affine map (u,v)∈[0,1]² → canvas px; rasterize by inverse transform
    func face(_ a: Double, _ b: Double, _ c: Double, _ d: Double, _ tx: Double, _ ty: Double,
              tile: Int, bright: Double) {
        let det = a * d - b * c
        guard det != 0 else { return }
        for y in 0..<32 { for x in 0..<32 {
            let rx = Double(x) + 0.5 - tx, ry = Double(y) + 0.5 - ty
            let u = (d * rx - c * ry) / det
            let v = (-b * rx + a * ry) / det
            if u >= 0, u < 1, v >= 0, v < 1 {
                put(x, y, sampleTile(tile, u, v), bright)
            }
        }}
    }

    // non-placeable items: flat 2x tile
    if let item = ITEMS[id] {
        for y in 0..<32 { for x in 0..<32 {
            put(x, y, sampleTile(item.tile, Double(x) / 32, Double(y) / 32), 1.0)
        }}
        return out
    }
    guard id < UInt8(BLOCK_COUNT) else { return out }
    let inf = info(id)
    if !inf.cube || inf.liquid {
        // flat 2x tile (torch, water)
        for y in 0..<32 { for x in 0..<32 {
            put(x, y, sampleTile(inf.texSide, Double(x) / 32, Double(y) / 32), 1.0)
        }}
        return out
    }
    face(14, -7, 14, 7, 2, 9, tile: inf.texTop, bright: 1.0)      // top
    face(14, 7, 0, 13, 2, 9, tile: inf.texSide, bright: 0.62)     // left
    face(14, -7, 0, 13, 16, 16, tile: inf.texSide, bright: 0.82)  // right
    return out
}
