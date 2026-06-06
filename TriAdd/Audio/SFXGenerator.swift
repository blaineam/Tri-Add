import AVFoundation
import Foundation

/// Pure procedural sound-effect synthesis. No UIKit / scene / UI dependencies,
/// so it links cleanly into the iMessage extension and the watchOS app. Each
/// function returns a freshly synthesized stereo PCM buffer at the requested
/// sample rate; callers cache them (see AudioManager) so playback is just a
/// `scheduleBuffer`.
enum SFXGenerator {

    /// Build a stereo buffer from a per-sample closure returning [-1, 1].
    private static func buffer(sampleRate: Double, seconds: Double,
                               _ sample: (_ t: Double) -> Double) -> AVAudioPCMBuffer {
        let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2)!
        let frames = AVAudioFrameCount(sampleRate * seconds)
        let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buf.frameLength = frames
        guard let ch = buf.floatChannelData else { return buf }
        let n = Int(frames)
        for i in 0..<n {
            let t = Double(i) / sampleRate
            let s = Float(max(-1, min(1, sample(t))))
            ch[0][i] = s
            ch[1][i] = s
        }
        return buf
    }

    private static func adsr(_ t: Double, dur: Double, attack: Double = 0.005, release: Double = 0.08) -> Double {
        if t < attack { return t / attack }
        if t > dur - release { return max(0, (dur - t) / release) }
        return 1
    }

    /// Two colors merging — a warm rising two-note blip.
    static func colorJoin(sampleRate: Double) -> AVAudioPCMBuffer {
        let dur = 0.22
        return buffer(sampleRate: sampleRate, seconds: dur) { t in
            let f = t < 0.11 ? 523.25 : 659.25 // C5 → E5
            return sin(2 * .pi * f * t) * adsr(t, dur: dur) * 0.5
        }
    }

    /// Correct answer — a bright ascending major arpeggio.
    static func correct(exact: Bool, sampleRate: Double) -> AVAudioPCMBuffer {
        let notes = exact ? [523.25, 659.25, 783.99, 1046.50] : [523.25, 659.25, 783.99]
        let step = 0.085
        let dur = step * Double(notes.count) + 0.12
        return buffer(sampleRate: sampleRate, seconds: dur) { t in
            let idx = min(notes.count - 1, Int(t / step))
            let local = t - Double(idx) * step
            let f = notes[idx]
            let env = adsr(local, dur: step + 0.1, attack: 0.004, release: 0.06)
            var s = sin(2 * .pi * f * local) * env * 0.45
            s += sin(2 * .pi * f * 2 * local) * env * 0.12 // shimmer harmonic
            return s
        }
    }

    /// Wrong answer — a short descending buzzer.
    static func incorrect(sampleRate: Double) -> AVAudioPCMBuffer {
        let dur = 0.3
        return buffer(sampleRate: sampleRate, seconds: dur) { t in
            let f = 320.0 - 120.0 * (t / dur)
            let square = sin(2 * .pi * f * t) >= 0 ? 1.0 : -1.0
            return square * adsr(t, dur: dur, attack: 0.002, release: 0.1) * 0.32
        }
    }

    /// Life gained — a gentle rising chime.
    static func lifeGained(sampleRate: Double) -> AVAudioPCMBuffer {
        let dur = 0.4
        return buffer(sampleRate: sampleRate, seconds: dur) { t in
            let f = 659.25 + 261.63 * (t / dur)
            return sin(2 * .pi * f * t) * adsr(t, dur: dur, release: 0.18) * 0.4
        }
    }

    /// Life lost — a soft falling tone.
    static func lifeLost(sampleRate: Double) -> AVAudioPCMBuffer {
        let dur = 0.45
        return buffer(sampleRate: sampleRate, seconds: dur) { t in
            let f = 440.0 - 180.0 * (t / dur)
            return sin(2 * .pi * f * t) * adsr(t, dur: dur, release: 0.2) * 0.35
        }
    }

    /// Glass break — the iconic original Tri-Add "shatter" (used on losing a
    /// life): a sharp noise crack plus ringing high-frequency shards that tinkle
    /// out. Noise is a cheap deterministic hash of the sample time.
    static func glassBreak(sampleRate: Double) -> AVAudioPCMBuffer {
        let dur = 0.5
        let shards: [Double] = [2350, 3140, 4190, 5300, 6900, 8200]
        return buffer(sampleRate: sampleRate, seconds: dur) { t in
            let n = sin(t * 99173.0) * 43758.5453
            let noise = (n - n.rounded(.down)) * 2 - 1
            let crack = noise * exp(-t * 42.0) * 0.55
            var shard = 0.0
            for (i, f) in shards.enumerated() {
                shard += sin(2 * .pi * f * t) * exp(-t * (7.0 + Double(i) * 2.2))
            }
            shard *= 0.11
            return max(-1, min(1, crack + shard))
        }
    }

    /// Menu tap — a tiny click.
    static func menuTap(sampleRate: Double) -> AVAudioPCMBuffer {
        let dur = 0.06
        return buffer(sampleRate: sampleRate, seconds: dur) { t in
            sin(2 * .pi * 880 * t) * adsr(t, dur: dur, attack: 0.001, release: 0.03) * 0.3
        }
    }

    /// Logo tap — a playful "shatter apart" whoosh then a sparkly rising chime as
    /// the mark reassembles (C–E–G–C arpeggio with shimmer).
    static func logo(sampleRate: Double) -> AVAudioPCMBuffer {
        let dur = 0.9
        var lp = 0.0
        let notes: [Double] = [523.25, 659.25, 783.99, 1046.50]
        return buffer(sampleRate: sampleRate, seconds: dur) { t in
            var s = 0.0
            // Break apart: descending gliss + filtered-noise whoosh (0 … 0.34s).
            if t < 0.34 {
                let p = t / 0.34
                let f = 760.0 * pow(0.28, p)
                s += sin(2 * .pi * f * t) * (1 - p) * 0.35
                let n = Double.random(in: -1...1)
                lp = lp * 0.85 + n * 0.15
                s += lp * (1 - p) * 0.5
            }
            // Reassemble: a bright ascending arpeggio with an octave shimmer.
            let start = 0.30, step = 0.10
            for (i, f) in notes.enumerated() {
                let nt = t - (start + Double(i) * step)
                if nt < 0 || nt > 0.5 { continue }
                let env = (1 - exp(-nt * 70)) * exp(-nt * 7)
                s += sin(2 * .pi * f * nt) * env * 0.32
                s += sin(2 * .pi * f * 2 * nt) * env * 0.10   // shimmer
            }
            return max(-1, min(1, s))
        }
    }

    /// Inversion stinger — a dramatic filtered descending sweep with a whoosh.
    static func inversionStinger(sampleRate: Double) -> AVAudioPCMBuffer {
        let dur = 0.7
        var lp: Double = 0
        return buffer(sampleRate: sampleRate, seconds: dur) { t in
            let p = t / dur
            let f = 900.0 * pow(0.25, p)          // descending gliss
            let tone = sin(2 * .pi * f * t)
            let noise = Double.random(in: -1...1)
            lp = lp * 0.92 + noise * 0.08          // filtered noise sweep
            let env = sin(.pi * p)                  // swell in/out
            return (tone * 0.4 + lp * 0.5) * env * 0.5
        }
    }
}
