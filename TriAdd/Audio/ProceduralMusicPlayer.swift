import AVFoundation
import Foundation
import TriAddCore

/// Dynamic procedural music bed. A harmonic drone with layered pentatonic
/// plucks whose density and brightness scale with game difficulty, a shimmer
/// layer that switches on during hot streaks, and a major↔minor palette swap on
/// inversion stages. New parameters take effect at the next 24-second loop
/// boundary, so the audio graph is never mutated mid-loop (the lesson from the
/// sibling games' AudioManager: hot graph edits crackle).
///
/// `@MainActor` so it is implicitly `Sendable` (safe to capture in the detached
/// synthesis task). Heavy synthesis runs off-main as plain `[Float]` arrays
/// (Sendable); only buffer creation + scheduling touch the engine, back on main.
@MainActor
final class ProceduralMusicPlayer {

    private let player = AVAudioPlayerNode()
    private let mixer: AVAudioMixerNode
    private let engine: AVAudioEngine
    private var started = false
    private let connectionFormat: AVAudioFormat

    // Control surface state.
    private var intensity: Double = 0.0
    private var streak: Int = 0
    private var inverted: Bool = false
    /// The soundtrack's character (free synthwave, or an owned Look & Sound pack).
    private(set) var style: MusicStyle = .synthwave

    // Looping/render bookkeeping. The buffer loops natively (gapless) via the
    // `.loops` option; we only synthesize a NEW buffer when the music needs to
    // change, and swap it in at the next loop boundary (`.interruptsAtLoop`) so
    // there's never a silent gap.
    private(set) var hasBuffer = false
    private var isRendering = false
    private var needsRerender = false
    private var renderedBucket = -1
    private var renderedInverted = false
    private var renderedShimmer = false
    private var renderedStyle: MusicStyle = .synthwave

    /// 12s loop — short enough that buffer swaps (intensity/inversion) feel timely.
    private static let loopSeconds = 12.0

    private var bucket: Int { Int((intensity * 4).rounded()) }  // 0...4
    private var shimmer: Bool { streak >= 5 }

    /// nil when the output node reports no usable format (no output
    /// hardware right now) — connecting with it would abort the app. See
    /// `AVAudioFormat.isUsableForConnection`.
    init?(engine: AVAudioEngine, mixer: AVAudioMixerNode) {
        let format = engine.outputNode.outputFormat(forBus: 0)
        guard format.isUsableForConnection else { return nil }
        self.engine = engine
        self.mixer = mixer
        self.connectionFormat = format
        engine.attach(player)
        engine.connect(player, to: mixer, format: format)
        player.volume = 0.26
    }

    func start() {
        guard !started else { return }
        started = true
        hasBuffer = false
        renderAndSchedule()
    }

    func stop() {
        started = false
        player.stop()
        hasBuffer = false
        isRendering = false
        renderedBucket = -1
    }

    // MARK: Control surface

    func setIntensity(_ value: Double) { intensity = min(1, max(0, value)); refreshIfNeeded() }
    func setStreak(_ value: Int) { streak = max(0, value); refreshIfNeeded() }
    func setInverted(_ value: Bool) { inverted = value; refreshIfNeeded() }
    /// Swap the soundtrack's character; takes effect at the next loop boundary.
    func setStyle(_ value: MusicStyle) { style = value; refreshIfNeeded() }

    /// Re-render only when the (bucketed) musical parameters actually changed.
    private func refreshIfNeeded() {
        guard started, hasBuffer else { return }
        guard bucket != renderedBucket || inverted != renderedInverted || shimmer != renderedShimmer
                || style != renderedStyle
        else { return }
        if isRendering { needsRerender = true; return }
        renderAndSchedule()
    }

    private func renderAndSchedule() {
        isRendering = true
        let format = connectionFormat
        let sr = format.sampleRate
        let frames = Int(sr * Self.loopSeconds)
        let i = intensity, s = streak, inv = inverted, b = bucket, shim = shimmer, st = style
        let seed: UInt64 = 0x7A1D_ADD0 ^ (UInt64(b) << 8) ^ (inv ? 2 : 0) ^ (shim ? 1 : 0)

        // First loop renders at higher priority so music starts promptly on load
        // (utility can be heavily throttled right at launch); later swaps stay low.
        let firstRender = !hasBuffer
        Task.detached(priority: firstRender ? .userInitiated : .utility) { [weak self] in
            let samples = Self.generateLoopSamples(sampleRate: sr, frames: frames,
                                                   intensity: i, streak: s, inverted: inv, seed: seed,
                                                   style: st)
            await MainActor.run { [weak self] in
                guard let self, self.started else { return }
                self.isRendering = false
                guard let buffer = self.makeBuffer(from: samples, format: format) else { return }
                // First buffer just loops; later ones swap in at the next loop
                // boundary so the audio never drops out.
                let opts: AVAudioPlayerNodeBufferOptions =
                    self.hasBuffer ? [.interruptsAtLoop, .loops] : [.loops]
                self.player.scheduleBuffer(buffer, at: nil, options: opts, completionHandler: nil)
                self.renderedBucket = b
                self.renderedInverted = inv
                self.renderedShimmer = shim
                self.renderedStyle = st
                if !self.hasBuffer {
                    self.hasBuffer = true
                    if self.engine.isRunning, !self.player.isPlaying { self.player.play() }
                }
                if self.needsRerender { self.needsRerender = false; self.refreshIfNeeded() }
            }
        }
    }

    private func makeBuffer(from samples: [Float], format: AVAudioFormat) -> AVAudioPCMBuffer? {
        guard format.sampleRate == connectionFormat.sampleRate,
              let buffer = AVAudioPCMBuffer(pcmFormat: format,
                                            frameCapacity: AVAudioFrameCount(samples.count))
        else { return nil }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        guard let ch = buffer.floatChannelData else { return nil }
        let chCount = Int(format.channelCount)
        for c in 0..<chCount {
            for i in 0..<samples.count { ch[c][i] = samples[i] }
        }
        return buffer
    }

    // MARK: Synthesis (pure, off-main)

    nonisolated static func generateLoopSamples(sampleRate: Double, frames: Int,
                                                intensity: Double, streak: Int,
                                                inverted: Bool, seed: UInt64,
                                                style: MusicStyle = .synthwave) -> [Float] {
        var rng = SeededRNG(seed: seed)
        var out = [Float](repeating: 0, count: frames)
        let sr = sampleRate
        let dur = Double(frames) / sr

        // --- Retro synthwave. Driving but not frantic (~108 BPM, edging up with
        // difficulty). Beat grid snapped so a whole number of 4-beat bars fits the
        // 24s loop → seamless. ---
        let targetBpm = style.bpmBase + intensity * style.bpmSpan   // synthwave: 108 → 124 BPM
        var totalBeats = (dur * targetBpm / 60).rounded() / 4
        totalBeats = max(1, totalBeats).rounded() * 4
        let beat = dur / totalBeats
        let six = beat / 4                                   // sixteenth — the synthwave bass pulse
        let eighth = beat / 2

        // Dark/minor by default (the synthwave mood); inversion flips to bright
        // major so the mode change is audible.
        let steps = inverted ? style.majorSteps : style.minorSteps
        let third: Double = inverted ? 4 : 3                // major vs minor pad third
        let rootMidi = style.rootMidi                        // synthwave: A3
        // Classic synthwave progressions: i–VI–III–VII (minor) / I–vi–IV–V (major).
        let prog: [Double] = inverted ? style.majorProgression : style.minorProgression
        func midi(_ m: Double) -> Double { 440 * pow(2, (m - 69) / 12) }
        // Detuned additive saw — the synthwave staple. Two voices a few cents apart.
        func saw(_ f: Double, _ ph: Double, harmonics K: Int) -> Double {
            var v = 0.0
            for k in 1...K {
                if style.oddHarmonicsOnly && k % 2 == 0 { continue }
                let kk = Double(k)
                v += (sin(2 * .pi * f * kk * ph) + sin(2 * .pi * f * 1.0045 * kk * ph)) / kk
            }
            return v * 0.25
        }

        // --- Precompute (deterministic) so the per-sample loop is rng-free. ---
        var rawNoise: [Double] = (0..<frames).map { _ in rng.nextDouble(in: -1...1) }
        // Soften the noise with a one-pole low-pass → smooth hats/snare instead of
        // harsh white static (a big part of why the old mix grated).
        var lp = 0.0
        for i in 0..<frames { lp = lp * 0.6 + rawNoise[i] * 0.4; rawNoise[i] = lp }
        let noise = rawNoise

        let numSix = Int(dur / six) + 2
        let leadGate: [Bool] = (0..<numSix).map { _ in rng.nextUnit() < (0.4 + 0.45 * intensity) }
        let bassOctave: [Double] = (0..<numSix).map { _ in rng.nextUnit() < 0.25 ? 12 : 0 }

        let shimmer = streak >= 5
        let leadAmp = (0.09 + 0.1 * intensity) * style.leadLevel
        // Sub drone is the only continuous oscillator across the whole loop, so
        // snap its frequency to a whole number of cycles in `dur` → the buffer
        // wraps with no click when looped natively.
        let subF = max(1, (midi(rootMidi - 24) * dur).rounded()) / dur

        for i in 0..<frames {
            let time = Double(i) / sr
            var s = 0.0

            let beatIdx = Int(time / beat)
            let beatPhase = time - Double(beatIdx) * beat
            let bar = beatIdx / 4
            let barPhase = time - Double(bar * 4) * beat
            let root = rootMidi + prog[bar % prog.count]

            // Kick — four-on-the-floor, rounded (no click harshness).
            let k = beatPhase
            s += sin(2 * .pi * (45 + 75 * exp(-k * 38)) * k) * exp(-k * 12) * 0.9 * style.drumLevel

            // Snare — backbeat on 2 & 4, filtered noise + a little body.
            if beatIdx % 2 == 1 {
                let env = exp(-beatPhase * 22)
                s += (noise[i] * 0.45 + sin(2 * .pi * 180 * beatPhase) * 0.3) * env * 0.45 * style.drumLevel
            }

            // Hats — soft filtered ticks on the eighths, open on the off-beats.
            let eIdx = Int(time / eighth)
            let ePhase = time - Double(eIdx) * eighth
            let hatDecay = (eIdx % 2 == 1) ? 26.0 : 70.0
            s += noise[i] * exp(-ePhase * hatDecay) * 0.10 * style.drumLevel

            // Bass — the signature: a pulsing 16th-note detuned saw on the root,
            // occasionally jumping an octave. Driving and fat.
            let sIdx = Int(time / six)
            let sPhase = time - Double(sIdx) * six
            let bOct = sIdx < bassOctave.count ? bassOctave[sIdx] : 0
            let bassF = midi(root - 12 + bOct)
            let bEnv = (1 - exp(-sPhase * 120)) * exp(-sPhase * 9)
            s += saw(bassF, sPhase, harmonics: style.bassHarmonics) * bEnv * 0.5

            // Pad — lush neon chord (root, third, fifth) up an octave. A sine
            // window over the bar swells it in and back to ZERO by the bar end, so
            // it never snaps at a bar/loop boundary (that snap was the click).
            let barDur = beat * 4
            let padEnv = sin(.pi * barPhase / barDur) * 0.5
            s += saw(midi(root), barPhase, harmonics: style.padHarmonics) * padEnv * 0.05
            s += saw(midi(root + third), barPhase, harmonics: style.padHarmonics) * padEnv * 0.045
            s += saw(midi(root + 7), barPhase, harmonics: style.padHarmonics) * padEnv * 0.045

            // Lead — bright pentatonic arpeggio on the 16ths, gated by intensity.
            if sIdx < leadGate.count, leadGate[sIdx] {
                let stepN = steps[(sIdx + sIdx / 5) % steps.count]
                let oct = Double((sIdx / 8) % 2) * 12
                let lf = midi(root + stepN + 12 + oct)
                let lEnv = (1 - exp(-sPhase * 80)) * exp(-sPhase * 11)
                s += saw(lf, sPhase, harmonics: style.leadHarmonics) * lEnv * leadAmp
                if shimmer { s += sin(2 * .pi * lf * 2 * sPhase) * lEnv * 0.04 }
            }

            // Sub drone for low-end glue (snapped freq → seamless loop wrap).
            s += sin(2 * .pi * subF * time) * 0.04

            // Soft-clip (tanh) so peaks round off instead of harshly clamping.
            let x = s * 0.8
            out[i] = Float(tanh(x))
        }
        return out
    }
}
