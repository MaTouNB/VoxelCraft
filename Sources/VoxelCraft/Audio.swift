import AVFoundation

/// Block material categories used to select the timbre of dig/place/step sounds.
enum SoundMaterial: Int {
    case stone = 0, dirt, sand, wood, glass, leaves, snow
}

/// Fully self-contained procedural sound engine.
///
/// All sounds are synthesized into mono 44.1 kHz Float32 `AVAudioPCMBuffer`s at
/// init time (no assets, no network). Playback goes through a small round-robin
/// pool of `AVAudioPlayerNode`s attached to the main mixer. If audio setup
/// fails for any reason (e.g. no output device in a headless context), the
/// engine is left nil and every play call is a silent no-op.
final class SoundEngine {

    // MARK: - Private state

    private let sampleRate: Double = 44_100
    private let variantCount = 3
    private let poolSize = 10

    private var engine: AVAudioEngine?
    private var players: [AVAudioPlayerNode] = []
    private var nextPlayerIndex = 0
    private var format: AVAudioFormat?

    /// Indexed by `SoundMaterial.rawValue`; each entry holds `variantCount` buffers.
    private var digBuffers: [[AVAudioPCMBuffer]] = []
    private var placeBuffers: [[AVAudioPCMBuffer]] = []
    private var stepBuffers: [[AVAudioPCMBuffer]] = []

    private var splashBuffers: [AVAudioPCMBuffer] = []
    private var hurtBuffers: [AVAudioPCMBuffer] = []
    private var popBuffers: [AVAudioPCMBuffer] = []
    private var oinkBuffers: [AVAudioPCMBuffer] = []
    private var baaBuffers: [AVAudioPCMBuffer] = []
    private var mooBuffers: [AVAudioPCMBuffer] = []
    private var rattleBuffers: [AVAudioPCMBuffer] = []
    private var twangBuffers: [AVAudioPCMBuffer] = []
    private var groanBuffers: [AVAudioPCMBuffer] = []
    private var hissBuffers: [AVAudioPCMBuffer] = []
    private var boomBuffers: [AVAudioPCMBuffer] = []
    private var eatBuffers: [AVAudioPCMBuffer] = []
    private var rainBuffer: AVAudioPCMBuffer?
    private var rainPlayer: AVAudioPlayerNode?
    private var rainPlaying = false

    private static let allMaterials: [SoundMaterial] = [
        .stone, .dirt, .sand, .wood, .glass, .leaves, .snow,
    ]

    // MARK: - Init

    init() {
        guard let fmt = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: sampleRate,
            channels: 1,
            interleaved: false
        ) else {
            return
        }
        format = fmt

        synthesizeAllBuffers()

        let eng = AVAudioEngine()
        var pool: [AVAudioPlayerNode] = []
        for _ in 0..<poolSize {
            let player = AVAudioPlayerNode()
            eng.attach(player)
            eng.connect(player, to: eng.mainMixerNode, format: fmt)
            pool.append(player)
        }
        let rp = AVAudioPlayerNode()
        eng.attach(rp)
        eng.connect(rp, to: eng.mainMixerNode, format: fmt)
        eng.mainMixerNode.outputVolume = 0.5
        eng.prepare()

        do {
            try eng.start()
            engine = eng
            players = pool
            rainPlayer = rp
        } catch {
            // Headless / no output device / audio unavailable: stay silent.
            engine = nil
            players = []
        }
    }

    // MARK: - Public API

    /// Mining hit / block break.
    func dig(_ m: SoundMaterial, volume: Float) {
        play(variantList(digBuffers, m), volume: volume)
    }

    /// Block placed.
    func place(_ m: SoundMaterial) {
        play(variantList(placeBuffers, m), volume: 0.6)
    }

    /// Footstep (quiet).
    func step(_ m: SoundMaterial) {
        play(variantList(stepBuffers, m), volume: 0.3)
    }

    /// Entering water.
    func splash() {
        play(splashBuffers, volume: 0.7)
    }

    /// Player damage.
    func hurt() {
        play(hurtBuffers, volume: 0.8)
    }

    /// Item pickup.
    func pop() {
        play(popBuffers, volume: 0.6)
    }

    /// Pig grunt.
    func oink(volume: Float = 0.7) {
        play(oinkBuffers, volume: volume)
    }

    /// Sheep bleat.
    func baa(volume: Float = 0.7) {
        play(baaBuffers, volume: volume)
    }

    /// Cow moo.
    func moo(volume: Float = 0.7) {
        play(mooBuffers, volume: volume)
    }

    /// Skeleton bone rattle.
    func rattle(volume: Float = 0.6) {
        play(rattleBuffers, volume: volume)
    }

    /// Bow string twang.
    func twang() {
        play(twangBuffers, volume: 0.7)
    }

    /// Zombie groan.
    func groan(volume: Float = 0.7) {
        play(groanBuffers, volume: volume)
    }

    /// Creeper fuse hiss.
    func creeperHiss() {
        play(hissBuffers, volume: 0.9)
    }

    /// Explosion boom.
    func explosion() {
        play(boomBuffers, volume: 1.0)
    }

    /// Eating munches.
    func eat() {
        play(eatBuffers, volume: 0.7)
    }

    /// Looping rain ambience; level 0 stops it.
    func setRain(_ level: Float) {
        guard let eng = engine, let rp = rainPlayer, let buf = rainBuffer else { return }
        if level <= 0.01 {
            if rainPlaying { rp.stop(); rainPlaying = false }
            return
        }
        if !eng.isRunning { try? eng.start() }
        if !rainPlaying {
            rp.scheduleBuffer(buf, at: nil, options: .loops, completionHandler: nil)
            rp.play()
            rainPlaying = true
        }
        rp.volume = min(1, level) * 0.35
    }

    // MARK: - Playback

    private func variantList(_ table: [[AVAudioPCMBuffer]], _ m: SoundMaterial) -> [AVAudioPCMBuffer] {
        let idx = m.rawValue
        guard idx >= 0, idx < table.count else { return [] }
        return table[idx]
    }

    private func play(_ variants: [AVAudioPCMBuffer], volume: Float) {
        guard let eng = engine, !players.isEmpty, let buffer = variants.randomElement() else { return }

        if !eng.isRunning {
            do { try eng.start() } catch { return }
        }

        let player = players[nextPlayerIndex]
        nextPlayerIndex = (nextPlayerIndex + 1) % players.count

        player.stop()
        player.volume = max(0, min(1, volume))
        player.scheduleBuffer(buffer, at: nil, options: [], completionHandler: nil)
        player.play()
    }

    // MARK: - Sound specs

    /// Parameters for a filtered white-noise burst with optional sine components.
    private struct BurstSpec {
        var duration: Double          // seconds
        var cutoff: Double            // one-pole low-pass cutoff at start (Hz)
        var cutoffEnd: Double?        // nil = fixed cutoff; otherwise sweep target (Hz)
        var peak: Double              // normalized peak amplitude 0...1
        var sineFreq: Double = 0      // optional low "thump" sine (Hz); 0 = none
        var sineAmp: Double = 0
        var rings: [(freq: Double, amp: Double)] = []  // faint decaying ring partials
    }

    private func digSpec(for m: SoundMaterial) -> BurstSpec {
        switch m {
        case .stone:
            return BurstSpec(duration: 0.09, cutoff: 900, cutoffEnd: nil, peak: 0.85)
        case .dirt:
            return BurstSpec(duration: 0.12, cutoff: 350, cutoffEnd: nil, peak: 0.75)
        case .sand:
            return BurstSpec(duration: 0.10, cutoff: 4000, cutoffEnd: nil, peak: 0.40)
        case .wood:
            return BurstSpec(duration: 0.09, cutoff: 600, cutoffEnd: nil, peak: 0.80,
                             sineFreq: 180, sineAmp: 0.5)
        case .glass:
            return BurstSpec(duration: 0.15, cutoff: 6000, cutoffEnd: nil, peak: 0.70,
                             rings: [(2400, 0.15), (3100, 0.12)])
        case .leaves:
            return BurstSpec(duration: 0.08, cutoff: 2000, cutoffEnd: nil, peak: 0.45)
        case .snow:
            return BurstSpec(duration: 0.08, cutoff: 500, cutoffEnd: nil, peak: 0.65)
        }
    }

    // MARK: - Synthesis (runs once at init)

    private func synthesizeAllBuffers() {
        digBuffers = []
        placeBuffers = []
        stepBuffers = []

        for material in Self.allMaterials {
            let base = digSpec(for: material)

            digBuffers.append(burstVariants(of: base))

            // place = shorter / quieter variant of dig.
            var placeSpec = base
            placeSpec.duration = 0.06
            placeSpec.peak *= 0.7
            placeSpec.sineAmp *= 0.7
            placeBuffers.append(burstVariants(of: placeSpec))

            // step = very short and quiet.
            var stepSpec = base
            stepSpec.duration = 0.05
            stepSpec.peak *= 0.6
            stepSpec.sineAmp *= 0.5
            stepBuffers.append(burstVariants(of: stepSpec))
        }

        // splash = noise with cutoff sweeping 3000 -> 500 Hz.
        splashBuffers = burstVariants(of: BurstSpec(
            duration: 0.35, cutoff: 3000, cutoffEnd: 500, peak: 0.70
        ))

        // hurt = descending, slightly harsh tone.
        hurtBuffers = []
        for _ in 0..<variantCount {
            let jitter = Double.random(in: 0.85...1.15)
            let samples = renderHurtTone(
                startFreq: 280 * jitter,
                endFreq: 170 * jitter,
                duration: 0.18 * Double.random(in: 0.85...1.15),
                peak: 0.8
            )
            if let buffer = makePCMBuffer(samples) { hurtBuffers.append(buffer) }
        }

        // pop = quick ascending sine blip.
        popBuffers = []
        for _ in 0..<variantCount {
            let jitter = Double.random(in: 0.85...1.15)
            let samples = renderPopBlip(
                startFreq: 800 * jitter,
                endFreq: 1600 * jitter,
                duration: 0.07 * Double.random(in: 0.85...1.15),
                peak: 0.7
            )
            if let buffer = makePCMBuffer(samples) { popBuffers.append(buffer) }
        }

        // oink = short descending grunt: sine sweep + nasal noise.
        oinkBuffers = []
        for _ in 0..<variantCount {
            let j = Double.random(in: 0.85...1.15)
            var s = renderHurtTone(startFreq: 340 * j, endFreq: 210 * j,
                                   duration: 0.16 * Double.random(in: 0.9...1.1), peak: 0.7)
            let noise = renderBurst(BurstSpec(duration: 0.16, cutoff: 1200 * j, cutoffEnd: nil, peak: 0.3))
            for i in 0..<min(s.count, noise.count) { s[i] = s[i] * 0.8 + noise[i] * 0.4 }
            normalize(&s, toPeak: 0.7)
            if let b = makePCMBuffer(s) { oinkBuffers.append(b) }
        }

        // baa = mid bleat with strong vibrato.
        baaBuffers = []
        for _ in 0..<variantCount {
            let j = Double.random(in: 0.9...1.1)
            var s = renderBleat(baseFreq: 500 * j, duration: 0.35 * Double.random(in: 0.9...1.1))
            normalize(&s, toPeak: 0.6)
            if let b = makePCMBuffer(s) { baaBuffers.append(b) }
        }

        // moo = long low descending tone with slow vibrato.
        mooBuffers = []
        for _ in 0..<variantCount {
            let j = Double.random(in: 0.9...1.1)
            var s = renderGroan(baseFreq: 150 * j, duration: 0.55 * Double.random(in: 0.9...1.1))
            normalize(&s, toPeak: 0.6)
            if let b = makePCMBuffer(s) { mooBuffers.append(b) }
        }

        // rattle = four quick bony clicks.
        rattleBuffers = []
        for _ in 0..<variantCount {
            let j = Double.random(in: 0.85...1.15)
            let click = renderBurst(BurstSpec(duration: 0.03, cutoff: 2400 * j, cutoffEnd: nil, peak: 0.6))
            let gap = Int(0.07 * sampleRate)
            var s = [Float](repeating: 0, count: gap * 4 + click.count)
            for k in 0..<4 {
                let off = k * gap
                for i in 0..<click.count { s[off + i] += click[i] * (1.0 - Float(k) * 0.12) }
            }
            normalize(&s, toPeak: 0.55)
            if let b = makePCMBuffer(s) { rattleBuffers.append(b) }
        }

        // twang = bow string pluck: fast descending tone + short bright noise.
        twangBuffers = []
        for _ in 0..<variantCount {
            let j = Double.random(in: 0.85...1.15)
            var tone = renderHurtTone(startFreq: 380 * j, endFreq: 160 * j, duration: 0.12, peak: 0.7)
            let snap = renderBurst(BurstSpec(duration: 0.05, cutoff: 5000 * j, cutoffEnd: nil, peak: 0.4))
            for i in 0..<min(tone.count, snap.count) { tone[i] += snap[i] * 0.5 }
            normalize(&tone, toPeak: 0.7)
            if let b = makePCMBuffer(tone) { twangBuffers.append(b) }
        }

        // groan = long low wobbling moan.
        groanBuffers = []
        for _ in 0..<variantCount {
            let j = Double.random(in: 0.9...1.1)
            var s = renderGroan(baseFreq: 105 * j, duration: 0.55 * Double.random(in: 0.9...1.15))
            normalize(&s, toPeak: 0.65)
            if let b = makePCMBuffer(s) { groanBuffers.append(b) }
        }

        // hiss = rising noise ramp (creeper fuse).
        hissBuffers = []
        for _ in 0..<variantCount {
            let j = Double.random(in: 0.9...1.1)
            var s = renderHiss(duration: 1.45, cutoff: 2600 * j)
            normalize(&s, toPeak: 0.8)
            if let b = makePCMBuffer(s) { hissBuffers.append(b) }
        }

        // explosion = deep boom: swept low noise + sub sine.
        boomBuffers = []
        for _ in 0..<variantCount {
            let j = Double.random(in: 0.9...1.1)
            var s = renderBurst(BurstSpec(duration: 0.9 * j, cutoff: 400, cutoffEnd: 55,
                                          peak: 1.0, sineFreq: 55 * j, sineAmp: 0.8))
            normalize(&s, toPeak: 0.95)
            if let b = makePCMBuffer(s) { boomBuffers.append(b) }
        }

        // eat = three quick soft munches in one buffer.
        eatBuffers = []
        for _ in 0..<variantCount {
            let j = Double.random(in: 0.85...1.15)
            let munch = renderBurst(BurstSpec(duration: 0.07, cutoff: 800 * j, cutoffEnd: nil, peak: 0.6))
            let gapFrames = Int(0.13 * sampleRate)
            var s = [Float](repeating: 0, count: gapFrames * 3 + munch.count)
            for k in 0..<3 {
                let off = k * gapFrames
                for i in 0..<munch.count { s[off + i] += munch[i] * (1.0 - Float(k) * 0.15) }
            }
            normalize(&s, toPeak: 0.6)
            if let b = makePCMBuffer(s) { eatBuffers.append(b) }
        }

        // rain = 2 s constant-level filtered noise loop.
        var rain = [Float](repeating: 0, count: Int(2.0 * sampleRate))
        var lp = 0.0
        let alpha = 1.0 - exp(-2.0 * .pi * 1800.0 / sampleRate)
        for i in 0..<rain.count {
            lp += alpha * (Double.random(in: -1...1) - lp)
            // fade the loop seam
            let edge = min(1.0, Double(min(i, rain.count - i)) / (0.05 * sampleRate))
            rain[i] = Float(lp * (0.85 + 0.15 * edge))
        }
        normalize(&rain, toPeak: 0.5)
        rainBuffer = makePCMBuffer(rain)
    }

    /// Sheep bleat: descending tone with fast, deep vibrato.
    private func renderBleat(baseFreq: Double, duration: Double) -> [Float] {
        let frameCount = max(1, Int(duration * sampleRate))
        var out = [Float](repeating: 0, count: frameCount)
        var phase = 0.0
        for i in 0..<frameCount {
            let t = Double(i) / sampleRate
            let frac = Double(i) / Double(frameCount)
            let vibrato = 1.0 + 0.2 * sin(2 * .pi * 16.0 * t)
            phase += 2.0 * .pi * baseFreq * vibrato * (1.0 - frac * 0.3) / sampleRate
            let env = min(1.0, t / 0.02) * exp(-2.6 * frac)
            out[i] = Float((sin(phase) + 0.3 * sin(2 * phase)) * env)
        }
        return out
    }

    /// Low wobbling moan for zombies.
    private func renderGroan(baseFreq: Double, duration: Double) -> [Float] {
        let frameCount = max(1, Int(duration * sampleRate))
        var out = [Float](repeating: 0, count: frameCount)
        var phase = 0.0
        var lp = 0.0
        for i in 0..<frameCount {
            let t = Double(i) / sampleRate
            let frac = Double(i) / Double(frameCount)
            let wobble = 1.0 + 0.12 * sin(2 * .pi * 5.5 * t)
            phase += 2.0 * .pi * baseFreq * wobble * (1.0 - frac * 0.25) / sampleRate
            let tone = sin(phase) + 0.45 * sin(2 * phase) + 0.2 * sin(3 * phase)
            let alpha = 1.0 - exp(-2.0 * .pi * 500.0 / sampleRate)
            lp += alpha * (Double.random(in: -1...1) - lp)
            let env = min(1.0, t / 0.06) * exp(-2.2 * frac)
            out[i] = Float((tone * 0.8 + lp * 0.35) * env)
        }
        return out
    }

    /// Rising noise ramp for the creeper fuse.
    private func renderHiss(duration: Double, cutoff: Double) -> [Float] {
        let frameCount = max(1, Int(duration * sampleRate))
        var out = [Float](repeating: 0, count: frameCount)
        var lp = 0.0
        let alpha = 1.0 - exp(-2.0 * .pi * cutoff / sampleRate)
        for i in 0..<frameCount {
            let frac = Double(i) / Double(frameCount)
            lp += alpha * (Double.random(in: -1...1) - lp)
            out[i] = Float(lp * (0.25 + 0.75 * frac))
        }
        return out
    }

    /// Renders `variantCount` pre-baked pitch/timbre variants of a burst spec,
    /// varying cutoff and duration by roughly +/-15 percent.
    private func burstVariants(of spec: BurstSpec) -> [AVAudioPCMBuffer] {
        var result: [AVAudioPCMBuffer] = []
        for _ in 0..<variantCount {
            var s = spec
            s.duration *= Double.random(in: 0.85...1.15)
            s.cutoff *= Double.random(in: 0.85...1.15)
            if let end = s.cutoffEnd {
                s.cutoffEnd = end * Double.random(in: 0.85...1.15)
            }
            if s.sineFreq > 0 {
                s.sineFreq *= Double.random(in: 0.9...1.1)
            }
            var samples = renderBurst(s)
            normalize(&samples, toPeak: Float(min(s.peak, 1.0)))
            if let buffer = makePCMBuffer(samples) { result.append(buffer) }
        }
        return result
    }

    /// Core helper: white-noise burst through a one-pole low-pass filter
    /// (optionally sweeping cutoff), exponential amplitude decay, plus optional
    /// sine thump and faint ring partials. Mono, `sampleRate` Hz.
    private func renderBurst(_ spec: BurstSpec) -> [Float] {
        let frameCount = max(1, Int(spec.duration * sampleRate))
        var out = [Float](repeating: 0, count: frameCount)

        let decayRate = 6.0 / spec.duration      // ~ -52 dB by the end
        let cutoffEnd = spec.cutoffEnd ?? spec.cutoff
        var lowPassState = 0.0
        var sinePhase = 0.0

        for i in 0..<frameCount {
            let t = Double(i) / sampleRate
            let frac = Double(i) / Double(frameCount)

            let envelope = exp(-decayRate * t)
            let attack = min(1.0, t / 0.002)     // 2 ms ramp to avoid clicks

            // Filtered white noise with (optionally swept) cutoff.
            let white = Double.random(in: -1.0...1.0)
            let cutoff = spec.cutoff + (cutoffEnd - spec.cutoff) * frac
            let alpha = 1.0 - exp(-2.0 * .pi * cutoff / sampleRate)
            lowPassState += alpha * (white - lowPassState)
            var sample = lowPassState

            // Optional low sine thump (decays a bit faster than the noise).
            if spec.sineAmp > 0, spec.sineFreq > 0 {
                sinePhase += 2.0 * .pi * spec.sineFreq / sampleRate
                sample += sin(sinePhase) * spec.sineAmp * exp(-decayRate * 1.2 * t)
            }

            // Optional faint ring partials (e.g. glass clink).
            for ring in spec.rings {
                sample += sin(2.0 * .pi * ring.freq * t) * ring.amp * exp(-decayRate * 0.8 * t)
            }

            out[i] = Float(sample * envelope * attack)
        }
        return out
    }

    /// Descending tone with an added odd (3rd) harmonic for slight harshness.
    private func renderHurtTone(startFreq: Double, endFreq: Double, duration: Double, peak: Double) -> [Float] {
        let frameCount = max(1, Int(duration * sampleRate))
        var out = [Float](repeating: 0, count: frameCount)
        var phase = 0.0

        for i in 0..<frameCount {
            let t = Double(i) / sampleRate
            let frac = Double(i) / Double(frameCount)
            let freq = startFreq + (endFreq - startFreq) * frac
            phase += 2.0 * .pi * freq / sampleRate

            let envelope = exp(-3.5 * frac)
            let attack = min(1.0, t / 0.003)
            let sample = sin(phase) + 0.35 * sin(3.0 * phase)
            out[i] = Float(sample * envelope * attack)
        }
        normalize(&out, toPeak: Float(min(peak, 1.0)))
        return out
    }

    /// Quick ascending sine blip.
    private func renderPopBlip(startFreq: Double, endFreq: Double, duration: Double, peak: Double) -> [Float] {
        let frameCount = max(1, Int(duration * sampleRate))
        var out = [Float](repeating: 0, count: frameCount)
        var phase = 0.0

        for i in 0..<frameCount {
            let t = Double(i) / sampleRate
            let frac = Double(i) / Double(frameCount)
            let freq = startFreq + (endFreq - startFreq) * frac
            phase += 2.0 * .pi * freq / sampleRate

            let envelope = exp(-5.0 * frac)
            let attack = min(1.0, t / 0.002)
            out[i] = Float(sin(phase) * envelope * attack)
        }
        normalize(&out, toPeak: Float(min(peak, 1.0)))
        return out
    }

    // MARK: - Buffer utilities

    private func normalize(_ samples: inout [Float], toPeak peak: Float) {
        var maxAbs: Float = 0
        for s in samples {
            let a = abs(s)
            if a > maxAbs { maxAbs = a }
        }
        guard maxAbs > 0 else { return }
        let gain = peak / maxAbs
        for i in samples.indices {
            samples[i] *= gain
        }
    }

    private func makePCMBuffer(_ samples: [Float]) -> AVAudioPCMBuffer? {
        guard let format = format,
              !samples.isEmpty,
              let buffer = AVAudioPCMBuffer(
                pcmFormat: format,
                frameCapacity: AVAudioFrameCount(samples.count)
              )
        else { return nil }

        buffer.frameLength = AVAudioFrameCount(samples.count)
        if let channelData = buffer.floatChannelData {
            samples.withUnsafeBufferPointer { src in
                if let base = src.baseAddress {
                    channelData[0].update(from: base, count: samples.count)
                }
            }
        }
        return buffer
    }
}
