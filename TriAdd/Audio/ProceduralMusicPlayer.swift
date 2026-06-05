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
        let dur = Double(frames) / sampleRate

        // Pentatonic scale; minor flavor when inverted, major otherwise.
        let major: [Double] = [261.63, 293.66, 329.63, 392.00, 440.00]      // C D E G A
        let minor: [Double] = [261.63, 311.13, 349.23, 392.00, 466.16]      // C Eb F G Bb
        let scale = (inverted ? minor : major)

        // Note density rises with intensity.
        let spacing = 1.6 - 1.0 * intensity            // 1.6s (calm) → 0.6s (busy)
        var notes: [(start: Double, freq: Double, dur: Double)] = []
        var t = rng.nextDouble(in: 0.0...0.5)
        while t < dur {
            let f = scale[rng.nextInt(scale.count)]
            let nd = rng.nextDouble(in: 0.5...1.2)
            notes.append((t, f, nd))
            t += spacing * rng.nextDouble(in: 0.7...1.3)
        }

        // Shimmer arpeggio (one octave up) only when on a hot streak.
        let shimmer = streak >= 5
        let padRoot = 65.41                              // C2 drone fundamental

        for i in 0..<frames {
            let time = Double(i) / sampleRate
            var sample = 0.0

            // Drone pad: harmonic series, brightness rises with intensity.
            sample += sin(2 * .pi * padRoot * time) * 0.10
            sample += sin(2 * .pi * padRoot * 2 * time) * 0.05
            sample += sin(2 * .pi * padRoot * 3 * time) * (0.02 + 0.03 * intensity)

            // Plucks
            for note in notes {
                let nt = time - note.start
                if nt < 0 || nt > note.dur { continue }
                let env = (1 - exp(-nt * 28)) * exp(-nt / (note.dur * 0.5))
                sample += sin(2 * .pi * note.freq * nt) * env * (0.10 + 0.10 * intensity)
                if shimmer {
                    sample += sin(2 * .pi * note.freq * 2 * nt) * env * 0.05
                }
            }

            // Edge fade to avoid loop-boundary clicks.
            let edge = min(1, time / 1.0) * min(1, (dur - time) / 1.0)
            out[i] = Float(max(-1, min(1, sample * edge)))
        }
        return out
    }
}
