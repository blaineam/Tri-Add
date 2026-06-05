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

        // --- Tempo: an upbeat groove that picks up with difficulty. The beat
        // grid is snapped so a whole number of (4-beat) bars fits the 24s loop —
        // that makes the loop seamless with no fade/click. ---
        let targetBpm = 124.0 + intensity * 30.0           // 124 → 154 BPM
        var totalBeats = (dur * targetBpm / 60).rounded() / 4
        totalBeats = max(1, totalBeats).rounded() * 4      // multiple of 4 bars
        let beat = dur / totalBeats
        let eighth = beat / 2

        // --- Scale + 4-bar progression. Minor when inverted, major otherwise. ---
        let major: [Double] = [0, 2, 4, 7, 9]              // major pentatonic (semitones)
        let minor: [Double] = [0, 3, 5, 7, 10]             // minor pentatonic
        let steps = inverted ? minor : major
        let rootMidi = inverted ? 57.0 : 60.0              // A3 / C4
        let prog: [Double] = inverted ? [0, 5, 7, 3] : [0, 9, 5, 7]  // i-iv-v-bIII / I-vi-IV-V
        func midi(_ m: Double) -> Double { 440 * pow(2, (m - 69) / 12) }

        // --- Precompute (deterministic) so the per-sample loop is rng-free. ---
        let noise: [Double] = (0..<frames).map { _ in rng.nextDouble(in: -1...1) }
        let numEighths = Int(dur / eighth) + 2
        let leadGate: [Bool] = (0..<numEighths).map { _ in rng.nextUnit() < (0.45 + 0.5 * intensity) }
        let openHat: [Bool] = (0..<numEighths).map { _ in rng.nextUnit() < 0.18 }

        let shimmer = streak >= 5
        let leadAmp = 0.11 + 0.13 * intensity
        let droneFreq = midi(rootMidi - 24)               // constant sub drone (seamless)

        for i in 0..<frames {
            let time = Double(i) / sr
            var s = 0.0

            let beatIdx = Int(time / beat)
            let beatPhase = time - Double(beatIdx) * beat
            let bar = beatIdx / 4
            let root = rootMidi + prog[bar % prog.count]

            // Kick — four-on-the-floor.
            let k = beatPhase
            s += sin(2 * .pi * (48 + 90 * exp(-k * 45)) * k) * exp(-k * 14) * 0.95

            // Snare/clap — backbeat on beats 2 & 4.
            if beatIdx % 2 == 1 {
                let env = exp(-beatPhase * 24)
                s += (noise[i] * 0.5 + sin(2 * .pi * 190 * beatPhase) * 0.4) * env * 0.5
            }

            // Hi-hats — every eighth, brighter/longer on the off-beats.
            let eIdx = Int(time / eighth)
            let ePhase = time - Double(eIdx) * eighth
            let hatDecay = (eIdx < openHat.count && openHat[eIdx]) ? 28.0 : 90.0
            s += noise[i] * exp(-ePhase * hatDecay) * 0.16

            // Bass — plucky root note per beat.
            let bassF = midi(root - 12)
            let bEnv = (1 - exp(-beatPhase * 80)) * exp(-beatPhase * 7)
            var bass = 0.0
            for h in 1...3 { bass += sin(2 * .pi * bassF * Double(h) * beatPhase) / Double(h) }
            s += bass * bEnv * 0.32

            // Lead arpeggio — eighth-note pentatonic runs, gated by intensity.
            if eIdx < leadGate.count, leadGate[eIdx] {
                let stepN = steps[(eIdx * 2 + eIdx / 5) % steps.count]
                let oct = Double((eIdx / 8) % 2) * 12
                let lf = midi(root + stepN + 12 + oct)
                let lEnv = (1 - exp(-ePhase * 70)) * exp(-ePhase * 9)
                s += sin(2 * .pi * lf * ePhase) * lEnv * leadAmp
                if shimmer { s += sin(2 * .pi * lf * 2 * ePhase) * lEnv * 0.05 }
            }

            // Constant sub drone for warmth (fixed freq → seamless loop).
            s += sin(2 * .pi * droneFreq * time) * 0.05

            out[i] = Float(max(-1, min(1, s * 0.85)))
        }
        return out
    }
}
