import AppKit
import MetalKit
import UniformTypeIdentifiers

// ============================================================= selftest
if CommandLine.arguments.contains("--selftest") {
    exit(runSelfTests() ? 0 : 1)
}

// ============================================================= icon export (packaging helper)
if let idx = CommandLine.arguments.firstIndex(of: "--icon"), idx + 1 < CommandLine.arguments.count {
    let out = URL(fileURLWithPath: CommandLine.arguments[idx + 1])
    let px = blockIconRGBA(GRASS, atlas: buildAtlasRGBA())
    let scale = 30, size = 1024, off = (1024 - 32 * scale) / 2
    var big = [UInt8](repeating: 0, count: size * size * 4)
    for y in 0..<(32 * scale) { for x in 0..<(32 * scale) {
        let si = ((y / scale) * 32 + (x / scale)) * 4
        guard px[si + 3] > 0 else { continue }
        let di = ((y + off) * size + x + off) * 4
        big[di] = px[si]; big[di + 1] = px[si + 1]; big[di + 2] = px[si + 2]; big[di + 3] = px[si + 3]
    }}
    if let provider = CGDataProvider(data: Data(big) as CFData),
       let cg = CGImage(width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32,
                        bytesPerRow: size * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                        provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent),
       let dest = CGImageDestinationCreateWithURL(out as CFURL, UTType.png.identifier as CFString, 1, nil) {
        CGImageDestinationAddImage(dest, cg, nil)
        CGImageDestinationFinalize(dest)
        exit(0)
    }
    exit(1)
}

// ============================================================= UI state
enum UIState {
    case menu, playing, paused, inventory, chest, furnace, dead
}

// ============================================================= metal view + input
final class GameView: MTKView {
    weak var controller: GameViewController?
    override var acceptsFirstResponder: Bool { true }

    override func keyDown(with e: NSEvent) { controller?.handleKeyDown(e) }
    override func keyUp(with e: NSEvent) { controller?.game.keyUp(e.keyCode) }
    override func flagsChanged(with e: NSEvent) {
        controller?.game.shiftDown = e.modifierFlags.contains(.shift)
        controller?.game.ctrlDown = e.modifierFlags.contains(.control)
    }
    override func mouseMoved(with e: NSEvent) { controller?.handleLook(e) }
    override func mouseDragged(with e: NSEvent) { controller?.handleLook(e) }
    override func rightMouseDragged(with e: NSEvent) { controller?.handleLook(e) }
    override func otherMouseDragged(with e: NSEvent) { controller?.handleLook(e) }

    override func mouseDown(with e: NSEvent) {
        guard let c = controller else { return }
        if c.state == .playing { c.game.mouseL = true; c.game.swing = 1 }
    }
    override func mouseUp(with e: NSEvent) { controller?.game.mouseL = false }
    override func rightMouseDown(with e: NSEvent) {
        guard let c = controller, c.state == .playing else { return }
        c.game.mouseR = true
    }
    override func rightMouseUp(with e: NSEvent) { controller?.game.mouseR = false }
    override func otherMouseDown(with e: NSEvent) {
        guard let c = controller, c.state == .playing else { return }
        c.game.pickBlock()
    }
    override func scrollWheel(with e: NSEvent) {
        guard let c = controller, c.state == .playing else { return }
        if abs(e.scrollingDeltaY) < 0.5 { return }
        c.game.scrollSlot(e.scrollingDeltaY < 0 ? 1 : -1)
    }
}

// ============================================================= icon cache
final class IconCache {
    private var cache: [UInt8: NSImage] = [:]
    private let atlas: [UInt8]
    init(atlas: [UInt8]) { self.atlas = atlas }

    func icon(_ id: UInt8) -> NSImage? {
        if let c = cache[id] { return c }
        guard id != AIR else { return nil }
        let px = blockIconRGBA(id, atlas: atlas)
        guard let provider = CGDataProvider(data: Data(px) as CFData),
              let cg = CGImage(width: 32, height: 32, bitsPerComponent: 8, bitsPerPixel: 32,
                               bytesPerRow: 128, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                               bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                               provider: provider, decode: nil, shouldInterpolate: false,
                               intent: .defaultIntent) else { return nil }
        let img = NSImage(cgImage: cg, size: NSSize(width: 32, height: 32))
        cache[id] = img
        return img
    }
}

// ============================================================= HUD
final class HUDView: NSView {
    weak var game: Game?
    var icons: IconCache?
    var state: UIState = .menu
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private let textShadow: NSShadow = {
        let s = NSShadow()
        s.shadowColor = NSColor.black.withAlphaComponent(0.75)
        s.shadowOffset = NSSize(width: 0, height: -1)
        s.shadowBlurRadius = 2
        return s
    }()

    override func draw(_ dirtyRect: NSRect) {
        guard let g = game else { return }
        NSGraphicsContext.current?.imageInterpolation = .none
        let b = bounds

        // damage vignette
        if g.flash > 0 {
            NSColor(srgbRed: 0.8, green: 0.05, blue: 0.05, alpha: CGFloat(g.flash) * 0.45).setFill()
            b.fill(using: .sourceOver)
        }
        guard state == .playing || state == .inventory else { return }

        // crosshair
        if state == .playing {
            NSColor(white: 1, alpha: 0.8).setFill()
            NSRect(x: b.midX - 1, y: b.midY - 9, width: 2, height: 18).fill(using: .difference)
            NSRect(x: b.midX - 9, y: b.midY - 1, width: 18, height: 2).fill(using: .difference)
        }

        drawHotbar(g, b)
        if !g.creative { drawVitals(g, b) }
        if g.debugOpen { drawDebug(g) }

        // toast
        if g.toastVisible {
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .semibold),
                .foregroundColor: NSColor(srgbRed: 1, green: 0.95, blue: 0.75, alpha: 1),
                .shadow: textShadow]
            let s = g.toastText as NSString
            let sz = s.size(withAttributes: attrs)
            s.draw(at: NSPoint(x: b.midX - sz.width / 2, y: b.maxY - 128), withAttributes: attrs)
        }
    }

    private func drawHotbar(_ g: Game, _ b: NSRect) {
        let slot: CGFloat = 48, gap: CGFloat = 5
        let totalW = 9 * slot + 8 * gap
        let x0 = b.midX - totalW / 2
        let yBase = b.maxY - 18 - slot

        let tray = NSRect(x: x0 - 7, y: yBase - 7, width: totalW + 14, height: slot + 14)
        NSColor(srgbRed: 0.05, green: 0.06, blue: 0.09, alpha: 0.62).setFill()
        NSBezierPath(roundedRect: tray, xRadius: 5, yRadius: 5).fill()

        let numFont = NSFont.monospacedSystemFont(ofSize: 8, weight: .medium)
        let cntFont = NSFont.monospacedSystemFont(ofSize: 10, weight: .bold)

        for i in 0..<9 {
            let id = g.hotbar[i]
            let sel = i == g.selSlot
            let r = NSRect(x: x0 + CGFloat(i) * (slot + gap), y: yBase - (sel ? 3 : 0), width: slot, height: slot)

            NSColor(white: 0, alpha: 0.35).setFill()
            NSBezierPath(roundedRect: r, xRadius: 3, yRadius: 3).fill()
            (sel ? NSColor.white : NSColor(white: 0.1, alpha: 0.8)).setStroke()
            let border = NSBezierPath(roundedRect: r.insetBy(dx: 1, dy: 1), xRadius: 2, yRadius: 2)
            border.lineWidth = sel ? 2.5 : 1.5
            border.stroke()

            if id != AIR, let img = icons?.icon(id) {
                let count = g.inv[id, default: 0]
                let dim = !g.creative && count <= 0
                img.draw(in: r.insetBy(dx: 7, dy: 7), from: .zero, operation: .sourceOver,
                         fraction: dim ? 0.3 : 1.0, respectFlipped: true, hints: nil)
                if !g.creative && count > 0 {
                    let s = "\(count)" as NSString
                    let attrs: [NSAttributedString.Key: Any] = [
                        .font: cntFont, .foregroundColor: NSColor.white, .shadow: textShadow]
                    let sz = s.size(withAttributes: attrs)
                    s.draw(at: NSPoint(x: r.maxX - sz.width - 3, y: r.maxY - sz.height - 1), withAttributes: attrs)
                }
                // tool durability bar
                if let item = ITEMS[id], item.durability > 0 {
                    let wear = g.toolWear[id, default: 0]
                    if wear > 0 {
                        let frac = 1 - CGFloat(wear) / CGFloat(item.durability)
                        let barW = (r.width - 12) * frac
                        NSColor.black.withAlphaComponent(0.6).setFill()
                        NSRect(x: r.minX + 6, y: r.maxY - 7, width: r.width - 12, height: 3).fill()
                        (frac > 0.4 ? NSColor(srgbRed: 0.35, green: 0.8, blue: 0.25, alpha: 1)
                                    : NSColor(srgbRed: 0.9, green: 0.25, blue: 0.15, alpha: 1)).setFill()
                        NSRect(x: r.minX + 6, y: r.maxY - 7, width: barW, height: 3).fill()
                    }
                }
            }
            ("\(i + 1)" as NSString).draw(at: NSPoint(x: r.minX + 3, y: r.minY + 1), withAttributes: [
                .font: numFont, .foregroundColor: NSColor(white: 1, alpha: 0.6), .shadow: textShadow])
        }

        // selected block name
        let name = displayName(g.hotbar[g.selSlot])
        if g.hotbar[g.selSlot] != AIR {
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .semibold),
                .foregroundColor: NSColor.white, .shadow: textShadow]
            let s = name as NSString
            let sz = s.size(withAttributes: attrs)
            s.draw(at: NSPoint(x: b.midX - sz.width / 2, y: yBase - 24), withAttributes: attrs)
        }
    }

    private func drawVitals(_ g: Game, _ b: NSRect) {
        let slot: CGFloat = 48, gap: CGFloat = 5
        let totalW = 9 * slot + 8 * gap
        let x0 = b.midX - totalW / 2
        let y = b.maxY - 18 - slot - 38

        // hearts (10 hearts = 20 hp)
        let heart: [[Int]] = [
            [0, 1, 1, 0, 1, 1, 0],
            [1, 1, 1, 1, 1, 1, 1],
            [1, 1, 1, 1, 1, 1, 1],
            [0, 1, 1, 1, 1, 1, 0],
            [0, 0, 1, 1, 1, 0, 0],
            [0, 0, 0, 1, 0, 0, 0],
        ]
        let px: CGFloat = 2
        for h in 0..<10 {
            let filled = g.hp >= (h + 1) * 2
            let half = !filled && g.hp == h * 2 + 1
            let ox = x0 + CGFloat(h) * 17
            for (ry, row) in heart.enumerated() {
                for (rx, v) in row.enumerated() where v == 1 {
                    let full = filled || (half && rx <= 3)
                    (full ? NSColor(srgbRed: 0.88, green: 0.12, blue: 0.12, alpha: 1)
                          : NSColor(white: 0.15, alpha: 0.85)).setFill()
                    NSRect(x: ox + CGFloat(rx) * px, y: y + CGFloat(ry) * px, width: px, height: px).fill()
                }
            }
        }

        // hunger drumsticks (right side, mirroring hearts)
        let drumstick: [[Int]] = [
            [0, 0, 0, 1, 1, 1, 0],
            [0, 0, 1, 2, 2, 1, 1],
            [0, 0, 1, 2, 2, 2, 1],
            [0, 1, 1, 1, 2, 1, 0],
            [1, 1, 1, 1, 1, 0, 0],
            [1, 1, 1, 0, 0, 0, 0],
            [1, 1, 0, 0, 0, 0, 0],
        ]
        let hungerI = Int(g.hunger.rounded(.down))
        for h in 0..<10 {
            let filled = hungerI >= (h + 1) * 2
            let half = !filled && hungerI == h * 2 + 1
            let ox = x0 + totalW - CGFloat(10 - h) * 17
            for (ry, row) in drumstick.enumerated() {
                for (rx, v) in row.enumerated() where v > 0 {
                    let on = filled || (half && rx >= 3)
                    let c: NSColor
                    if !on { c = NSColor(white: 0.15, alpha: 0.85) }
                    else if v == 2 { c = NSColor(srgbRed: 0.95, green: 0.72, blue: 0.45, alpha: 1) }
                    else { c = NSColor(srgbRed: 0.72, green: 0.44, blue: 0.18, alpha: 1) }
                    c.setFill()
                    NSRect(x: ox + CGFloat(rx) * px, y: y + CGFloat(ry) * px, width: px, height: px).fill()
                }
            }
        }

        // air bubbles
        if g.air < 14.9 {
            let bubbles = Int((g.air / 1.5).rounded(.up))
            for i in 0..<10 {
                let ox = x0 + totalW - CGFloat(10 - i) * 17
                let on = i >= 10 - bubbles
                (on ? NSColor(srgbRed: 0.35, green: 0.65, blue: 0.95, alpha: 1)
                    : NSColor(white: 0.15, alpha: 0.6)).setFill()
                NSBezierPath(ovalIn: NSRect(x: ox, y: y - 18, width: 12, height: 12)).fill()
            }
        }
    }

    private func drawDebug(_ g: Game) {
        let text = g.debugText() as NSString
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .medium),
            .foregroundColor: NSColor.white]
        let sz = text.boundingRect(with: NSSize(width: 600, height: 400),
                                   options: .usesLineFragmentOrigin, attributes: attrs)
        NSColor(white: 0, alpha: 0.45).setFill()
        NSRect(x: 8, y: 8, width: sz.width + 16, height: sz.height + 12).fill()
        text.draw(in: NSRect(x: 16, y: 14, width: 600, height: 400), withAttributes: attrs)
    }
}

// ============================================================= overlay (menus)
final class OverlayView: NSView {
    weak var game: Game?
    weak var controller: GameViewController?
    var icons: IconCache?
    var state: UIState = .menu { didSet { needsDisplay = true } }
    var chestKey: String?
    private var buttons: [(NSRect, () -> Void)] = []
    private var savedFlashUntil = Date.distantPast
    override var isFlipped: Bool { true }
    // pass clicks through to the game view while playing
    override func hitTest(_ point: NSPoint) -> NSView? {
        state == .playing ? nil : super.hitTest(point)
    }

    private var lastClickShift = false
    override func mouseDown(with e: NSEvent) {
        lastClickShift = e.modifierFlags.contains(.shift)
        let p = convert(e.locationInWindow, from: nil)
        for (r, action) in buttons where r.contains(p) { action(); return }
    }
    var clickWasShift: Bool { lastClickShift }

    override func draw(_ dirtyRect: NSRect) {
        buttons.removeAll()
        NSGraphicsContext.current?.imageInterpolation = .none
        guard let g = game, let c = controller else { return }
        let b = bounds
        switch state {
        case .playing: return
        case .menu, .paused: drawMenu(g, c, b, initial: state == .menu)
        case .inventory: drawInventory(g, c, b)
        case .chest: drawChest(g, c, b)
        case .furnace: drawFurnace(g, c, b)
        case .dead: drawDeath(g, c, b)
        }
    }

    private func card(_ b: NSRect, w: CGFloat, h: CGFloat, dim: CGFloat = 0.7) -> NSRect {
        NSColor(srgbRed: 0.03, green: 0.045, blue: 0.07, alpha: dim).setFill()
        b.fill()
        let r = NSRect(x: b.midX - w / 2, y: b.midY - h / 2, width: w, height: h)
        NSColor(srgbRed: 0.145, green: 0.165, blue: 0.195, alpha: 0.98).setFill()
        NSBezierPath(roundedRect: r, xRadius: 8, yRadius: 8).fill()
        NSColor.black.withAlphaComponent(0.55).setStroke()
        let border = NSBezierPath(roundedRect: r, xRadius: 8, yRadius: 8)
        border.lineWidth = 2
        border.stroke()
        return r
    }

    private func drawCentered(_ s: String, _ attrs: [NSAttributedString.Key: Any], _ midX: CGFloat, _ y: CGFloat) -> CGFloat {
        let ns = s as NSString
        let sz = ns.size(withAttributes: attrs)
        ns.draw(at: NSPoint(x: midX - sz.width / 2, y: y), withAttributes: attrs)
        return sz.height
    }

    private func button(_ label: String, _ r: NSRect, accent: Bool = false, action: @escaping () -> Void) {
        (accent ? NSColor(srgbRed: 0.42, green: 0.62, blue: 0.28, alpha: 1)
                : NSColor(srgbRed: 0.24, green: 0.27, blue: 0.31, alpha: 1)).setFill()
        NSBezierPath(roundedRect: r, xRadius: 5, yRadius: 5).fill()
        NSColor.black.withAlphaComponent(0.5).setStroke()
        let bp = NSBezierPath(roundedRect: r, xRadius: 5, yRadius: 5)
        bp.lineWidth = 1.5
        bp.stroke()
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 13, weight: .bold),
            .foregroundColor: NSColor.white]
        let sz = (label as NSString).size(withAttributes: attrs)
        (label as NSString).draw(at: NSPoint(x: r.midX - sz.width / 2, y: r.midY - sz.height / 2),
                                 withAttributes: attrs)
        buttons.append((r, action))
    }

    private func drawMenu(_ g: Game, _ c: GameViewController, _ b: NSRect, initial: Bool) {
        let r = card(b, w: min(600, b.width - 40), h: 520)
        var y = r.minY + 30

        let titleShadow = NSShadow()
        titleShadow.shadowColor = NSColor(srgbRed: 0.1, green: 0.17, blue: 0.05, alpha: 1)
        titleShadow.shadowOffset = NSSize(width: 0, height: -3)
        y += drawCentered("VOXELCRAFT", [
            .font: NSFont.systemFont(ofSize: 46, weight: .black),
            .foregroundColor: NSColor(srgbRed: 0.95, green: 0.97, blue: 0.85, alpha: 1),
            .shadow: titleShadow, .kern: 2], r.midX, y) + 4
        y += drawCentered(initial ? "A TINY MINECRAFT — NATIVE METAL EDITION" : "GAME PAUSED", [
            .font: NSFont.monospacedSystemFont(ofSize: 10.5, weight: .medium),
            .foregroundColor: NSColor(srgbRed: 0.6, green: 0.67, blue: 0.73, alpha: 1),
            .kern: 2.5], r.midX, y) + 18

        let bw: CGFloat = 300, bh: CGFloat = 34
        button(initial ? "PLAY" : "RESUME", NSRect(x: r.midX - bw / 2, y: y, width: bw, height: bh), accent: true) {
            c.setState(.playing)
        }
        y += bh + 10
        let saved = Date() < savedFlashUntil
        button(saved ? "SAVED ✓" : "SAVE WORLD", NSRect(x: r.midX - bw / 2, y: y, width: bw, height: bh)) { [weak self] in
            g.save()
            self?.savedFlashUntil = Date().addingTimeInterval(1.5)
            self?.needsDisplay = true
        }
        y += bh + 10
        button("MODE: \(g.creative ? "CREATIVE" : "SURVIVAL") ⇄", NSRect(x: r.midX - bw / 2, y: y, width: bw, height: bh)) { [weak self] in
            g.toggleMode()
            self?.needsDisplay = true
        }
        y += bh + 10
        button("QUIT", NSRect(x: r.midX - bw / 2, y: y, width: bw, height: bh)) {
            g.save()
            NSApp.terminate(nil)
        }
        y += bh + 20

        let rows: [(String, String)] = [
            ("W A S D + MOUSE", "move & look"),
            ("SPACE / ×2", "jump · double-tap = fly (creative)"),
            ("SHIFT / CTRL", "sneak · sprint"),
            ("LMB hold / RMB", "mine · place"),
            ("MMB", "pick block"),
            ("1-9 · WHEEL · E", "hotbar · inventory"),
            ("F3 · ESC", "debug · pause"),
        ]
        let keyAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .bold),
            .foregroundColor: NSColor(srgbRed: 0.85, green: 0.89, blue: 0.92, alpha: 1)]
        let descAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .regular),
            .foregroundColor: NSColor(srgbRed: 0.58, green: 0.65, blue: 0.71, alpha: 1)]
        for (k, d) in rows {
            (k as NSString).draw(at: NSPoint(x: r.minX + 52, y: y), withAttributes: keyAttrs)
            (d as NSString).draw(at: NSPoint(x: r.minX + 220, y: y), withAttributes: descAttrs)
            y += 20
        }
    }

    private func drawItemGrid(_ g: Game, list: [UInt8], counts: [UInt8: Int]?, origin: NSPoint,
                              cols: Int, cell: CGFloat, pad: CGFloat, dimEmpty: Bool,
                              action: @escaping (UInt8) -> Void) {
        let cntFont = NSFont.monospacedSystemFont(ofSize: 9, weight: .bold)
        for (i, id) in list.enumerated() {
            let col = i % cols, row = i / cols
            let cr = NSRect(x: origin.x + CGFloat(col) * (cell + pad),
                            y: origin.y + CGFloat(row) * (cell + pad), width: cell, height: cell)
            let count = counts?[id] ?? 0
            let usable = !dimEmpty || count > 0
            NSColor(white: 0, alpha: 0.4).setFill()
            NSBezierPath(roundedRect: cr, xRadius: 4, yRadius: 4).fill()
            NSColor(white: usable ? 0.55 : 0.2, alpha: 0.8).setStroke()
            let bp = NSBezierPath(roundedRect: cr.insetBy(dx: 1, dy: 1), xRadius: 3, yRadius: 3)
            bp.lineWidth = 1.5
            bp.stroke()
            if let img = icons?.icon(id) {
                img.draw(in: cr.insetBy(dx: cell * 0.16, dy: cell * 0.16), from: .zero, operation: .sourceOver,
                         fraction: usable ? 1.0 : 0.28, respectFlipped: true, hints: nil)
            }
            if counts != nil {
                let s = "\(count)" as NSString
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: cntFont,
                    .foregroundColor: usable ? NSColor.white : NSColor(white: 0.5, alpha: 1)]
                let sz = s.size(withAttributes: attrs)
                s.draw(at: NSPoint(x: cr.maxX - sz.width - 4, y: cr.maxY - sz.height - 2), withAttributes: attrs)
            }
            if usable { buttons.append((cr, { action(id) })) }
        }
    }

    private func drawInventory(_ g: Game, _ c: GameViewController, _ b: NSRect) {
        let list = PALETTE + ITEMS.keys.sorted()
        let cols = 7
        let cell: CGFloat = 50, pad: CGFloat = 7
        let rows = (list.count + cols - 1) / cols
        let gridW = CGFloat(cols) * (cell + pad) + pad
        let craftW: CGFloat = g.creative ? 0 : 330
        let gridH = CGFloat(rows) * (cell + pad)
        let craftH = g.creative ? 0 : CGFloat(RECIPES.count) * 27 + 40
        let w = gridW + craftW + 50
        let h = max(gridH, craftH) + 110
        let r = card(b, w: w, h: h, dim: 0.55)
        var y = r.minY + 20
        y += drawCentered(g.creative ? "INVENTORY — CREATIVE" : "INVENTORY & CRAFTING", [
            .font: NSFont.monospacedSystemFont(ofSize: 15, weight: .bold),
            .foregroundColor: NSColor.white, .kern: 1.5], r.midX, y) + 5
        y += drawCentered("click a block → hotbar slot \(g.selSlot + 1)   ·   E / ESC to close", [
            .font: NSFont.monospacedSystemFont(ofSize: 10, weight: .regular),
            .foregroundColor: NSColor(white: 0.65, alpha: 1)], r.midX, y) + 14

        let gridX = r.minX + 22
        drawItemGrid(g, list: list, counts: g.creative ? nil : g.inv,
                     origin: NSPoint(x: gridX, y: y), cols: cols, cell: cell, pad: pad,
                     dimEmpty: !g.creative) { [weak self] id in
            g.hotbar[g.selSlot] = id
            self?.needsDisplay = true
        }

        // crafting panel (survival)
        if !g.creative {
            let cx = r.minX + 22 + gridW + 14
            var cy = y
            let hasTable = g.nearCraftingTable
            (("CRAFTING" + (hasTable ? "" : "  ·  ⊠ = needs a crafting table nearby")) as NSString)
                .draw(at: NSPoint(x: cx, y: cy), withAttributes: [
                    .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .bold),
                    .foregroundColor: NSColor(white: 0.85, alpha: 1)])
            cy += 22
            let nameFont = NSFont.monospacedSystemFont(ofSize: 10.5, weight: .semibold)
            let inFont = NSFont.monospacedSystemFont(ofSize: 9, weight: .regular)
            for recipe in RECIPES {
                let rowRect = NSRect(x: cx - 4, y: cy - 2, width: craftW - 20, height: 25)
                let ok = g.canCraft(recipe)
                if ok {
                    NSColor(srgbRed: 0.28, green: 0.42, blue: 0.2, alpha: 0.55).setFill()
                    NSBezierPath(roundedRect: rowRect, xRadius: 4, yRadius: 4).fill()
                }
                if let img = icons?.icon(recipe.output) {
                    img.draw(in: NSRect(x: cx, y: cy, width: 20, height: 20), from: .zero,
                             operation: .sourceOver, fraction: ok ? 1 : 0.35, respectFlipped: true, hints: nil)
                }
                let title = "\(displayName(recipe.output))\(recipe.count > 1 ? " ×\(recipe.count)" : "")\(recipe.needsTable && !hasTable ? " ⊠" : "")"
                (title as NSString).draw(at: NSPoint(x: cx + 26, y: cy), withAttributes: [
                    .font: nameFont,
                    .foregroundColor: ok ? NSColor.white : NSColor(white: 0.45, alpha: 1)])
                let ins = recipe.inputs.map { "\($0.1)×\(displayName($0.0))" }.joined(separator: "  ")
                (ins as NSString).draw(at: NSPoint(x: cx + 26, y: cy + 12), withAttributes: [
                    .font: inFont,
                    .foregroundColor: ok ? NSColor(white: 0.75, alpha: 1) : NSColor(white: 0.38, alpha: 1)])
                if ok {
                    buttons.append((rowRect, { [weak self] in
                        g.craft(recipe)
                        self?.needsDisplay = true
                    }))
                }
                cy += 27
            }
        }
    }

    private func drawChest(_ g: Game, _ c: GameViewController, _ b: NSRect) {
        guard let key = chestKey else { return }
        let cell: CGFloat = 44, pad: CGFloat = 6
        let cols = 5
        let panelW = CGFloat(cols) * (cell + pad) + pad
        let w = panelW * 2 + 80
        let r = card(b, w: w, h: 430, dim: 0.55)
        var y = r.minY + 20
        y += drawCentered("CHEST", [
            .font: NSFont.monospacedSystemFont(ofSize: 15, weight: .bold),
            .foregroundColor: NSColor.white, .kern: 1.5], r.midX, y) + 5
        y += drawCentered("click to move 1 · shift-click to move all · E / ESC to close", [
            .font: NSFont.monospacedSystemFont(ofSize: 10, weight: .regular),
            .foregroundColor: NSColor(white: 0.65, alpha: 1)], r.midX, y) + 14

        let labelFont = NSFont.monospacedSystemFont(ofSize: 10, weight: .bold)
        let leftX = r.minX + 28
        let rightX = r.midX + 14
        ("IN CHEST" as NSString).draw(at: NSPoint(x: leftX, y: y), withAttributes: [
            .font: labelFont, .foregroundColor: NSColor(white: 0.8, alpha: 1)])
        ("YOUR ITEMS" as NSString).draw(at: NSPoint(x: rightX, y: y), withAttributes: [
            .font: labelFont, .foregroundColor: NSColor(white: 0.8, alpha: 1)])
        let gy = y + 18

        let chestContents = g.chests[key] ?? [:]
        let chestList = chestContents.keys.sorted()
        drawItemGrid(g, list: chestList, counts: chestContents,
                     origin: NSPoint(x: leftX, y: gy), cols: cols, cell: cell, pad: pad,
                     dimEmpty: true) { [weak self] id in
            g.chestTake(key, id, all: self?.clickWasShift ?? false)
            self?.needsDisplay = true
        }
        let mine = g.inv.filter { $0.value > 0 }.keys.sorted()
        drawItemGrid(g, list: mine, counts: g.inv,
                     origin: NSPoint(x: rightX, y: gy), cols: cols, cell: cell, pad: pad,
                     dimEmpty: true) { [weak self] id in
            g.chestPut(key, id, all: self?.clickWasShift ?? false)
            self?.needsDisplay = true
        }
    }

    private func drawFurnace(_ g: Game, _ c: GameViewController, _ b: NSRect) {
        guard let key = chestKey else { return }
        let f = g.furnaces[key] ?? FurnaceState()
        let cell: CGFloat = 48, pad: CGFloat = 6
        let cols = 5
        let panelW = CGFloat(cols) * (cell + pad) + pad
        let w = panelW + 260 + 80
        let r = card(b, w: w, h: 430, dim: 0.55)
        var y = r.minY + 20
        y += drawCentered("FURNACE", [
            .font: NSFont.monospacedSystemFont(ofSize: 15, weight: .bold),
            .foregroundColor: NSColor.white, .kern: 1.5], r.midX, y) + 5
        y += drawCentered("click your items to load ore & fuel · click slots to take back · E / ESC to close", [
            .font: NSFont.monospacedSystemFont(ofSize: 10, weight: .regular),
            .foregroundColor: NSColor(white: 0.65, alpha: 1)], r.midX, y) + 16

        let labelFont = NSFont.monospacedSystemFont(ofSize: 9, weight: .bold)
        let leftX = r.minX + 40
        // three furnace slots stacked: input, fuel; output to the right of an arrow
        func slot(_ x: CGFloat, _ yy: CGFloat, _ id: UInt8, _ count: Int, _ label: String, _ idx: Int) {
            let cr = NSRect(x: x, y: yy, width: cell, height: cell)
            NSColor(white: 0, alpha: 0.45).setFill()
            NSBezierPath(roundedRect: cr, xRadius: 4, yRadius: 4).fill()
            NSColor(white: 0.5, alpha: 0.8).setStroke()
            let bp = NSBezierPath(roundedRect: cr.insetBy(dx: 1, dy: 1), xRadius: 3, yRadius: 3)
            bp.lineWidth = 1.5
            bp.stroke()
            if id != 0, let img = icons?.icon(id) {
                img.draw(in: cr.insetBy(dx: 8, dy: 8), from: .zero, operation: .sourceOver,
                         fraction: 1.0, respectFlipped: true, hints: nil)
                let sc = "\(count)" as NSString
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: NSFont.monospacedSystemFont(ofSize: 10, weight: .bold),
                    .foregroundColor: NSColor.white]
                let sz = sc.size(withAttributes: attrs)
                sc.draw(at: NSPoint(x: cr.maxX - sz.width - 3, y: cr.maxY - sz.height - 2), withAttributes: attrs)
            }
            (label as NSString).draw(at: NSPoint(x: x, y: yy + cell + 3), withAttributes: [
                .font: labelFont, .foregroundColor: NSColor(white: 0.6, alpha: 1)])
            buttons.append((cr, { [weak self] in
                g.furnaceTake(key, slot: idx, all: self?.clickWasShift ?? false)
                self?.needsDisplay = true
            }))
        }
        slot(leftX, y + 10, f.inId, f.inCount, "SMELT", 0)
        slot(leftX, y + 110, f.fuelId, f.fuelCount, "FUEL", 1)
        slot(leftX + 130, y + 60, f.outId, f.outCount, "OUTPUT", 2)

        // progress arrow + flame
        let prog = CGFloat(min(1, f.progress / SMELT_TIME))
        let arrowR = NSRect(x: leftX + cell + 14, y: y + 78, width: 54, height: 8)
        NSColor(white: 0.25, alpha: 1).setFill()
        arrowR.fill()
        NSColor(srgbRed: 0.95, green: 0.65, blue: 0.2, alpha: 1).setFill()
        NSRect(x: arrowR.minX, y: arrowR.minY, width: arrowR.width * prog, height: 8).fill()
        if f.burnLeft > 0 {
            ("🔥" as NSString).draw(at: NSPoint(x: leftX + cell + 26, y: y + 96), withAttributes: [
                .font: NSFont.systemFont(ofSize: 16)])
        }

        // your items on the right
        let rightX = r.maxX - panelW - 28
        ("YOUR ITEMS" as NSString).draw(at: NSPoint(x: rightX, y: y), withAttributes: [
            .font: labelFont, .foregroundColor: NSColor(white: 0.8, alpha: 1)])
        let mine = g.inv.filter { $0.value > 0 }.keys.sorted()
        drawItemGrid(g, list: mine, counts: g.inv,
                     origin: NSPoint(x: rightX, y: y + 16), cols: cols, cell: 44, pad: pad,
                     dimEmpty: true) { [weak self] id in
            g.furnacePut(key, id, all: self?.clickWasShift ?? false)
            self?.needsDisplay = true
        }
    }

    private func drawDeath(_ g: Game, _ c: GameViewController, _ b: NSRect) {
        NSColor(srgbRed: 0.35, green: 0.02, blue: 0.02, alpha: 0.6).setFill()
        b.fill()
        var y = b.midY - 80
        y += drawCentered("YOU DIED!", [
            .font: NSFont.systemFont(ofSize: 52, weight: .black),
            .foregroundColor: NSColor(srgbRed: 1, green: 0.85, blue: 0.8, alpha: 1)], b.midX, y) + 30
        let bw: CGFloat = 260, bh: CGFloat = 40
        button("RESPAWN", NSRect(x: b.midX - bw / 2, y: y, width: bw, height: bh), accent: true) {
            g.respawn()
            c.setState(.playing)
        }
    }
}

// ============================================================= controller
final class GameViewController: NSViewController {
    let game = Game()
    var renderer: Renderer!
    var gameView: GameView!
    var hudView: HUDView!
    var overlayView: OverlayView!
    private(set) var state: UIState = .menu
    private var skipNextDelta = false

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 1280, height: 800))

        gameView = GameView(frame: root.bounds, device: MTLCreateSystemDefaultDevice())
        gameView.autoresizingMask = [.width, .height]
        gameView.controller = self
        renderer = Renderer(view: gameView, game: game)
        let icons = IconCache(atlas: renderer.atlasPixels)

        hudView = HUDView(frame: root.bounds)
        hudView.autoresizingMask = [.width, .height]
        hudView.game = game
        hudView.icons = icons

        overlayView = OverlayView(frame: root.bounds)
        overlayView.autoresizingMask = [.width, .height]
        overlayView.game = game
        overlayView.controller = self
        overlayView.icons = icons

        root.addSubview(gameView)
        root.addSubview(hudView)
        root.addSubview(overlayView)
        game.onFrame = { [weak self] in self?.frameTick() }
        view = root
    }

    private func frameTick() {
        hudView.needsDisplay = true
        if game.dead && state == .playing { setState(.dead) }
        if let req = game.pendingUI {
            game.pendingUI = nil
            switch req {
            case .chest(let key):
                overlayView.chestKey = key
                setState(.chest)
            case .furnace(let key):
                overlayView.chestKey = key
                setState(.furnace)
            case .crafting:
                setState(.inventory)
            }
        }
        if state == .inventory || state == .chest || state == .furnace { overlayView.needsDisplay = true }
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        view.window?.acceptsMouseMovedEvents = true
        view.window?.makeFirstResponder(gameView)
        NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification, object: view.window, queue: .main
        ) { [weak self] _ in
            guard let self, self.state == .playing else { return }
            self.setState(.paused)
        }
    }

    func setState(_ s: UIState) {
        guard s != state else { return }
        if s == .playing && game.dead { setState(.dead); return }
        let wasCaptured = state == .playing
        state = s
        hudView.state = s
        overlayView.state = s
        let wantCapture = s == .playing
        if wantCapture && !wasCaptured {
            warpToCenter()
            skipNextDelta = true
            CGAssociateMouseAndMouseCursorPosition(0)
            NSCursor.hide()
        } else if !wantCapture && wasCaptured {
            CGAssociateMouseAndMouseCursorPosition(1)
            NSCursor.unhide()
            game.keys.removeAll()
            game.mouseL = false
            game.mouseR = false
            game.bowCharge = 0
        }
        game.captured = wantCapture
        hudView.needsDisplay = true
    }

    private func warpToCenter() {
        guard let window = view.window else { return }
        let rectInWindow = gameView.convert(gameView.bounds, to: nil)
        let rectOnScreen = window.convertToScreen(rectInWindow)
        let mainH = NSScreen.screens.first?.frame.height ?? 0
        CGWarpMouseCursorPosition(CGPoint(x: rectOnScreen.midX, y: mainH - rectOnScreen.midY))
    }

    func handleLook(_ e: NSEvent) {
        guard state == .playing else { return }
        if skipNextDelta { skipNextDelta = false; return }
        game.look(e.deltaX, e.deltaY)
    }

    func handleKeyDown(_ e: NSEvent) {
        switch (e.keyCode, state) {
        case (KC.esc, .playing): setState(.paused)
        case (KC.esc, .paused): setState(.playing)
        case (KC.esc, .inventory), (KC.esc, .chest), (KC.esc, .furnace): setState(.playing)
        case (KC.esc, .menu): setState(.playing)
        case (KC.e, .playing): setState(.inventory)
        case (KC.e, .inventory), (KC.e, .chest), (KC.e, .furnace): setState(.playing)
        case (_, .playing): game.keyDown(e.keyCode)
        default: break
        }
    }

    @objc func saveWorld(_ sender: Any?) {
        game.save()
    }
}

// ============================================================= app bootstrap
final class AppDelegate: NSObject, NSApplicationDelegate {
    var window: NSWindow!
    var controller: GameViewController!

    func applicationDidFinishLaunching(_ notification: Notification) {
        let mainMenu = NSMenu()
        let appItem = NSMenuItem()
        mainMenu.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Save World", action: #selector(GameViewController.saveWorld(_:)), keyEquivalent: "s")
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(withTitle: "Quit VoxelCraft", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        NSApp.mainMenu = mainMenu

        controller = GameViewController()
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1280, height: 800),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered, defer: false)
        window.title = "VoxelCraft"
        window.minSize = NSSize(width: 700, height: 440)
        window.contentViewController = controller
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationWillTerminate(_ notification: Notification) {
        controller?.game.save()
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
