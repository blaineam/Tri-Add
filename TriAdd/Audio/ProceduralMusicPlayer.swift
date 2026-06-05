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

    // Control surface state — read at loop generation time.
    private var intensity: Double = 0.0
    private var streak: Int = 0
    private var inverted: Bool = false
    private var loopCounter: UInt64 = 0

    init(engine: AVAudioEngine, mixer: AVAudioMixerNode) {
        self.engine = engine
        self.mixer = mixer
        engine.attach(player)
        let format = engine.outputNode.outputFormat(forBus: 0)
        self.connectionFormat = format
        engine.connect(player, to: mixer, format: format)
        player.volume = 0.26
    }

    func start() {
        guard !started else { return }
        started = true
        scheduleNextLoop(playOnSchedule: true)
    }

    func stop() {
        started = false
        player.stop()
    }

    // MARK: Control surface

    func setIntensity(_ value: Double) { intensity = min(1, max(0, value)) }
    func setStreak(_ value: Int) { streak = max(0, value) }
    func setInverted(_ value: Bool) { inverted = value }

    private func scheduleNextLoop(playOnSchedule: Bool = false) {
        let format = connectionFormat
        let sampleRate = format.sampleRate
        let seconds = 24.0
        let frames = Int(sampleRate * seconds)
        let i = intensity, s = streak, inv = inverted
        loopCounter &+= 1
        let loopSeed = 0x7A1D_ADD0 ^ loopCounter

        Task.detached(priority: .utility) { [weak self] in
            let samples = Self.generateLoopSamples(sampleRate: sampleRate, frames: frames,
                                                   intensity: i, streak: s, inverted: inv,
                                                   seed: loopSeed)
            await MainActor.run { [weak self] in
                guard let self, self.started else { return }
                guard let buffer = self.makeBuffer(from: samples, format: format) else { return }
                self.player.scheduleBuffer(buffer, at: nil, options: []) {
                    Task { @MainActor [weak self] in
                        guard let self, self.started else { return }
                        self.scheduleNextLoop()
                    }
                }
                if playOnSchedule, self.engine.isRunning, !self.player.isPlaying {
                    self.player.play()
                }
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

    nonisolated private static func generateLoopSamples(sampleRate: Double, frames: Int,
                                                        intensity: Double, streak: Int,
                                                        inverted: Bool, seed: UInt64) -> [Float] {
        var rng = SeededRNG(seed: seed)
        var out = [Float](repeating: 0, count: frames)
        let sr = sampleRate
        let dur = Double(frames) / sr

        // --- Retro synthwave. Driving but not frantic (~108 BPM, edging up with
        // difficulty). Beat grid snapped so a whole number of 4-beat bars fits the
        // 24s loop → seamless. ---
        let targetBpm = 108.0 + intensity * 16.0           // 108 → 124 BPM
        var totalBeats = (dur * targetBpm / 60).rounded() / 4
        totalBeats = max(1, totalBeats).rounded() * 4
        let beat = dur / totalBeats
        let six = beat / 4                                   // sixteenth — the synthwave bass pulse
        let eighth = beat / 2

        // Dark/minor by default (the synthwave mood); inversion flips to bright
        // major so the mode change is audible.
        let minorScale: [Double] = [0, 3, 5, 7, 10]
        let majorScale: [Double] = [0, 2, 4, 7, 9]
        let steps = inverted ? majorScale : minorScale
        let third: Double = inverted ? 4 : 3                // major vs minor pad third
        let rootMidi = 57.0                                  // A3
        // Classic synthwave progressions: i–VI–III–VII (minor) / I–vi–IV–V (major).
        let prog: [Double] = inverted ? [0, 9, 5, 7] : [0, 8, 3, 10]
        func midi(_ m: Double) -> Double { 440 * pow(2, (m - 69) / 12) }
        // Detuned additive saw — the synthwave staple. Two voices a few cents apart.
        func saw(_ f: Double, _ ph: Double, harmonics K: Int) -> Double {
            var v = 0.0
            for k in 1...K {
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
        let leadAmp = 0.09 + 0.1 * intensity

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
            s += sin(2 * .pi * (45 + 75 * exp(-k * 38)) * k) * exp(-k * 12) * 0.9

            // Snare — backbeat on 2 & 4, filtered noise + a little body.
            if beatIdx % 2 == 1 {
                let env = exp(-beatPhase * 22)
                s += (noise[i] * 0.45 + sin(2 * .pi * 180 * beatPhase) * 0.3) * env * 0.45
            }

            // Hats — soft filtered ticks on the eighths, open on the off-beats.
            let eIdx = Int(time / eighth)
            let ePhase = time - Double(eIdx) * eighth
            let hatDecay = (eIdx % 2 == 1) ? 26.0 : 70.0
            s += noise[i] * exp(-ePhase * hatDecay) * 0.10

            // Bass — the signature: a pulsing 16th-note detuned saw on the root,
            // occasionally jumping an octave. Driving and fat.
            let sIdx = Int(time / six)
            let sPhase = time - Double(sIdx) * six
            let bOct = sIdx < bassOctave.count ? bassOctave[sIdx] : 0
            let bassF = midi(root - 12 + bOct)
            let bEnv = (1 - exp(-sPhase * 120)) * exp(-sPhase * 9)
            s += saw(bassF, sPhase, harmonics: 6) * bEnv * 0.5

            // Pad — lush neon chord (root, third, fifth) up an octave, slow swell
            // per bar. Low in the mix for atmosphere.
            let padEnv = (1 - exp(-barPhase * 2.2)) * 0.5
            s += saw(midi(root), barPhase, harmonics: 4) * padEnv * 0.05
            s += saw(midi(root + third), barPhase, harmonics: 4) * padEnv * 0.045
            s += saw(midi(root + 7), barPhase, harmonics: 4) * padEnv * 0.045

            // Lead — bright pentatonic arpeggio on the 16ths, gated by intensity.
            if sIdx < leadGate.count, leadGate[sIdx] {
                let stepN = steps[(sIdx + sIdx / 5) % steps.count]
                let oct = Double((sIdx / 8) % 2) * 12
                let lf = midi(root + stepN + 12 + oct)
                let lEnv = (1 - exp(-sPhase * 80)) * exp(-sPhase * 11)
                s += saw(lf, sPhase, harmonics: 4) * lEnv * leadAmp
                if shimmer { s += sin(2 * .pi * lf * 2 * sPhase) * lEnv * 0.04 }
            }

            // Sub drone for low-end glue (fixed freq → seamless).
            s += sin(2 * .pi * midi(rootMidi - 24) * time) * 0.04

            // Soft-clip (tanh) so peaks round off instead of harshly clamping.
            let x = s * 0.8
            out[i] = Float(tanh(x))
        }
        return out
    }
}
