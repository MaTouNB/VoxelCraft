import Foundation
import simd

// ============================================================= entities
enum EntityKind {
    case pig, sheep, cow, zombie, skeleton, creeper, item, tnt, arrow
}

final class Entity {
    let kind: EntityKind
    var x: Double, y: Double, z: Double        // feet center
    var vx = 0.0, vy = 0.0, vz = 0.0
    var yaw = 0.0
    var halfW: Double, height: Double
    var onGround = false, hitWall = false, inWater = false
    var hp: Int
    var hurtT = 0.0
    var age = 0.0
    var dead = false

    // AI state
    var aiTimer = 0.0
    var wanderYaw = 0.0
    var moveSpeed = 0.0
    var fleeing = 0.0
    var fuse = -1.0                            // creeper / tnt countdown, < 0 = idle
    var attackCd = 0.0
    var soundTimer = 5.0
    var walkPhase = 0.0

    // item payload / projectile owner
    var itemId: UInt8 = 0
    var fromPlayer = false

    init(kind: EntityKind, x: Double, y: Double, z: Double) {
        self.kind = kind
        self.x = x; self.y = y; self.z = z
        switch kind {
        case .pig: halfW = 0.42; height = 0.9; hp = 10
        case .sheep: halfW = 0.42; height = 1.15; hp = 8
        case .cow: halfW = 0.45; height = 1.5; hp = 12
        case .zombie: halfW = 0.3; height = 1.9; hp = 20
        case .skeleton: halfW = 0.3; height = 1.9; hp = 16
        case .creeper: halfW = 0.3; height = 1.65; hp = 20
        case .item: halfW = 0.12; height = 0.25; hp = 999
        case .tnt: halfW = 0.49; height = 0.98; hp = 999
        case .arrow: halfW = 0.05; height = 0.1; hp = 3
        }
        soundTimer = Double.random(in: 3...10)
    }

    var isMob: Bool {
        kind == .pig || kind == .sheep || kind == .cow
        || kind == .zombie || kind == .skeleton || kind == .creeper
    }
    var hostile: Bool { kind == .zombie || kind == .skeleton || kind == .creeper }
}

// ============================================================= particles
struct Particle {
    var x: Double, y: Double, z: Double
    var vx: Double, vy: Double, vz: Double
    var life: Double
    var u: Float, v: Float, uw: Float, vh: Float   // atlas window
    var size: Float
    var gravity: Double
    var tall = false                                // rain streak
}

// ============================================================= manager
final class EntityManager {
    var entities: [Entity] = []
    var particles: [Particle] = []
    private var spawnTimer = 0.0
    private var wasNight = false
    private var pendingBooms: [(Double, Double, Double, Double, Int)] = []

    var mobCount: Int { entities.filter { $0.isMob }.count }

    // --------------------------------------------------------- spawning
    func spawnItem(_ id: UInt8, x: Double, y: Double, z: Double) {
        guard entities.count < 220 else { return }
        let e = Entity(kind: .item, x: x, y: y, z: z)
        e.itemId = id
        e.vx = Double.random(in: -1.6...1.6)
        e.vz = Double.random(in: -1.6...1.6)
        e.vy = Double.random(in: 2.5...4.0)
        entities.append(e)
    }
    func spawnMob(_ kind: EntityKind, x: Double, y: Double, z: Double) {
        let e = Entity(kind: kind, x: x, y: y, z: z)
        e.yaw = Double.random(in: 0...(2 * .pi))
        e.wanderYaw = e.yaw
        entities.append(e)
    }
    func spawnArrow(x: Double, y: Double, z: Double, vx: Double, vy: Double, vz: Double,
                    damage: Int, fromPlayer: Bool) {
        let e = Entity(kind: .arrow, x: x, y: y, z: z)
        e.vx = vx; e.vy = vy; e.vz = vz
        e.hp = damage
        e.fromPlayer = fromPlayer
        e.yaw = atan2(-vx, -vz)
        entities.append(e)
    }

    func primeTNT(x: Double, y: Double, z: Double, fuse: Double) {
        let e = Entity(kind: .tnt, x: x, y: y, z: z)
        e.fuse = fuse
        e.vy = 2.0
        entities.append(e)
    }

    // --------------------------------------------------------- physics
    private func collideAxis(_ e: Entity, _ world: World, _ axis: Int, _ d: Double) {
        let bx0 = Int((e.x - e.halfW).rounded(.down)), bx1 = Int((e.x + e.halfW).rounded(.down))
        let by0 = Int(e.y.rounded(.down)), by1 = Int((e.y + e.height).rounded(.down))
        let bz0 = Int((e.z - e.halfW).rounded(.down)), bz1 = Int((e.z + e.halfW).rounded(.down))
        var hit = false
        var val = d > 0 ? Double.infinity : -Double.infinity
        let eps = 1e-3
        for x in bx0...bx1 { for y in by0...by1 { for z in bz0...bz1 {
            if !isSolid(world.block(x, y, z)) { continue }
            hit = true
            switch axis {
            case 0: val = d > 0 ? min(val, Double(x) - e.halfW - eps) : max(val, Double(x) + 1 + e.halfW + eps)
            case 1: val = d > 0 ? min(val, Double(y) - e.height - eps) : max(val, Double(y) + 1 + eps)
            default: val = d > 0 ? min(val, Double(z) - e.halfW - eps) : max(val, Double(z) + 1 + e.halfW + eps)
            }
        }}}
        guard hit else { return }
        switch axis {
        case 0: e.x = val; e.vx = 0; e.hitWall = true
        case 1: e.y = val; if d < 0 { e.onGround = true }; e.vy = 0
        default: e.z = val; e.vz = 0; e.hitWall = true
        }
    }

    private func moveEntity(_ e: Entity, _ world: World, _ dt: Double) {
        e.hitWall = false
        e.x += e.vx * dt; collideAxis(e, world, 0, e.vx)
        e.onGround = false
        e.y += e.vy * dt; collideAxis(e, world, 1, e.vy)
        e.z += e.vz * dt; collideAxis(e, world, 2, e.vz)
    }

    // --------------------------------------------------------- combat
    func hurt(_ e: Entity, _ dmg: Int, knockX: Double, knockZ: Double, game: Game) {
        guard e.isMob, !e.dead else { return }
        e.hp -= dmg
        e.hurtT = 0.3
        e.vx += knockX; e.vz += knockZ; e.vy = max(e.vy, 4.5)
        switch e.kind {
        case .pig, .sheep, .cow:
            if e.kind == .pig { game.sounds.oink() }
            else if e.kind == .sheep { game.sounds.baa() }
            else { game.sounds.moo() }
            e.fleeing = 5
            e.wanderYaw = atan2(-knockX, -knockZ)
            e.moveSpeed = 3.8
        case .zombie: game.sounds.groan(volume: 0.6)
        case .skeleton: game.sounds.rattle()
        default: game.sounds.dig(.dirt, volume: 0.5)
        }
        if e.hp <= 0 { kill(e, game: game) }
    }

    private func kill(_ e: Entity, game: Game) {
        e.dead = true
        deathParticles(e)
        if e.kind == .pig {
            for _ in 0..<Int.random(in: 1...2) {
                spawnItem(PORKCHOP, x: e.x, y: e.y + 0.4, z: e.z)
            }
        }
        if e.kind == .sheep {
            for _ in 0..<Int.random(in: 1...2) {
                spawnItem(WOOL, x: e.x, y: e.y + 0.4, z: e.z)
            }
        }
        if e.kind == .cow {
            for _ in 0..<Int.random(in: 1...2) {
                spawnItem(RAW_BEEF, x: e.x, y: e.y + 0.4, z: e.z)
            }
        }
        if e.kind == .skeleton {
            for _ in 0..<Int.random(in: 1...3) {
                spawnItem(ARROW, x: e.x, y: e.y + 0.4, z: e.z)
            }
            if Double.random(in: 0...1) < 0.1 {
                spawnItem(BOW, x: e.x, y: e.y + 0.4, z: e.z)
            }
        }
    }

    /// Nearest live mob whose AABB the eye ray hits within maxT, with no block in between.
    func entityOnRay(game: Game, maxT: Double) -> (Entity, Double)? {
        let (dx, dy, dz) = game.eyeRay()
        let ox = game.px, oy = game.py + game.eyeHeight, oz = game.pz
        var best: (Entity, Double)?
        for e in entities where e.isMob && !e.dead {
            // slab test
            var t0 = 0.0, t1 = maxT
            let mins = [e.x - e.halfW, e.y, e.z - e.halfW]
            let maxs = [e.x + e.halfW, e.y + e.height, e.z + e.halfW]
            let o = [ox, oy, oz], d = [dx, dy, dz]
            var missed = false
            for a in 0..<3 {
                if abs(d[a]) < 1e-9 {
                    if o[a] < mins[a] || o[a] > maxs[a] { missed = true; break }
                } else {
                    var ta = (mins[a] - o[a]) / d[a]
                    var tb = (maxs[a] - o[a]) / d[a]
                    if ta > tb { swap(&ta, &tb) }
                    t0 = max(t0, ta); t1 = min(t1, tb)
                    if t0 > t1 { missed = true; break }
                }
            }
            if missed { continue }
            if best == nil || t0 < best!.1 { best = (e, t0) }
        }
        guard let (e, t) = best else { return nil }
        // occlusion: sample along the ray for solid blocks
        var s = 0.4
        while s < t {
            let bx = Int((ox + dx * s).rounded(.down))
            let by = Int((oy + dy * s).rounded(.down))
            let bz = Int((oz + dz * s).rounded(.down))
            let b = game.world.block(bx, by, bz)
            if b != AIR && b != WATER && isSolid(b) { return nil }
            s += 0.4
        }
        return (e, t)
    }

    // --------------------------------------------------------- explosions
    func requestExplosion(x: Double, y: Double, z: Double, radius: Double, maxDmg: Int) {
        pendingBooms.append((x, y, z, radius, maxDmg))
    }

    private func explode(_ x: Double, _ y: Double, _ z: Double, _ radius: Double, _ maxDmg: Int, game: Game) {
        game.sounds.explosion()
        let world = game.world
        let r = Int(radius.rounded(.up))
        let cx = Int(x.rounded(.down)), cy = Int(y.rounded(.down)), cz = Int(z.rounded(.down))
        var edits: [(Int, Int, Int, UInt8)] = []
        let yLo = max(1, cy - r), yHi = min(WORLD_H - 1, cy + r)
        if yLo <= yHi {
        for bx in (cx - r)...(cx + r) { for by in yLo...yHi { for bz in (cz - r)...(cz + r) {
            let dxx = Double(bx) + 0.5 - x, dyy = Double(by) + 0.5 - y, dzz = Double(bz) + 0.5 - z
            let d = (dxx * dxx + dyy * dyy + dzz * dzz).squareRoot()
            guard d <= radius else { continue }
            if d > radius - 1.0 && Double.random(in: 0...1) < 0.45 { continue }   // feathered edge
            let id = world.block(bx, by, bz)
            guard id != AIR, id != WATER, id != BEDROCK else { continue }
            edits.append((bx, by, bz, AIR))
            // blown-up containers spill their contents like player-broken ones
            if id == CHEST || id == FURNACE || id == FURNACE_LIT {
                game.spillStorage(bx, by, bz)
            }
            if id == TNT_B {
                primeTNT(x: Double(bx) + 0.5, y: Double(by), z: Double(bz) + 0.5,
                         fuse: Double.random(in: 0.4...1.1))
            } else if Double.random(in: 0...1) < 0.3 {
                let drop = info(id).drops
                let dropId = drop == 255 ? id : drop
                if dropId != 0 { spawnItem(dropId, x: Double(bx) + 0.5, y: Double(by) + 0.5, z: Double(bz) + 0.5) }
            }
        }}}
        }
        world.editBlocks(edits)

        // smoke + fire particles
        for _ in 0..<36 {
            let tile = Double.random(in: 0...1) < 0.6 ? T_STONE : T_GLOW
            spawnBurstParticle(x: x, y: y, z: z, tile: tile,
                               speed: Double.random(in: 2...9), size: Float.random(in: 0.12...0.3),
                               life: Double.random(in: 0.5...1.2), gravity: -3)
        }

        // knock back and damage everything nearby
        for e in entities where !e.dead {
            let dxx = e.x - x, dyy = e.y + e.height / 2 - y, dzz = e.z - z
            let d = max(0.3, (dxx * dxx + dyy * dyy + dzz * dzz).squareRoot())
            guard d < radius * 1.6 else { continue }
            let f = 1 - d / (radius * 1.6)
            if e.isMob { hurt(e, Int(f * Double(maxDmg)), knockX: dxx / d * 9 * f, knockZ: dzz / d * 9 * f, game: game) }
            else { e.vx += dxx / d * 8 * f; e.vz += dzz / d * 8 * f; e.vy += 5 * f }
        }
        let pdx = game.px - x, pdy = game.py + 0.9 - y, pdz = game.pz - z
        let pd = max(0.3, (pdx * pdx + pdy * pdy + pdz * pdz).squareRoot())
        if pd < radius * 1.8 {
            let f = 1 - pd / (radius * 1.8)
            game.damage(Int(f * Double(maxDmg)), knockX: pdx / pd * 10 * f, knockZ: pdz / pd * 10 * f)
        }
    }

    // --------------------------------------------------------- particles
    func spawnBurstParticle(x: Double, y: Double, z: Double, tile: Int,
                            speed: Double, size: Float, life: Double, gravity: Double) {
        guard particles.count < 500 else { return }
        let theta = Double.random(in: 0...(2 * .pi))
        let phi = Double.random(in: -1.2...1.2)
        particles.append(Particle(
            x: x, y: y, z: z,
            vx: cos(theta) * cos(phi) * speed, vy: sin(phi) * speed + 1.5, vz: sin(theta) * cos(phi) * speed,
            life: life,
            u: (Float(tile % 16) + Float.random(in: 0.15...0.6)) / 16,
            v: (Float(tile / 16) + Float.random(in: 0.15...0.6)) / 16,
            uw: 0.25 / 16, vh: 0.25 / 16,
            size: size, gravity: gravity))
    }

    func breakParticles(_ id: UInt8, _ bx: Int, _ by: Int, _ bz: Int) {
        guard id < UInt8(BLOCK_COUNT) else { return }
        let tile = info(id).texSide
        for _ in 0..<10 {
            spawnBurstParticle(x: Double(bx) + 0.5, y: Double(by) + 0.5, z: Double(bz) + 0.5,
                               tile: tile, speed: Double.random(in: 1...3.2),
                               size: Float.random(in: 0.06...0.11),
                               life: Double.random(in: 0.4...0.8), gravity: -16)
        }
    }

    private func deathParticles(_ e: Entity) {
        let tile: Int
        switch e.kind {
        case .pig: tile = T_PIG
        case .sheep: tile = T_WOOL
        case .cow: tile = T_COW
        case .skeleton: tile = T_SKEL
        case .zombie: tile = T_ZOMBIE
        default: tile = T_CREEPER
        }
        for _ in 0..<14 {
            spawnBurstParticle(x: e.x, y: e.y + Double(e.height) / 2, z: e.z, tile: tile,
                               speed: Double.random(in: 1...3), size: 0.1,
                               life: Double.random(in: 0.4...0.9), gravity: -12)
        }
    }

    private func smokePuff(_ e: Entity) {
        for _ in 0..<8 {
            spawnBurstParticle(x: e.x, y: e.y + Double(e.height) / 2, z: e.z, tile: T_SNOW,
                               speed: Double.random(in: 0.5...1.5), size: 0.12,
                               life: Double.random(in: 0.5...1.0), gravity: 2)
        }
    }

    func rainStep(_ dt: Double, game: Game, snow: Bool) {
        let count = Int(game.rain * 130 * dt + Double.random(in: 0...1))
        for _ in 0..<count {
            guard particles.count < 500 else { break }
            let ang = Double.random(in: 0...(2 * .pi))
            let dist = Double.random(in: 2...15)
            let px = game.px + cos(ang) * dist
            let pz = game.pz + sin(ang) * dist
            let py = min(Double(WORLD_H - 2), game.py + Double.random(in: 8...13))
            if snow {
                particles.append(Particle(x: px, y: py, z: pz,
                                          vx: Double.random(in: -0.4...0.4), vy: -2.4, vz: Double.random(in: -0.4...0.4),
                                          life: 7,
                                          u: (Float(T_SNOW % 16) + 0.4) / 16, v: (Float(T_SNOW / 16) + 0.4) / 16,
                                          uw: 0.15 / 16, vh: 0.15 / 16,
                                          size: 0.055, gravity: 0))
            } else {
                particles.append(Particle(x: px, y: py, z: pz,
                                          vx: 0, vy: -17, vz: 0,
                                          life: 2,
                                          u: Float(T_RAIN % 16) / 16, v: Float(T_RAIN / 16) / 16,
                                          uw: 1.0 / 16, vh: 1.0 / 16,
                                          size: 0.04, gravity: 0, tall: true))
            }
        }
    }

    // --------------------------------------------------------- tick
    func tick(dt: Double, game: Game) {
        let world = game.world
        let night = game.isNight

        for e in entities where !e.dead {
            e.age += dt
            e.hurtT = max(0, e.hurtT - dt)
            e.attackCd = max(0, e.attackCd - dt)
            e.inWater = info(world.block(Int(e.x.rounded(.down)),
                                         Int((e.y + 0.3).rounded(.down)),
                                         Int(e.z.rounded(.down)))).liquid
            switch e.kind {
            case .pig, .sheep, .cow: tickPig(e, dt, game: game)
            case .zombie: tickZombie(e, dt, game: game, night: night)
            case .skeleton: tickSkeleton(e, dt, game: game)
            case .creeper: tickCreeper(e, dt, game: game)
            case .item: tickItem(e, dt, game: game)
            case .tnt: tickTNT(e, dt)
            case .arrow: tickArrow(e, dt, game: game)
            }

            // shared physics
            if e.kind == .arrow {
                e.vy = max(-40, e.vy - (e.inWater ? 30 : 13) * dt)
                if e.inWater { e.vx *= exp(-5 * dt); e.vz *= exp(-5 * dt) }
            } else if e.inWater {
                e.vy += (1.6 - e.vy) * min(1, dt * 4)
            } else {
                e.vy = max(-50, e.vy - 30 * dt)
            }
            let drag = e.kind == .item ? 4.0 : (e.kind == .arrow ? 0.05 : 1.5)
            e.vx *= exp(-drag * dt); e.vz *= exp(-drag * dt)
            moveEntity(e, world, dt)
            e.walkPhase += (e.vx * e.vx + e.vz * e.vz).squareRoot() * dt * 2.0
            if e.y < -20 { e.dead = true }
        }

        // deferred explosions (may add new entities / kill others)
        let booms = pendingBooms
        pendingBooms.removeAll()
        for (x, y, z, r, dmg) in booms { explode(x, y, z, r, dmg, game: game) }

        // dawn: hostiles vanish in a puff of smoke
        if wasNight && !night {
            for e in entities where e.hostile && !e.dead { smokePuff(e); e.dead = true }
        }
        wasNight = night

        // despawn far entities, expire items
        for e in entities where !e.dead {
            let d = max(abs(e.x - game.px), abs(e.z - game.pz))
            if d > 80 { e.dead = true }
            if e.kind == .item && e.age > 300 { e.dead = true }
        }
        entities.removeAll { $0.dead }

        spawnControl(dt, game: game, night: night)

        // particles
        for i in particles.indices {
            particles[i].life -= dt
            particles[i].vy += particles[i].gravity * dt
            particles[i].x += particles[i].vx * dt
            particles[i].y += particles[i].vy * dt
            particles[i].z += particles[i].vz * dt
            if particles[i].tall || particles[i].gravity == 0 {
                let b = world.block(Int(particles[i].x.rounded(.down)),
                                    Int(particles[i].y.rounded(.down)),
                                    Int(particles[i].z.rounded(.down)))
                if b != AIR { particles[i].life = 0 }
            }
        }
        particles.removeAll { $0.life <= 0 }
    }

    // --------------------------------------------------------- per-kind AI
    private func wanderTick(_ e: Entity, _ dt: Double, idleRange: ClosedRange<Double>, speed: Double) {
        e.aiTimer -= dt
        if e.fleeing > 0 {
            e.fleeing -= dt
            if e.fleeing <= 0 { e.moveSpeed = 0 }
        } else if e.aiTimer <= 0 {
            if e.moveSpeed > 0 {
                e.moveSpeed = 0
                e.aiTimer = Double.random(in: idleRange)
            } else {
                e.wanderYaw = Double.random(in: 0...(2 * .pi))
                e.moveSpeed = speed
                e.aiTimer = Double.random(in: 1.2...3.0)
            }
        }
    }

    private func steer(_ e: Entity, _ dt: Double) {
        if e.moveSpeed > 0 {
            e.vx = -sin(e.wanderYaw) * e.moveSpeed
            e.vz = -cos(e.wanderYaw) * e.moveSpeed
            if e.hitWall && e.onGround { e.vy = 8.2 }
            if e.inWater { e.vy = max(e.vy, 2.0) }
        }
        var diff = e.wanderYaw - e.yaw
        while diff > .pi { diff -= 2 * .pi }
        while diff < -.pi { diff += 2 * .pi }
        e.yaw += diff * min(1, dt * 8)
    }

    private func tickPig(_ e: Entity, _ dt: Double, game: Game) {
        wanderTick(e, dt, idleRange: 2...5, speed: 1.1)
        steer(e, dt)
        e.soundTimer -= dt
        if e.soundTimer <= 0 {
            e.soundTimer = Double.random(in: 6...14)
            let d = max(abs(e.x - game.px), abs(e.z - game.pz))
            if d < 18 {
                let vol = Float(max(0.15, 1 - d / 20)) * 0.7
                switch e.kind {
                case .sheep: game.sounds.baa(volume: vol)
                case .cow: game.sounds.moo(volume: vol)
                default: game.sounds.oink(volume: vol)
                }
            }
        }
    }

    private func tickSkeleton(_ e: Entity, _ dt: Double, game: Game) {
        let dx = game.px - e.x, dz = game.pz - e.z
        let d = (dx * dx + dz * dz).squareRoot()
        if d < 16 && !game.creative && !game.dead {
            if d < 7 { e.wanderYaw = atan2(dx, dz); e.moveSpeed = 2.2 }        // back away
            else if d > 11 { e.wanderYaw = atan2(-dx, -dz); e.moveSpeed = 2.2 }
            else { e.wanderYaw = atan2(-dx, -dz); e.moveSpeed = 0 }
            if e.attackCd <= 0 && d >= 2.5 && d <= 15 {
                e.attackCd = 2.2
                let ax = game.px - e.x
                let ay = (game.py + 1.2) - (e.y + 1.4)
                let az = game.pz - e.z
                let dist = max(0.5, (ax * ax + ay * ay + az * az).squareRoot())
                let speed = 17.0
                spawnArrow(x: e.x + ax / dist * 0.6, y: e.y + 1.4, z: e.z + az / dist * 0.6,
                           vx: ax / dist * speed,
                           vy: ay / dist * speed + dist * 0.14,
                           vz: az / dist * speed,
                           damage: 3, fromPlayer: false)
                game.sounds.twang()
            }
        } else {
            wanderTick(e, dt, idleRange: 1...3, speed: 1.0)
        }
        steer(e, dt)
        e.soundTimer -= dt
        if e.soundTimer <= 0 {
            e.soundTimer = Double.random(in: 5...11)
            let dd = max(abs(e.x - game.px), abs(e.z - game.pz))
            if dd < 20 { game.sounds.rattle(volume: Float(max(0.15, 1 - dd / 22)) * 0.6) }
        }
    }

    private func tickArrow(_ e: Entity, _ dt: Double, game: Game) {
        if e.age > 15 { e.dead = true; return }
        // stuck in a block
        if e.hitWall || e.onGround {
            e.dead = true
            if e.fromPlayer {
                spawnItem(ARROW, x: e.x, y: e.y + 0.1, z: e.z)
            } else {
                spawnBurstParticle(x: e.x, y: e.y, z: e.z, tile: T_SKEL,
                                   speed: 0.8, size: 0.06, life: 0.4, gravity: -6)
            }
            return
        }
        e.yaw = atan2(-e.vx, -e.vz)
        // hit targets
        if e.fromPlayer {
            for m in entities where m.isMob && !m.dead {
                if e.x > m.x - m.halfW - 0.1 && e.x < m.x + m.halfW + 0.1
                    && e.z > m.z - m.halfW - 0.1 && e.z < m.z + m.halfW + 0.1
                    && e.y > m.y - 0.1 && e.y < m.y + m.height + 0.1 {
                    let sp = max(1, (e.vx * e.vx + e.vz * e.vz).squareRoot())
                    hurt(m, e.hp, knockX: e.vx / sp * 5, knockZ: e.vz / sp * 5, game: game)
                    e.dead = true
                    return
                }
            }
        } else if !game.dead && !game.creative {
            if e.x > game.px - P_R - 0.1 && e.x < game.px + P_R + 0.1
                && e.z > game.pz - P_R - 0.1 && e.z < game.pz + P_R + 0.1
                && e.y > game.py - 0.1 && e.y < game.py + P_H + 0.1 {
                let sp = max(1, (e.vx * e.vx + e.vz * e.vz).squareRoot())
                game.damage(e.hp, knockX: e.vx / sp * 6, knockZ: e.vz / sp * 6)
                e.dead = true
                return
            }
        }
    }

    private func tickZombie(_ e: Entity, _ dt: Double, game: Game, night: Bool) {
        let dx = game.px - e.x, dz = game.pz - e.z
        let d = (dx * dx + dz * dz).squareRoot()
        if d < 18 && !game.creative && !game.dead {
            e.wanderYaw = atan2(-dx, -dz)
            e.moveSpeed = 2.6
            if d < 1.6 && abs(game.py - e.y) < 2 && e.attackCd <= 0 {
                e.attackCd = 1.1
                game.damage(3, knockX: dx / max(0.1, d) * 7, knockZ: dz / max(0.1, d) * 7)
            }
        } else {
            wanderTick(e, dt, idleRange: 1...3, speed: 1.0)
        }
        steer(e, dt)
        e.soundTimer -= dt
        if e.soundTimer <= 0 {
            e.soundTimer = Double.random(in: 5...11)
            if d < 20 { game.sounds.groan(volume: Float(max(0.15, 1 - d / 22)) * 0.7) }
        }
    }

    private func tickCreeper(_ e: Entity, _ dt: Double, game: Game) {
        let dx = game.px - e.x, dz = game.pz - e.z
        let d = (dx * dx + dz * dz).squareRoot()
        if e.fuse >= 0 {
            e.moveSpeed = 0
            e.vx = 0; e.vz = 0
            e.wanderYaw = atan2(-dx, -dz)
            e.fuse -= dt
            if d > 7 { e.fuse = -1 }                          // player escaped
            else if e.fuse <= 0 {
                e.dead = true
                requestExplosion(x: e.x, y: e.y + 0.6, z: e.z, radius: 3.2, maxDmg: 16)
            }
        } else {
            if d < 3.2 && !game.creative && !game.dead {
                e.fuse = 1.5
                game.sounds.creeperHiss()
            }
            wanderTick(e, dt, idleRange: 2...5, speed: 1.0)
        }
        steer(e, dt)
    }

    private func tickItem(_ e: Entity, _ dt: Double, game: Game) {
        e.yaw += dt * 2.5
        guard !game.dead, e.age > 0.5 else { return }
        let dx = game.px - e.x, dy = (game.py + 0.8) - e.y, dz = game.pz - e.z
        let d = (dx * dx + dy * dy + dz * dz).squareRoot()
        if d < 1.1 {
            game.pickUp(e.itemId)
            e.dead = true
        } else if d < 2.6 {
            e.vx += dx / d * 14 * dt * 3
            e.vy += dy / d * 14 * dt * 3
            e.vz += dz / d * 14 * dt * 3
        }
    }

    private func tickTNT(_ e: Entity, _ dt: Double) {
        e.fuse -= dt
        if e.fuse <= 0 {
            e.dead = true
            requestExplosion(x: e.x, y: e.y + 0.5, z: e.z, radius: 4.0, maxDmg: 20)
        }
    }

    // --------------------------------------------------------- spawn control
    private func spawnControl(_ dt: Double, game: Game, night: Bool) {
        spawnTimer -= dt
        guard spawnTimer <= 0 else { return }
        spawnTimer = 1.0
        let world = game.world

        func surfaceSpot(minD: Double, maxD: Double) -> (Int, Int, Int)? {
            let ang = Double.random(in: 0...(2 * .pi))
            let dist = Double.random(in: minD...maxD)
            let bx = Int((game.px + cos(ang) * dist).rounded(.down))
            let bz = Int((game.pz + sin(ang) * dist).rounded(.down))
            guard world.chunks[world.chunkPos(bx, bz)] != nil else { return nil }
            var y = WORLD_H - 2
            while y > 1 && world.block(bx, y, bz) == AIR { y -= 1 }
            let ground = world.block(bx, y, bz)
            guard isSolid(ground), ground != LEAVES else { return nil }
            guard world.block(bx, y + 1, bz) == AIR, world.block(bx, y + 2, bz) == AIR else { return nil }
            return (bx, y + 1, bz)
        }

        let pigs = entities.filter { $0.kind == .pig || $0.kind == .sheep || $0.kind == .cow }.count
        let hostiles = entities.filter { $0.hostile }.count

        if !night && pigs < 8, let (bx, by, bz) = surfaceSpot(minD: 24, maxD: 56) {
            let ground = world.block(bx, by - 1, bz)
            if ground == GRASS || ground == SNOW {
                let roll = Double.random(in: 0...1)
                let kind: EntityKind = roll < 0.34 ? .pig : roll < 0.67 ? .sheep : .cow
                for _ in 0..<Int.random(in: 1...2) {
                    spawnMob(kind, x: Double(bx) + 0.5 + Double.random(in: -1...1),
                             y: Double(by), z: Double(bz) + 0.5 + Double.random(in: -1...1))
                }
            }
        }
        if night && hostiles < 10, let (bx, by, bz) = surfaceSpot(minD: 24, maxD: 48) {
            let roll = Double.random(in: 0...1)
            spawnMob(roll < 0.45 ? .zombie : roll < 0.7 ? .skeleton : .creeper,
                     x: Double(bx) + 0.5, y: Double(by), z: Double(bz) + 0.5)
        }
    }

    // ========================================================= rendering
    /// Builds interleaved 7-float verts (pos3, uv2, sky, blk) for all entities + particles.
    func renderVerts(world: World, time: Double,
                     camRight: SIMD3<Float>, camUp: SIMD3<Float>) -> [Float] {
        var v: [Float] = []
        v.reserveCapacity(1 << 15)
        for e in entities { appendEntity(e, world, time, into: &v) }
        for p in particles { appendParticle(p, world, camRight: camRight, camUp: camUp, into: &v) }
        return v
    }

    private struct Box {
        var cx: Float, cy: Float, cz: Float      // center (model space, blocks)
        var sx: Float, sy: Float, sz: Float      // size
        var tile: Int
        var faceTile: Int = -1                   // -Z face override
        var swing: Float = 0                     // leg swing sign
        var pivotY: Float = 0
    }

    private func model(for e: Entity) -> [Box] {
        switch e.kind {
        case .pig:
            return [
                Box(cx: 0, cy: 0.62, cz: 0.06, sx: 0.62, sy: 0.5, sz: 0.87, tile: T_PIG),
                Box(cx: 0, cy: 0.75, cz: -0.56, sx: 0.5, sy: 0.5, sz: 0.44, tile: T_PIG, faceTile: T_PIG_FACE),
                Box(cx: -0.2, cy: 0.19, cz: -0.28, sx: 0.24, sy: 0.38, sz: 0.24, tile: T_PIG, swing: 1, pivotY: 0.38),
                Box(cx: 0.2, cy: 0.19, cz: -0.28, sx: 0.24, sy: 0.38, sz: 0.24, tile: T_PIG, swing: -1, pivotY: 0.38),
                Box(cx: -0.2, cy: 0.19, cz: 0.34, sx: 0.24, sy: 0.38, sz: 0.24, tile: T_PIG, swing: -1, pivotY: 0.38),
                Box(cx: 0.2, cy: 0.19, cz: 0.34, sx: 0.24, sy: 0.38, sz: 0.24, tile: T_PIG, swing: 1, pivotY: 0.38),
            ]
        case .zombie:
            return [
                Box(cx: -0.125, cy: 0.375, cz: 0, sx: 0.24, sy: 0.75, sz: 0.24, tile: T_ZOMBIE, swing: 1, pivotY: 0.75),
                Box(cx: 0.125, cy: 0.375, cz: 0, sx: 0.24, sy: 0.75, sz: 0.24, tile: T_ZOMBIE, swing: -1, pivotY: 0.75),
                Box(cx: 0, cy: 1.125, cz: 0, sx: 0.5, sy: 0.75, sz: 0.25, tile: T_ZOMBIE),
                Box(cx: -0.375, cy: 1.4, cz: -0.32, sx: 0.24, sy: 0.24, sz: 0.72, tile: T_ZOMBIE),
                Box(cx: 0.375, cy: 1.4, cz: -0.32, sx: 0.24, sy: 0.24, sz: 0.72, tile: T_ZOMBIE),
                Box(cx: 0, cy: 1.75, cz: 0, sx: 0.5, sy: 0.5, sz: 0.5, tile: T_ZOMBIE, faceTile: T_ZOMBIE_FACE),
            ]
        case .creeper:
            return [
                Box(cx: -0.14, cy: 0.19, cz: -0.2, sx: 0.24, sy: 0.38, sz: 0.24, tile: T_CREEPER, swing: 1, pivotY: 0.38),
                Box(cx: 0.14, cy: 0.19, cz: -0.2, sx: 0.24, sy: 0.38, sz: 0.24, tile: T_CREEPER, swing: -1, pivotY: 0.38),
                Box(cx: -0.14, cy: 0.19, cz: 0.2, sx: 0.24, sy: 0.38, sz: 0.24, tile: T_CREEPER, swing: -1, pivotY: 0.38),
                Box(cx: 0.14, cy: 0.19, cz: 0.2, sx: 0.24, sy: 0.38, sz: 0.24, tile: T_CREEPER, swing: 1, pivotY: 0.38),
                Box(cx: 0, cy: 0.75, cz: 0, sx: 0.5, sy: 0.75, sz: 0.31, tile: T_CREEPER),
                Box(cx: 0, cy: 1.37, cz: 0, sx: 0.5, sy: 0.5, sz: 0.5, tile: T_CREEPER, faceTile: T_CREEPER_FACE),
            ]
        case .sheep:
            return [
                Box(cx: 0, cy: 0.85, cz: 0.03, sx: 0.7, sy: 0.62, sz: 0.95, tile: T_SHEEP),
                Box(cx: 0, cy: 1.02, cz: -0.6, sx: 0.44, sy: 0.42, sz: 0.4, tile: T_SHEEP, faceTile: T_SHEEP_FACE),
                Box(cx: -0.2, cy: 0.27, cz: -0.3, sx: 0.22, sy: 0.54, sz: 0.22, tile: T_SHEEP, swing: 1, pivotY: 0.54),
                Box(cx: 0.2, cy: 0.27, cz: -0.3, sx: 0.22, sy: 0.54, sz: 0.22, tile: T_SHEEP, swing: -1, pivotY: 0.54),
                Box(cx: -0.2, cy: 0.27, cz: 0.34, sx: 0.22, sy: 0.54, sz: 0.22, tile: T_SHEEP, swing: -1, pivotY: 0.54),
                Box(cx: 0.2, cy: 0.27, cz: 0.34, sx: 0.22, sy: 0.54, sz: 0.22, tile: T_SHEEP, swing: 1, pivotY: 0.54),
            ]
        case .cow:
            return [
                Box(cx: 0, cy: 0.95, cz: 0.05, sx: 0.72, sy: 0.62, sz: 1.15, tile: T_COW),
                Box(cx: 0, cy: 1.16, cz: -0.72, sx: 0.46, sy: 0.44, sz: 0.42, tile: T_COW, faceTile: T_COW_FACE),
                Box(cx: -0.22, cy: 0.32, cz: -0.38, sx: 0.24, sy: 0.64, sz: 0.24, tile: T_COW, swing: 1, pivotY: 0.64),
                Box(cx: 0.22, cy: 0.32, cz: -0.38, sx: 0.24, sy: 0.64, sz: 0.24, tile: T_COW, swing: -1, pivotY: 0.64),
                Box(cx: -0.22, cy: 0.32, cz: 0.42, sx: 0.24, sy: 0.64, sz: 0.24, tile: T_COW, swing: -1, pivotY: 0.64),
                Box(cx: 0.22, cy: 0.32, cz: 0.42, sx: 0.24, sy: 0.64, sz: 0.24, tile: T_COW, swing: 1, pivotY: 0.64),
            ]
        case .skeleton:
            return [
                Box(cx: -0.125, cy: 0.375, cz: 0, sx: 0.2, sy: 0.75, sz: 0.2, tile: T_SKEL, swing: 1, pivotY: 0.75),
                Box(cx: 0.125, cy: 0.375, cz: 0, sx: 0.2, sy: 0.75, sz: 0.2, tile: T_SKEL, swing: -1, pivotY: 0.75),
                Box(cx: 0, cy: 1.125, cz: 0, sx: 0.46, sy: 0.75, sz: 0.2, tile: T_SKEL),
                Box(cx: -0.35, cy: 1.4, cz: -0.3, sx: 0.18, sy: 0.18, sz: 0.68, tile: T_SKEL),
                Box(cx: 0.35, cy: 1.4, cz: -0.3, sx: 0.18, sy: 0.18, sz: 0.68, tile: T_SKEL),
                Box(cx: 0, cy: 1.75, cz: 0, sx: 0.5, sy: 0.5, sz: 0.5, tile: T_SKEL, faceTile: T_SKEL_FACE),
            ]
        case .arrow:
            return [Box(cx: 0, cy: 0.03, cz: 0, sx: 0.06, sy: 0.06, sz: 0.55, tile: T_STICK)]
        case .tnt:
            return [Box(cx: 0, cy: 0.49, cz: 0, sx: 0.98, sy: 0.98, sz: 0.98, tile: T_TNT_SIDE)]
        case .item:
            if ITEMS[e.itemId] != nil { return [] }             // flat item drawn separately
            let inf = info(e.itemId)
            return [Box(cx: 0, cy: 0.16, cz: 0, sx: 0.28, sy: 0.28, sz: 0.28, tile: inf.texSide)]
        }
    }

    private func appendEntity(_ e: Entity, _ world: World, _ time: Double, into v: inout [Float]) {
        let bx = Int(e.x.rounded(.down)), bz = Int(e.z.rounded(.down))
        let by = min(WORLD_H - 1, max(0, Int((e.y + Double(e.height) * 0.5).rounded(.down))))
        var s = Float(world.skyAt(bx, by, bz)) / 15
        var b = Float(world.blkAt(bx, by, bz)) / 15
        if e.hurtT > 0 { b = 1.0; s = 1.0 }
        var scale: Float = 1
        if e.kind == .creeper && e.fuse >= 0 {
            let flash = Int(e.fuse * 8) % 2 == 0
            if flash { b = 1.0; s = 1.0 }
            scale = 1 + Float(1.5 - e.fuse) * 0.1
        }
        if e.kind == .tnt {
            if Int(e.fuse * 6) % 2 == 0 { b = 1.0; s = 1.0 }
        }

        let yawF = Float(e.yaw)
        let cy = cos(yawF), sy = sin(yawF)
        let swingAng = sin(Float(e.walkPhase)) * 0.9
        let bob: Float = e.kind == .item ? Float(sin(e.age * 2.2) * 0.06 + 0.06) : 0

        // item entities that are flat items: two crossed quads
        if e.kind == .item, let item = ITEMS[e.itemId] {
            appendFlatItem(e, item.tile, s: s, b: b, bob: bob, into: &v)
            return
        }

        for box in model(for: e) {
            for (fi, f) in FACES.enumerated() {
                let tile = (fi == 5 && box.faceTile >= 0) ? box.faceTile : box.tile
                let shade = f.shade
                let uvs: [(Float, Float)] = [(0, 1), (1, 1), (1, 0), (0, 0)]
                var corners: [SIMD3<Float>] = []
                for c in 0..<4 {
                    let su = Float(CORNERS[c].0), sv = Float(CORNERS[c].1)
                    var lx = box.cx + 0.5 * (Float(f.n.0) * box.sx + su * Float(f.u.0) * box.sx + sv * Float(f.v.0) * box.sx)
                    var ly = box.cy + 0.5 * (Float(f.n.1) * box.sy + su * Float(f.u.1) * box.sy + sv * Float(f.v.1) * box.sy)
                    var lz = box.cz + 0.5 * (Float(f.n.2) * box.sz + su * Float(f.u.2) * box.sz + sv * Float(f.v.2) * box.sz)
                    // leg swing about the hip
                    if box.swing != 0 {
                        let ang = swingAng * box.swing
                        let py = ly - box.pivotY, pz = lz - box.cz
                        ly = box.pivotY + py * cos(ang) - pz * sin(ang)
                        lz = box.cz + py * sin(ang) + pz * cos(ang)
                    }
                    lx *= scale; ly *= scale; lz *= scale
                    // model yaw (forward = -Z)
                    let wx = lx * cy + lz * sy
                    let wz = -lx * sy + lz * cy
                    corners.append(SIMD3<Float>(Float(e.x) + wx, Float(e.y) + ly + bob, Float(e.z) + wz))
                }
                let col = tile % 16, row = tile / 16
                for i in [0, 1, 2, 0, 2, 3] {
                    let p = corners[i]
                    let uu = (Float(col) + 0.03125 + uvs[i].0 * 0.9375) / 16
                    let vv = (Float(row) + 0.03125 + uvs[i].1 * 0.9375) / 16
                    v.append(contentsOf: [p.x, p.y, p.z, uu, vv, s * shade, b * shade])
                }
            }
        }
    }

    private func appendFlatItem(_ e: Entity, _ tile: Int, s: Float, b: Float, bob: Float, into v: inout [Float]) {
        let half: Float = 0.22
        let yawF = Float(e.yaw)
        let cy = cos(yawF), sy = sin(yawF)
        let col = tile % 16, row = tile / 16
        func quad(_ axis: Int) {
            let uvs: [(Float, Float)] = [(0, 1), (1, 1), (1, 0), (0, 0)]
            var corners: [SIMD3<Float>] = []
            for (du, dv) in [(-half, -half), (half, -half), (half, half), (-half, half)] {
                var lx: Float = 0, lz: Float = 0
                if axis == 0 { lx = du } else { lz = du }
                let ly = dv + half
                let wx = lx * cy + lz * sy
                let wz = -lx * sy + lz * cy
                corners.append(SIMD3<Float>(Float(e.x) + wx, Float(e.y) + ly + bob, Float(e.z) + wz))
            }
            for i in [0, 1, 2, 0, 2, 3] {
                let p = corners[i]
                let uu = (Float(col) + 0.03125 + uvs[i].0 * 0.9375) / 16
                let vv = (Float(row) + 0.03125 + uvs[i].1 * 0.9375) / 16
                v.append(contentsOf: [p.x, p.y, p.z, uu, vv, s, b])
            }
        }
        quad(0)
        quad(1)
    }

    private func appendParticle(_ p: Particle, _ world: World,
                                camRight: SIMD3<Float>, camUp: SIMD3<Float>, into v: inout [Float]) {
        let bx = Int(p.x.rounded(.down)), bz = Int(p.z.rounded(.down))
        let by = min(WORLD_H - 1, max(0, Int(p.y.rounded(.down))))
        let s = Float(world.skyAt(bx, by, bz)) / 15
        let b = Float(world.blkAt(bx, by, bz)) / 15
        let pos = SIMD3<Float>(Float(p.x), Float(p.y), Float(p.z))
        let right = camRight * p.size
        let up = p.tall ? SIMD3<Float>(0, 0.55, 0) : camUp * p.size
        let corners = [pos - right - up, pos + right - up, pos + right + up, pos - right + up]
        let uvs: [(Float, Float)] = [(p.u, p.v + p.vh), (p.u + p.uw, p.v + p.vh),
                                     (p.u + p.uw, p.v), (p.u, p.v)]
        for i in [0, 1, 2, 0, 2, 3] {
            let c = corners[i]
            v.append(contentsOf: [c.x, c.y, c.z, uvs[i].0, uvs[i].1, s, b])
        }
    }
}
